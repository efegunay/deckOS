import AppKit
import Foundation
import os

/// One running DeckHost, and launchd restarts it after a crash (security.md 14.1).
///
/// With "Open at Login" on, DeckHost runs as a per-user launch agent (`LoginItem`, plist in
/// Contents/Library/LaunchAgents): `KeepAlive` with `SuccessfulExit` false starts it again after
/// a crash or a kill, and a normal quit (menu, ⌘Q, SIGTERM) exits 0 so it stays closed. Only an
/// installed copy takes part; a build run from Xcode starts as it always did.
///
/// No copy ever waits on another for long, and no copy leaves unless the one taking over runs:
/// - Startup (`prepare`, before any socket opens): if another DeckHost still runs (a hand-over in
///   progress), wait up to `handOverWait` for it; if it still runs, exit 0 and leave it alone.
///   Exit 0 also for the agent copy, so launchd does not retry in a loop.
/// - A copy not started by launchd while the agent is on (just turned on, or opened from Finder
///   after ⌘Q) hands over once it runs (`handOverToAgentIfNeeded`): if launchd's copy already
///   runs (it waits in `prepare`) or `launchctl kickstart` starts it, this copy quits.
enum HostLaunch {
    /// launchd sets it for the agent (EnvironmentVariables in the plist).
    static let agentEnvironment = "DECKOS_LAUNCH_AGENT"
    static let handOverWait: TimeInterval = 5

    private static let log = Logger(subsystem: "com.efegunay.deckos.host", category: "launch")
    private static var termSource: DispatchSourceSignal?

    static var isAgent: Bool { ProcessInfo.processInfo.environment[agentEnvironment] == "1" }

    /// Runs before the app starts. Exits if another copy keeps running.
    static func prepare() {
        installTermHandler()
        guard LoginItem.isInstalled else { return }
        if waitForOtherInstances() {
            log.notice("another DeckHost still runs; leaving it")
            exit(0)
        }
        LoginItem.migrateFromMainApp()
    }

    /// True if another instance of this bundle ID still runs after the wait.
    private static func waitForOtherInstances() -> Bool {
        let deadline = Date().addingTimeInterval(handOverWait)
        while otherInstanceRuns() {
            guard Date() < deadline else { return true }
            Thread.sleep(forTimeInterval: 0.1)
        }
        return false
    }

    private static func otherInstanceRuns() -> Bool {
        guard let id = Bundle.main.bundleIdentifier else { return false }
        let me = ProcessInfo.processInfo.processIdentifier
        return NSRunningApplication.runningApplications(withBundleIdentifier: id)
            .contains { $0.processIdentifier != me && !$0.isTerminated }
    }

    /// The agent job's state from `launchctl print`: fixed program and arguments, no shell (K3).
    private enum JobState { case running, loaded, missing }

    private static func agentJob() -> JobState {
        guard let output = launchctl(["print", agentTarget]) else { return .missing }
        return output.contains("state = running") ? .running : .loaded
    }

    private static var agentTarget: String { "gui/\(getuid())/\(LoginItem.agentLabel)" }

    /// Output on exit status 0, else nil. Short; only on a user action or once after launch.
    private static func launchctl(_ arguments: [String]) -> String? {
        let process = Process()
        let pipe = Pipe()
        process.executableURL = URL(fileURLWithPath: "/bin/launchctl")
        process.arguments = arguments
        process.standardOutput = pipe
        process.standardError = FileHandle.nullDevice
        do {
            try process.run()
        } catch {
            return nil
        }
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        guard process.terminationStatus == 0 else { return nil }
        return String(decoding: data.prefix(1 << 20), as: UTF8.self)
    }

    /// This copy was not started by launchd but the agent is on: quit if launchd's copy runs
    /// or can be started, so the running copy is the one launchd watches. Otherwise stay, so
    /// DeckHost never just disappears. Call on the main queue after launch.
    static func handOverToAgentIfNeeded() {
        guard !isAgent, LoginItem.agentEnabled else { return }
        switch agentJob() {
        case .running:
            handOver()
        case .loaded:
            if launchctl(["kickstart", agentTarget]) != nil { handOver() }
        case .missing:
            log.error("launch agent not loaded; running without restart on crash")
        }
    }

    /// Leaves this process so a new copy can take over (called after the agent was turned on or
    /// off). The new copy waits for this one in step 1.
    static func handOver() {
        log.notice("handing over to a new DeckHost")
        NSApplication.shared.terminate(nil)
    }

    /// Starts a new copy through Launch Services (outside this launchd job, so it survives the
    /// job being removed). It waits in `prepare` for this copy to leave, or leaves itself.
    static func openNewInstance() {
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.createsNewApplicationInstance = true
        configuration.activates = false
        NSWorkspace.shared.openApplication(at: Bundle.main.bundleURL, configuration: configuration) { _, error in
            if let error { log.error("new copy did not open: \(error.localizedDescription, privacy: .public)") }
        }
    }

    /// SIGTERM (install-host.sh, logout, launchd removing the job) is a normal quit: exit 0, so
    /// launchd does not start DeckHost again. If the main queue is stuck, exit after 3 s anyway.
    private static func installTermHandler() {
        // A no-op handler, not SIG_IGN: a caught signal goes back to default in child processes
        // (exec), an ignored one would stay ignored and `Process.terminate()` would stop working.
        // The dispatch source still sees the signal.
        _ = signal(SIGTERM) { _ in }
        let source = DispatchSource.makeSignalSource(signal: SIGTERM, queue: .global(qos: .userInitiated))
        source.setEventHandler {
            DispatchQueue.main.async { NSApplication.shared.terminate(nil) }
            DispatchQueue.global().asyncAfter(deadline: .now() + 3) { exit(0) }
        }
        source.resume()
        termSource = source
    }
}
