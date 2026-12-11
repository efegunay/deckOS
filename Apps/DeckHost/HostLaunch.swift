import AppKit
import Foundation
import os

/// One running DeckHost, and launchd restarts it after a crash (security.md 14.1).
///
/// With "Girişte aç" on, DeckHost runs as a per-user launch agent (`LoginItem`, plist in
/// Contents/Library/LaunchAgents): `KeepAlive` with `SuccessfulExit` false starts it again after
/// a crash or a kill, and a normal quit (menu, ⌘Q, SIGTERM) exits 0 so it stays closed. Only an
/// installed copy takes part; a build run from Xcode starts as it always did.
///
/// Startup, before any socket opens (`prepare`):
/// 1. Another DeckHost still runs (a hand-over in progress): wait up to `handOverWait` for it.
/// 2. It still runs: the agent copy exits non-zero so launchd tries again later; any other copy
///    exits 0 and leaves the running one alone.
/// 3. A copy not started by launchd while the agent is on (opened from Finder, Spotlight or
///    install-host.sh) starts the agent (`launchctl kickstart`) and exits, so the running copy is
///    always the one launchd watches.
enum HostLaunch {
    /// launchd sets it for the agent (EnvironmentVariables in the plist).
    static let agentEnvironment = "DECKOS_LAUNCH_AGENT"
    static let handOverWait: TimeInterval = 5
    /// EX_TEMPFAIL: launchd starts the agent again after its throttle interval.
    static let retryExitCode: Int32 = 75

    private static let log = Logger(subsystem: "com.efegunay.deckos.host", category: "launch")
    private static var termSource: DispatchSourceSignal?

    static var isAgent: Bool { ProcessInfo.processInfo.environment[agentEnvironment] == "1" }

    /// Runs before the app starts. May exit the process (steps 2 and 3).
    static func prepare() {
        installTermHandler()
        guard LoginItem.isInstalled else { return }
        if waitForOtherInstances() {
            log.notice("another DeckHost still runs; \(isAgent ? "retrying later" : "leaving it", privacy: .public)")
            exit(isAgent ? retryExitCode : 0)
        }
        LoginItem.migrateFromMainApp()
        if !isAgent, LoginItem.agentEnabled {
            if kickstartAgent() {
                log.notice("agent is on; started it and leaving")
                exit(0)
            }
            log.error("could not start the launch agent; running without restart on crash")
        }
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

    /// `launchctl kickstart gui/<uid>/<label>`: fixed program and arguments, no shell (K3).
    /// Starts the agent if it is loaded and not running; does nothing to a running one.
    @discardableResult
    static func kickstartAgent() -> Bool {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/launchctl")
        process.arguments = ["kickstart", "gui/\(getuid())/\(LoginItem.agentLabel)"]
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        do {
            try process.run()
        } catch {
            return false
        }
        process.waitUntilExit()
        return process.terminationStatus == 0
    }

    /// This copy was not started by launchd but the agent is on (just turned on, or approved
    /// later in System Settings): start the agent and leave, so launchd's copy runs. Stays if
    /// the agent cannot be started, so DeckHost never just disappears.
    static func handOverToAgentIfNeeded() {
        guard !isAgent, LoginItem.agentEnabled, kickstartAgent() else { return }
        handOver()
    }

    /// Leaves this process so a new copy can take over (called after the agent was turned on or
    /// off). The new copy waits for this one in step 1.
    static func handOver() {
        log.notice("handing over to a new DeckHost")
        NSApplication.shared.terminate(nil)
    }

    /// Starts a new copy through Launch Services (outside this launchd job, so it survives the
    /// job being removed), then calls `then` on the main queue.
    static func openNewInstance(then: @escaping (Bool) -> Void) {
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.createsNewApplicationInstance = true
        configuration.activates = false
        NSWorkspace.shared.openApplication(at: Bundle.main.bundleURL, configuration: configuration) { app, _ in
            DispatchQueue.main.async { then(app != nil) }
        }
    }

    /// SIGTERM (install-host.sh, logout, launchd removing the job) is a normal quit: exit 0, so
    /// launchd does not start DeckHost again. If the main queue is stuck, exit after 3 s anyway.
    private static func installTermHandler() {
        signal(SIGTERM, SIG_IGN)
        let source = DispatchSource.makeSignalSource(signal: SIGTERM, queue: .global(qos: .userInitiated))
        source.setEventHandler {
            DispatchQueue.main.async { NSApplication.shared.terminate(nil) }
            DispatchQueue.global().asyncAfter(deadline: .now() + 3) { exit(0) }
        }
        source.resume()
        termSource = source
    }
}
