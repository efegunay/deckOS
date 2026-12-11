import AppKit
import Sparkle

/// In-app updates with Sparkle (security.md 14.2, docs/release.md).
///
/// The feed (`SUFeedURL`, HTTPS, signed) lists one signed .dmg made by `scripts/release-host.sh`.
/// Sparkle installs an update only if its EdDSA signature matches this copy's `SUPublicEDKey`.
/// The release script builds every release with the same Developer ID identity, so the host key
/// and the macOS permissions stay (security.md 4.1). Sparkle asks before it installs.
///
/// Only a Release copy in an Applications folder with a public key updates itself: an Xcode Run
/// (Debug) or a copy built without the key (no Sparkle key in the Keychain yet) never does.
final class AppUpdater: NSObject, SPUStandardUserDriverDelegate {
    private var controller: SPUStandardUpdaterController?
    private var observation: NSKeyValueObservation?
    /// Called on the main queue when "Check for Updates…" becomes usable or not.
    var onChange: ((Bool) -> Void)?

    /// True when this copy can update itself at all (the menu shows the row only then).
    private(set) var isAvailable = false

    override init() {
        super.init()
        #if !DEBUG
        let key = Bundle.main.object(forInfoDictionaryKey: "SUPublicEDKey") as? String ?? ""
        let feed = Bundle.main.object(forInfoDictionaryKey: "SUFeedURL") as? String ?? ""
        guard !key.isEmpty, feed.hasPrefix("https://"), LoginItem.isInstalled else { return }
        let controller = SPUStandardUpdaterController(startingUpdater: true, updaterDelegate: nil,
                                                      userDriverDelegate: self)
        self.controller = controller
        isAvailable = true
        observation = controller.updater.observe(\.canCheckForUpdates, options: [.initial, .new]) {
            [weak self] updater, _ in
            let can = updater.canCheckForUpdates
            DispatchQueue.main.async { self?.onChange?(can) }
        }
        #endif
    }

    var canCheck: Bool { controller?.updater.canCheckForUpdates ?? false }

    func checkForUpdates() {
        NSApp.activate(ignoringOtherApps: true)
        controller?.checkForUpdates(nil)
    }

    // A menu bar app: a daily check never steals focus (a game or a stream may be in front);
    // Sparkle shows its alert behind. Only a check from the menu comes to the front.
    var supportsGentleScheduledUpdateReminders: Bool { true }

    func standardUserDriverWillHandleShowingUpdate(_ handleShowingUpdate: Bool,
                                                   forUpdate update: SUAppcastItem,
                                                   state: SPUUserUpdateState) {
        if handleShowingUpdate && state.userInitiated { NSApp.activate(ignoringOtherApps: true) }
    }
}
