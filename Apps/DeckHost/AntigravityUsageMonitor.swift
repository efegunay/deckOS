import DeckCore
import Foundation
import os

/// Reads Antigravity account quota limits with `agy usage --json` while an `antigravity.rings`
/// tile exists (security.md 5.21, protocol.md 7.6). Runs every 5 minutes; a run without valid
/// limits doubles its wait up to an hour. Output is capped and parsed by
/// `AntigravityUsageCommand.parse`.
final class AntigravityUsageMonitor {
    /// New status, on the main queue.
    var onChange: ((AntigravityStatus) -> Void)?
    /// Turned on while the config has an `antigravity.rings` tile.
    var enabled = false {
        didSet {
            guard enabled != oldValue else { return }
            if enabled {
                wait = AntigravityUsageCommand.interval
                schedule(after: 5)
            } else {
                work?.cancel()
                work = nil
            }
        }
    }

    private let log = Logger(subsystem: "com.efegunay.deckos.host", category: "antigravity-usage")
    private let queue = DispatchQueue(label: "com.efegunay.deckos.host.antigravity-usage", qos: .utility)
    private var work: DispatchWorkItem?
    private var running = false
    private var wait = AntigravityUsageCommand.interval
    private var lastStatus: AntigravityStatus?
    /// Failed reads in a row; good limits stay shown until the third failure.
    private var readFailures = 0

    private enum RunOutcome {
        case limits(AntigravityLimits)
        case unavailable
        case failed
    }

    /// The first candidate that exists and is executable (fixed paths only, security.md 5.21, K3).
    static func executable() -> URL? {
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        for candidate in AntigravityUsageCommand.executableCandidates {
            let path = candidate.hasPrefix("~/") ? home + candidate.dropFirst(1) : candidate
            if FileManager.default.isExecutableFile(atPath: path) { return URL(fileURLWithPath: path) }
        }
        return nil
    }

    private func schedule(after delay: TimeInterval) {
        work?.cancel()
        let item = DispatchWorkItem { [weak self] in self?.runOnce() }
        work = item
        DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: item)
    }

    private func runOnce() {
        guard enabled, !running else { return }
        guard let exe = Self.executable() else {
            publish(.notInstalled)
            schedule(after: AntigravityUsageCommand.maxInterval)  // the user may install it later
            return
        }
        running = true
        queue.async { [weak self] in
            let outcome = Self.run(exe)
            DispatchQueue.main.async {
                guard let self else { return }
                self.running = false
                guard self.enabled else { return }
                switch outcome {
                case .limits(let limits):
                    self.wait = AntigravityUsageCommand.interval
                    self.readFailures = 0
                    self.publish(.limits(limits))
                case .unavailable:
                    self.handleFailure(status: .unavailable, reason: "no valid limits")
                case .failed:
                    self.handleFailure(status: .failed, reason: "CLI failed or timed out")
                }
                self.schedule(after: self.wait)
            }
        }
    }

    private func handleFailure(status: AntigravityStatus, reason: String) {
        readFailures += 1
        wait = min(wait * 2, AntigravityUsageCommand.maxInterval)
        log.info("agy usage --json failed (\(reason, privacy: .public)); next try in \(Int(self.wait)) s")
        if case .limits = lastStatus, readFailures < 3 { return }
        publish(status)
    }

    private func publish(_ status: AntigravityStatus) {
        guard status != lastStatus else { return }
        lastStatus = status
        onChange?(status)
    }

    /// One run with the fixed arguments; stdout capped at `maxOutputBytes`. At `timeout` the run
    /// gets SIGTERM, 3 s later SIGKILL, and reading stops even if a child still holds the pipe
    /// (security.md 5.21). Working folder: DeckHost's own Application Support folder.
    private static func run(_ exe: URL) -> RunOutcome {
        let p = Process()
        p.executableURL = exe
        p.arguments = AntigravityUsageCommand.arguments
        var env = ProcessInfo.processInfo.environment
        env["PATH"] = exe.deletingLastPathComponent().path + ":" + AntigravityUsageCommand.childPath
        p.environment = env
        let dir = ClaudeUsageMonitor.folder.deletingLastPathComponent()
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true,
                                                 attributes: [.posixPermissions: 0o700])
        p.currentDirectoryURL = dir
        let out = Pipe()
        p.standardInput = FileHandle.nullDevice
        p.standardOutput = out
        p.standardError = FileHandle.nullDevice
        let collected = Collected()
        let exited = DispatchSemaphore(value: 0)
        p.terminationHandler = { _ in exited.signal() }
        let reader = out.fileHandleForReading
        reader.readabilityHandler = { handle in
            let chunk = handle.availableData
            if chunk.isEmpty {
                handle.readabilityHandler = nil
                collected.finish()
            } else if !collected.append(chunk) {
                p.terminate()  // over the cap
            }
        }
        do { try p.run() } catch {
            reader.readabilityHandler = nil
            return .failed
        }
        let deadline = DispatchTime.now() + AntigravityUsageCommand.timeout
        var ok = exited.wait(timeout: deadline) == .success && collected.waitForEnd(until: deadline)
        if !ok {
            if p.isRunning { p.terminate() }
            if exited.wait(timeout: .now() + 3) == .timedOut, p.isRunning {
                kill(p.processIdentifier, SIGKILL)
            }
        }
        reader.readabilityHandler = nil
        try? reader.close()
        guard ok, p.terminationReason == .exit, p.terminationStatus == 0, !collected.overflowed else {
            return .failed
        }
        guard let limits = AntigravityUsageCommand.parse(collected.data, now: Date().timeIntervalSince1970) else {
            return .unavailable
        }
        return .limits(limits)
    }

    /// Output read so far; filled on the pipe's queue, read after the run.
    private final class Collected: @unchecked Sendable {
        private let lock = NSLock()
        private var buffer = Data()
        private(set) var overflowed = false
        private let ended = DispatchSemaphore(value: 0)

        var data: Data { lock.lock(); defer { lock.unlock() }; return buffer }

        /// False once the output is over the cap.
        func append(_ chunk: Data) -> Bool {
            lock.lock(); defer { lock.unlock() }
            guard !overflowed, buffer.count + chunk.count <= AntigravityUsageCommand.maxOutputBytes else {
                overflowed = true
                return false
            }
            buffer.append(chunk)
            return true
        }

        func finish() { ended.signal() }

        func waitForEnd(until deadline: DispatchTime) -> Bool { ended.wait(timeout: deadline) == .success }
    }
}
