import Foundation
import ServiceManagement

/// "Open at login" for DeckHost itself (`SMAppService.mainApp`, macOS 13+). macOS keeps the
/// setting and shows it in System Settings > General > Login Items; DeckHost stores nothing.
/// Only an installed copy (/Applications or ~/Applications, `scripts/install-host.sh`) may
/// register: a build run from Xcode lives in DerivedData and would start that stale copy at login.
enum LoginItem {
    enum State: Equatable {
        case off
        case on
        /// Registered, but the user turned it off in System Settings (or must approve it there).
        case needsApproval
        /// Not in an Applications folder; the switch is disabled.
        case notInstalled
    }

    static var state: State {
        guard isInstalled else { return .notInstalled }
        switch SMAppService.mainApp.status {
        case .enabled: return .on
        case .requiresApproval: return .needsApproval
        default: return .off
        }
    }

    /// Returns nil on success, or a short Turkish reason for the panel.
    static func set(_ on: Bool) -> String? {
        guard isInstalled else { return "Önce uygulamayı kur (scripts/install-host.sh)." }
        do {
            if on {
                try SMAppService.mainApp.register()
            } else {
                try SMAppService.mainApp.unregister()
            }
            return nil
        } catch {
            return "Giriş öğesi değiştirilemedi: \(error.localizedDescription)"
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
