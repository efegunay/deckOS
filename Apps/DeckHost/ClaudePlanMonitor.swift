import DeckCore
import Foundation
import os

/// Reads the account's Claude limits with `claude -p /usage` while a Claude limit or
/// `claude.offMac` tile exists, so the tiles stay current with no Claude Code session open on the
/// Mac (security.md 5.17, protocol.md 7.6). `/usage` is a local command: no model request, no
/// tokens. Runs every 10 minutes (the usage endpoint has its own rate limit); a run without a
/// report waits twice as long, up to an hour. Output is capped and parsed by
/// `ClaudeUsageCommand.parse`.
final class ClaudePlanMonitor {
    /// A new report, on the main queue.
    var onReport: ((ClaudePlanLimits) -> Void)?
    var enabled = false {
        didSet {
            guard enabled != oldValue else { return }
            if enabled { schedule(after: 5) } else { work?.cancel(); work = nil }
        }
    }

    private let log = Logger(subsystem: "com.efegunay.deckos.host", category: "claude-usage")
    private let queue = DispatchQueue(label: "com.efegunay.deckos.host.claude-usage", qos: .utility)
    private var work: DispatchWorkItem?
    private var running = false
    private var wait = ClaudeUsageCommand.interval

    /// The first candidate that exists and is executable (fixed paths only, security.md 5.17).
    static func executable() -> URL? {
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        for candidate in ClaudeUsageCommand.executableCandidates {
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
            schedule(after: ClaudeUsageCommand.maxInterval)  // the user may install it later
            return
        }
        running = true
        queue.async { [weak self] in
            let limits = Self.run(exe)
            DispatchQueue.main.async {
                guard let self else { return }
                self.running = false
                if let limits {
                    self.wait = ClaudeUsageCommand.interval
                    self.onReport?(limits)
                } else {
                    self.wait = min(self.wait * 2, ClaudeUsageCommand.maxInterval)
                    self.log.info("claude /usage gave no report; next try in \(Int(self.wait)) s")
                }
                if self.enabled { self.schedule(after: self.wait) }
            }
        }
    }

    /// One run with the fixed arguments; stdout capped at `maxOutputBytes`. At `timeout` the run
    /// gets SIGTERM, 3 s later SIGKILL, and reading stops even if a child still holds the pipe
    /// (security.md 5.17). Working folder: DeckHost's own Application Support folder (no
    /// project's CLAUDE.md or settings).
    private static func run(_ exe: URL) -> ClaudePlanLimits? {
        let p = Process()
        p.executableURL = exe
        p.arguments = ClaudeUsageCommand.arguments
        var env = ProcessInfo.processInfo.environment
        env["PATH"] = exe.deletingLastPathComponent().path + ":" + ClaudeUsageCommand.childPath
        env["DISABLE_AUTOUPDATER"] = "1"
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
            return nil
        }
        let deadline = DispatchTime.now() + ClaudeUsageCommand.timeout
        var ok = exited.wait(timeout: deadline) == .success && collected.waitForEnd(until: deadline)
        if !ok {
            if p.isRunning { p.terminate() }
            if exited.wait(timeout: .now() + 3) == .timedOut, p.isRunning {
                kill(p.processIdentifier, SIGKILL)
            }
        }
        reader.readabilityHandler = nil
        try? reader.close()
        ok = ok && p.terminationReason == .exit && p.terminationStatus == 0 && !collected.overflowed
        guard ok else { return nil }
        return ClaudeUsageCommand.parse(collected.data, now: Date().timeIntervalSince1970)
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
            guard !overflowed, buffer.count + chunk.count <= ClaudeUsageCommand.maxOutputBytes else {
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

/// Calibration ratios of `ClaudeOffMacEstimator`, kept between launches (security.md 5.17:
/// numbers only).
enum ClaudeOffMacStore {
    private static let key = "claudeOffMacRatios"

    static func load() -> [Double] {
        (UserDefaults.standard.array(forKey: key) as? [Double]) ?? []
    }

    static func save(_ ratios: [Double]) {
        UserDefaults.standard.set(ratios, forKey: key)
    }
}
