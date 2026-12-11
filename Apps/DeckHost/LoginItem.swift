import Foundation
import os
import ServiceManagement

/// "Open at login" for DeckHost itself, as a per-user launch agent (`SMAppService.agent`,
/// macOS 13+) so launchd also starts it again after a crash (HostLaunch, security.md 14.1). macOS
/// keeps the setting and shows it in System Settings > General > Login Items; DeckHost stores
/// nothing. Only an installed copy (/Applications or ~/Applications, `scripts/install-host.sh`)
/// may register: a build run from Xcode lives in DerivedData and would start that stale copy.
/// Earlier builds used `SMAppService.mainApp`; `migrateFromMainApp` moves that choice over once.
enum LoginItem {
    enum State: Equatable {
        case off
        case on
        /// Registered, but the user turned it off in System Settings (or must approve it there).
        case needsApproval
        /// Not in an Applications folder; the switch is disabled.
        case notInstalled
    }

    /// Label and file name of Contents/Library/LaunchAgents/<agentLabel>.plist (project.yml).
    static let agentLabel = "com.efegunay.deckos.host.agent"
    private static var agent: SMAppService { SMAppService.agent(plistName: "\(agentLabel).plist") }

    static var state: State {
        guard isInstalled else { return .notInstalled }
        switch agent.status {
        case .enabled: return .on
        case .requiresApproval: return .needsApproval
        default: return SMAppService.mainApp.status == .enabled ? .on : .off
        }
    }

    static var agentEnabled: Bool { isInstalled && agent.status == .enabled }

    /// Returns nil on success, or a short Turkish reason for the panel. Turning it on or off
    /// restarts DeckHost once, so the running copy is the one launchd watches (or not).
    static func set(_ on: Bool) -> String? {
        guard isInstalled else { return "Önce uygulamayı kur (scripts/install-host.sh)." }
        do {
            if on {
                try agent.register()
                try? SMAppService.mainApp.unregister()
                // The caller then hands over (HostController.updateLoginItem): the agent starts
                // (RunAtLoad) and waits for this copy to leave.
            } else {
                try? SMAppService.mainApp.unregister()
                guard HostLaunch.isAgent else {
                    try agent.unregister()
                    return nil
                }
                // Removing the job stops this copy: start a plain one first; it waits for us.
                HostLaunch.openNewInstance { opened in
                    do {
                        try agent.unregister()
                    } catch {
                        Logger(subsystem: "com.efegunay.deckos.host", category: "launch")
                            .error("agent unregister failed: \(error.localizedDescription, privacy: .public)")
                    }
                    if opened { HostLaunch.handOver() }
                }
            }
            return nil
        } catch {
            return "Giriş öğesi değiştirilemedi: \(error.localizedDescription)"
        }
    }

    /// An earlier build registered `SMAppService.mainApp`: register the agent instead, once.
    static func migrateFromMainApp() {
        guard isInstalled, SMAppService.mainApp.status == .enabled, agent.status != .enabled else { return }
        do {
            try agent.register()
            try SMAppService.mainApp.unregister()
        } catch {
            Logger(subsystem: "com.efegunay.deckos.host", category: "launch")
                .error("login item migration failed: \(error.localizedDescription, privacy: .public)")
        }
    }

    static func openSystemSettings() {
        SMAppService.openSystemSettingsLoginItems()
    }

    /// The running bundle is directly inside /Applications or ~/Applications.
    static var isInstalled: Bool {
        let parent = Bundle.main.bundleURL.resolvingSymlinksInPath().deletingLastPathComponent().path
        let home = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Applications").path
        return parent == "/Applications" || parent == home
    }
}
