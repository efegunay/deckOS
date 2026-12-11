import DeckCore
import Foundation
import os

/// Codex usage limits for the `codex.*` tiles (protocol.md 7.6, security.md 5.11). Starts the
/// user's own Codex CLI as `codex app-server` (OpenAI's documented JSON-RPC over stdio) only
/// while such a tile exists, and asks it `account/rateLimits/read` every 2 minutes. The lines
/// written are DeckCore's fixed text; everything read back is parsed by `CodexAppServer.parse`.
/// When DeckHost quits, the app-server sees end of input on stdin and exits.
final class CodexUsageMonitor {
    /// New status, on the main queue.
    var onChange: ((CodexStatus) -> Void)?
    /// Turned on while the config has a Codex tile.
    var enabled = false {
        didSet {
            guard enabled != oldValue else { return }
            if enabled { launch() } else { stop() }
        }
    }

    private let log = Logger(subsystem: "com.efegunay.deckos.host", category: "codex")
    private var process: Process?
    private var input: FileHandle?
    private var buffer = CodexLineBuffer()
    private var ready = false
    private var nextID = 2
    private var pollTimer: Timer?
    private var initTimer: Timer?
    private var restartWork: DispatchWorkItem?
    /// Wait before the next start after the app-server quit or never answered; doubles to 10 min.
    private var backoff: TimeInterval = 30
    private var lastStatus: CodexStatus?
    /// This app-server answered at least once (limits or a read error).
    private var answered = false
    /// Read errors in a row; good limits stay shown until the third (security.md 5.11).
    private var readFailures = 0

    static let pollInterval: TimeInterval = 120
    static let initTimeout: TimeInterval = 20
    static let maxBackoff: TimeInterval = 600

    /// The first candidate that exists and is executable (security.md 5.11: fixed paths only).
    static func executable() -> URL? {
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        for candidate in CodexAppServer.executableCandidates {
            let path = candidate.hasPrefix("~/") ? home + candidate.dropFirst(1) : candidate
            if FileManager.default.isExecutableFile(atPath: path) { return URL(fileURLWithPath: path) }
        }
        return nil
    }

    private func launch() {
        guard enabled, process == nil else { return }
        restartWork?.cancel()
        restartWork = nil
        guard let exe = Self.executable() else {
            publish(.notInstalled)
            scheduleRestart(after: Self.maxBackoff)  // the user may install it later
            return
        }
        let p = Process()
        p.executableURL = exe
        p.arguments = CodexAppServer.arguments
        var env = ProcessInfo.processInfo.environment
        env["PATH"] = exe.deletingLastPathComponent().path + ":" + CodexAppServer.childPath
        p.environment = env
        let stdin = Pipe(), stdout = Pipe()
        // A write after the app-server quit must fail with EPIPE, not kill DeckHost.
        _ = fcntl(stdin.fileHandleForWriting.fileDescriptor, F_SETNOSIGPIPE, 1)
        p.standardInput = stdin
        p.standardOutput = stdout
        p.standardError = FileHandle.nullDevice
        stdout.fileHandleForReading.readabilityHandler = { [weak self] handle in
            let chunk = handle.availableData
            // End of file: stop the handler, or it keeps firing with empty data.
            if chunk.isEmpty { handle.readabilityHandler = nil }
            DispatchQueue.main.async { self?.received(chunk, from: p) }
        }
        p.terminationHandler = { [weak self] ended in
            DispatchQueue.main.async { self?.ended(ended) }
        }
        do {
            try p.run()
        } catch {
            log.error("codex app-server did not start: \(error.localizedDescription, privacy: .public)")
            stdout.fileHandleForReading.readabilityHandler = nil
            publish(.notInstalled)
            scheduleRestart(after: backoff)
            backoff = min(backoff * 2, Self.maxBackoff)
            return
        }
        process = p
        input = stdin.fileHandleForWriting
        buffer = CodexLineBuffer()
        ready = false
        answered = false
        write(CodexAppServer.initializeLine)
        let t = Timer(timeInterval: Self.initTimeout, repeats: false) { [weak self] _ in
            guard let self, !self.ready else { return }
            self.log.error("codex app-server did not answer initialize")
            self.process?.terminate()
        }
        RunLoop.main.add(t, forMode: .common)
        initTimer = t
    }

    private func received(_ chunk: Data, from p: Process) {
        guard p === process else { return }
        if chunk.isEmpty { return }  // end of file: `ended` follows
        for line in buffer.append(chunk) {
            switch CodexAppServer.parse(line) {
            case .initialized:
                guard !ready else { continue }
                ready = true
                initTimer?.invalidate()
                write(CodexAppServer.initializedLine)
                read()
                let t = Timer(timeInterval: Self.pollInterval, repeats: true) { [weak self] _ in self?.read() }
                RunLoop.main.add(t, forMode: .common)
                pollTimer = t
            case .initializeFailed:
                log.error("codex app-server refused initialize")
                p.terminate()
            case .limits(let limits):
                backoff = 30
                answered = true
                readFailures = 0
                publish(.limits(limits))
            case .readFailed:
                answered = true
                readFailures += 1
                // One failed read (e.g. a network blip inside Codex) keeps good limits on screen.
                if case .limits = lastStatus, readFailures < 3 { continue }
                publish(.unavailable)
            case .ignored:
                continue
            }
        }
    }

    private func read() {
        guard ready else { return }
        write(CodexAppServer.readLine(id: nextID))
        nextID = nextID >= Int(Int32.max) ? 2 : nextID + 1
    }

    private func write(_ data: Data) {
        do { try input?.write(contentsOf: data) } catch { process?.terminate() }
    }

    private func ended(_ p: Process) {
        guard p === process else { return }
        let hadAnswer = answered
        clear()
        guard enabled else { return }
        // Quit before any answer (e.g. a CLI without `app-server`): say so instead of waiting.
        if !hadAnswer { publish(.failed) }
        log.info("codex app-server ended (\(p.terminationStatus)); restarting in \(Int(self.backoff)) s")
        scheduleRestart(after: backoff)
        backoff = min(backoff * 2, Self.maxBackoff)
    }

    private func scheduleRestart(after delay: TimeInterval) {
        restartWork?.cancel()
        let work = DispatchWorkItem { [weak self] in self?.launch() }
        restartWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: work)
    }

    private func clear() {
        pollTimer?.invalidate()
        pollTimer = nil
        initTimer?.invalidate()
        initTimer = nil
        (process?.standardOutput as? Pipe)?.fileHandleForReading.readabilityHandler = nil
        try? input?.close()
        input = nil
        process = nil
        ready = false
    }

    /// No Codex tile any more, or DeckHost quits: the app-server is stopped.
    func stop() {
        restartWork?.cancel()
        restartWork = nil
        let p = process
        clear()
        if let p, p.isRunning { p.terminate() }
        backoff = 30
    }

    private func publish(_ status: CodexStatus) {
        guard status != lastStatus else { return }
        lastStatus = status
        onChange?(status)
    }
}
