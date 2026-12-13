import AppKit
import CoreImage.CIFilterBuiltins
import DeckCore
import SwiftUI

/// Mac host: menu bar item (status, devices, attention items), the Settings window
/// (SettingsWindow.swift) and the pairing window. Keys and pages are `config.json`
/// (docs/config.md), edited by hand and reloaded.
/// Started by `DeckHostMain` (ClaudeChannelHelper.swift) unless DeckHost runs as a channel helper.
struct DeckHostApp: App {
    @State private var controller = HostController()

    var body: some Scene {
        MenuBarExtra {
            HostPanel(controller: controller)
        } label: {
            // Filled while an iPad is connected; a warning sign when something needs the user.
            Image(systemName: controller.needsAttention ? "exclamationmark.triangle"
                  : (controller.connectedIDs.isEmpty ? "square.grid.3x3" : "square.grid.3x3.fill"))
                .accessibilityLabel("deckOS")
                .accessibilityValue(controller.needsAttention ? "Needs attention"
                                    : controller.connectedIDs.isEmpty ? "" : "Connected")
        }
        .menuBarExtraStyle(.window)
        Window("Pair Device", id: "pair") {
            PairingView(controller: controller)
        }
        .windowResizability(.contentMinSize)
        Settings {
            SettingsView(controller: controller)
        }
        .windowResizability(.contentMinSize)
    }
}

@Observable
final class HostController {
    var status = "Starting…"
    var devices: [PairedDevice] = []
    var invite: PairingInvite?
    /// The VPN address put in the QR (`a`, protocol.md 10), if VPN access is on.
    var inviteAddress: String?
    /// "Allow access over VPN" (security.md 9) and what Settings says about it.
    var allowVPN = false
    var vpnAddress: String?
    var fixedPortUnavailable = false
    var pending: PendingPairing?
    var pairedName: String?
    /// Why `config.json` was not loaded, for the panel and Settings.
    var configError: String?
    /// The new page layouts could not be saved (config.md "Layouts after an update"); the file
    /// loaded and runs as it is.
    var layoutUpdateError: String?
    /// What "Use New Layout…" did last, or why it failed (config.md "Use New Layout").
    var newLayoutNote: String?
    /// Permissions the configured actions need and the host does not have (security.md 10).
    var missingPermissions: Set<HostPermission> = []
    /// Connected display names, for `app.open` `display` (config.md).
    var displayNames: [String] = []
    /// The page editor's display choices: shown name and the value saved in `display`.
    var displayChoices: [(String, String)] = []

    static func cut(_ s: String, bytes: Int) -> String {
        var out = ""
        for ch in s where out.utf8.count + String(ch).utf8.count <= bytes { out.append(ch) }
        return out
    }
    /// Result of "Install Claude Code bridge" (security.md 5.2), shown in Settings.
    var claudeBridgeNote: String?
    /// Whether Claude Code has the deckOS settings and scripts (SetupAssistant.swift); nil until checked.
    var claudeSetUp: Bool?
    /// The push row's note (security.md 5.11).
    var pushNote: String?
    /// What "Install Script" for FL Studio did, for Settings.
    var flStudioNote: String?
    var abletonNote: String?
    /// Why the Claude Code token receiver is not running (security.md 5.3).
    var tokenReceiverError: String?
    /// Weather tile city (`settings.weatherCity`) and why it has no data (security.md 5.7).
    var weatherCity = OpenMeteo.defaultCity
    var weatherError: String?
    /// OBS connection for the panel; nil while no key uses OBS (security.md 5.12).
    var obsStatus: String?
    /// Paired devices with a live, authenticated connection.
    var connectedIDs: Set<String> = []
    /// "Send Claude Code permission prompts to the iPad" (`settings.claudeApprovals`,
    /// security.md 5.5) and why the hook's socket is not open, if it is not.
    var claudeApprovals = false
    var claudePermissionError: String?
    /// "Allow replies to Claude" (`settings.claudeReplies`, security.md 5.16), its socket error
    /// and how many sessions were started with the channel.
    var claudeReplies = false
    var claudeChannelError: String?
    var claudeChannelCount = 0
    var claudeChannelNote: String?
    /// Automatic page rules and the idle return as the running config has them (config.md
    /// "Automatic Pages"), the pages they may show, and why the last edit was refused.
    var autoPageRules: [AutoPageRule] = []
    var autoPageTargets: [PageConfig] = []
    var idleHomeMinutes = AutoPages.defaultIdleHomeMinutes
    var autoPageError: String?
    /// "Open at login" (LoginItem.swift) and why the last change failed.
    var loginItem = LoginItem.State.off
    var loginItemError: String?
    /// In-app updates (AppUpdater.swift, security.md 14.2).
    let updater = AppUpdater()
    var canCheckForUpdates = false
    /// The Settings window's tab, set before the window is opened from the panel.
    var settingsTab = SettingsTab.general
    /// The running config, for the page editor (PageEditorView.swift); why its last edit was
    /// refused; and the configs before its edits, for Undo.
    var editorConfig: HostConfig?
    var pageEditError: String?
    var canUndoPageEdit = false
    /// Each editor save as (before, after). Undo works only while the running config is the
    /// last `after`, and a change made elsewhere (a Settings switch, a hand edit) clears the
    /// list, so Undo never takes back anything but the editor's own changes.
    private var pageUndo: [(before: HostConfig, after: HostConfig)] = []

    /// A missing permission or a config error: the menu bar icon shows a warning.
    var needsAttention: Bool { configError != nil || missingPermissions.contains(.accessibility) }

    private var server: HostServer?

    init() {
        let hostID = HostStore.hostID()
        do {
            let identity = try HostIdentity.loadOrCreate(hostID: hostID)
            var (config, configError) = HostStore.loadConfig()
            // Layouts that came with this update, before any device connects (config.md
            // "Layouts after an update"). Only a file that loaded is ever written.
            if configError == nil {
                do {
                    config = try HostStore.addMissingLayouts(to: config).config
                    // The Codex page, once, when Codex is on this Mac (security.md 5.15).
                    config = try HostStore.addCodexPageIfFound(to: config)
                    // The Antigravity page, once, when Antigravity is on this Mac (security.md 5.21).
                    config = try HostStore.addAntigravityPageIfFound(to: config)
                    // Upgrade an untouched earlier Antigravity page once to usage rings.
                    config = try HostStore.upgradeAntigravityPageIfUntouched(in: config)
                } catch {
                    layoutUpdateError = Self.layoutUpdateFailure(error)
                }
            }
            self.configError = configError
            let core = HostCore(hostID: hostID, registry: HostStore.loadDevices(), config: config,
                                grid: HostStore.grid, app: Self.appInfo)
            let server = HostServer(core: core, identity: identity)
            server.onEvent = { [weak self] in self?.handle($0) }
            self.server = server
            devices = core.registry.devices
            status = devices.isEmpty ? "No paired devices" : "Off"
            server.start()
            updatePermissions()
            updateRemoteAccess()
            updateClaudeApprovals()
            updateWeather()
            updateAutoPages()
            updateLoginItem()
            updater.onChange = { [weak self] in self?.canCheckForUpdates = $0 }
            canCheckForUpdates = updater.canCheck
            // Opened outside launchd while "Open at Login" is on: let launchd's copy take over
            // once this one has launched (security.md 14.1).
            DispatchQueue.main.async { HostLaunch.handOverToAgentIfNeeded() }
            // First launch with nothing paired: the setup assistant explains the permissions.
            if SetupWindow.shouldOpenAtLaunch(devices: devices) {
                DispatchQueue.main.async { [weak self] in
                    if let self { SetupWindow.shared.show(controller: self) }
                }
            } else if missingPermissions.contains(.accessibility) {
                // Ask once at launch if a configured key needs it; the menu explains it later.
                Permissions.requestAccessibility()
            }
        } catch {
            status = "Could not prepare the host key: \(error)"
        }
    }

    static var appInfo: AppInfo {
        let info = Bundle.main.infoDictionary
        return AppInfo(name: "DeckHost", version: info?["CFBundleShortVersionString"] as? String ?? "0",
                       build: info?["CFBundleVersion"] as? String ?? "0")
    }

    func startPairing() {
        pending = nil
        pairedName = nil
        invite = server?.openPairing()
        inviteAddress = server?.vpnAddress
    }

    func stopPairing() {
        server?.cancelPairing()
        invite = nil
        pending = nil
    }

    func answer(accept: Bool) {
        guard let p = pending else { return }
        // Only claim success if the device was really stored (the 60 s confirm may have passed).
        let stored = server?.resolvePairing(deviceID: p.deviceID, accepted: accept) ?? false
        pending = nil
        invite = nil
        pairedName = stored ? p.deviceName : nil
    }

    func remove(_ device: PairedDevice) {
        server?.removeDevice(id: device.deviceID)
    }

    // MARK: Configuration (docs/config.md)

    func editConfig() {
        // Make sure the file exists (first launch writes it), then open it in the default JSON
        // editor; without one, show it in Finder (TextEdit's smart quotes would break JSON).
        if !FileManager.default.fileExists(atPath: HostStore.configURL.path) { _ = HostStore.loadConfig() }
        let url = HostStore.configURL
        if NSWorkspace.shared.urlForApplication(toOpen: url) != nil {
            NSWorkspace.shared.open(url)
        } else {
            NSWorkspace.shared.activateFileViewerSelecting([url])
        }
    }

    func showConfigInFinder() {
        if !FileManager.default.fileExists(atPath: HostStore.configURL.path) { _ = HostStore.loadConfig() }
        NSWorkspace.shared.activateFileViewerSelecting([HostStore.configURL])
    }

    /// Everything the Settings window shows that can change outside DeckHost.
    func refreshForSettings() {
        loginItemError = nil
        updateLoginItem()
        updateClaudeSetUp()
        updateAutoPages()
        updateWeather()
    }

    /// Reads `config.json` again. A bad file keeps the running configuration.
    /// No fallback here: a missing, unreadable or invalid file never replaces the running
    /// configuration and is never written over (docs/config.md).
    func reloadConfig() {
        let config: HostConfig
        do {
            config = try HostStore.readConfigFile()
        } catch {
            configError = HostStore.describe(error)
            return
        }
        configError = nil
        // A file from before an update (a restored backup): add its missing layouts once, then
        // send it to every connected device like any reload (config.md "Layouts after an update").
        var running = config
        layoutUpdateError = nil
        do {
            running = try HostStore.addMissingLayouts(to: config).config
            running = try HostStore.addCodexPageIfFound(to: running)
            running = try HostStore.addAntigravityPageIfFound(to: running)
            running = try HostStore.upgradeAntigravityPageIfUntouched(in: running)
        } catch {
            layoutUpdateError = Self.layoutUpdateFailure(error)
        }
        server?.replaceConfig(running)
        configReplaced()
    }

    /// "Use New Layout…" (config.md "Use New Layout", NewLayout.swift): asks first, then backs up
    /// config.json, saves the new default pages with the user's own keys moved to Deck, and
    /// reloads. A file that does not load, or a failed backup or save, changes nothing.
    func useNewLayout() {
        let alert = NSAlert()
        alert.messageText = "Use the New Layout?"
        alert.informativeText = "Home, Claude, Codex, Mixer, Music, Deck and Apps get the new default pages: "
            + "Needs You and the Mac tiles on Home, no Mac page, no tokens-per-minute tiles. Keys you added "
            + "to those pages move to the Deck page. Your other pages and settings stay. A backup of "
            + "config.json is saved first."
        alert.addButton(withTitle: "Use New Layout")
        alert.addButton(withTitle: "Cancel")
        NSApp.activate(ignoringOtherApps: true)
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        do {
            let result = try HostStore.useNewLayout()
            var parts = ["New layout in use. A backup is in the backups folder."]
            if !result.movedKeys.isEmpty {
                parts.append("Moved to Deck: \(result.movedKeys.joined(separator: ", ")).")
            }
            if !result.droppedControls.isEmpty {
                parts.append("Removed: \(result.droppedControls.joined(separator: ", ")) (no room on Deck, "
                             + "a tile, a fader or a page key).")
            }
            if !result.removedPages.isEmpty {
                parts.append("Removed pages: \(result.removedPages.joined(separator: ", ")) (the new Apps "
                             + "and Mixer pages replace them).")
            }
            if result.removedRules > 0 {
                parts.append("Removed \(result.removedRules) automatic page rule(s) to removed pages.")
            }
            newLayoutNote = parts.joined(separator: " ")
        } catch {
            newLayoutNote = "Could not use the new layout, nothing changed: \(HostStore.describe(error))"
            return
        }
        reloadConfig()
    }

    /// The menu's line when the new layouts could not be saved; the file runs as it is and the
    /// next launch or Reload tries again.
    private static func layoutUpdateFailure(_ error: Error) -> String {
        "Could not add the new page layouts to config.json: \(error.localizedDescription)"
    }

    // MARK: Remote access (security.md 9)

    /// The menu switch. Saved in `config.json` (`settings.allowVPN`, docs/config.md): the file
    /// is read again and only this setting changes, so a file that does not load is never
    /// overwritten. Edits saved but not yet reloaded are loaded with it.
    func setAllowVPN(_ on: Bool) {
        setSetting { $0.settings.allowVPN = on }
    }

    // MARK: Weather (security.md 5.7)

    /// The Settings city field. Saved in `config.json` (`settings.weatherCity`) the same way as
    /// the VPN switch: the file is read again and only this setting changes.
    func setWeatherCity(_ text: String) {
        guard let server else { return }
        let city = OpenMeteo.city(text)
        guard city != OpenMeteo.city(server.core.config.settings.weatherCity) else { return updateWeather() }
        setSetting { $0.settings.weatherCity = city }
    }

    func updateWeather() {
        weatherCity = OpenMeteo.city(server?.core.config.settings.weatherCity)
        weatherError = server?.weatherFailure
        obsStatus = server?.obsStatus
    }

    // MARK: Automatic pages (config.md "Automatic Pages", protocol.md 7.3)

    /// A change from the "Automatic Pages" window. Saved in `config.json` the same way as the
    /// VPN switch: the file is read again and only `autoPages` / `idleHomeMinutes` change, so a
    /// file that does not load is never overwritten. If the file's rules are not the ones the
    /// window shows (edited by hand, not reloaded), nothing is written.
    /// The rules the window showed must still be in the file at the same places.
    func editAutoPages(_ edit: AutoPageEdit) {
        guard let server else { return }
        let loaded: HostConfig
        do {
            loaded = try HostStore.readConfigFile()
        } catch {
            configError = HostStore.describe(error)
            autoPageError = "Could not read config.json: \(HostStore.describe(error))"
            return updateAutoPages()
        }
        configError = nil
        guard loaded.autoPages == autoPageRules else {
            autoPageError = "config.json was edited by hand; Reload first."
            return updateAutoPages()
        }
        let config: HostConfig
        do {
            config = try loaded.applying(edit)
        } catch {
            autoPageError = Self.describe(error as? AutoPageEditError)
            return updateAutoPages()
        }
        do {
            try HostStore.saveConfig(config)
        } catch {
            autoPageError = "Could not save: \(error.localizedDescription)"
            return updateAutoPages()
        }
        autoPageError = nil
        server.replaceConfig(config)
        configReplaced()
    }

    // MARK: Page editor (config.md "Page Editor")

    /// A change from the page editor, saved at once and sent to every connected device. Saved
    /// like the automatic page rules: the file is read again, and nothing is written if it is
    /// not the config that is running (edited by hand and not reloaded) or does not load.
    /// The first save of a run backs up the file first.
    func editPages(_ edit: PageEdit) {
        commitPages { try $0.applying(edit, grid: HostStore.grid) }
        guard pageEditError == nil else { return }
        let defaults = UserDefaults.standard
        switch edit {
        case .removePage(let pageID) where pageID == CodexPage.pageID:
            defaults.set(true, forKey: HostStore.codexPageDismissedKey)
        case .removePage(let pageID) where pageID == AntigravityPage.pageID:
            defaults.set(true, forKey: HostStore.antigravityPageDismissedKey)
        case .addTemplate(.codex):
            defaults.set(false, forKey: HostStore.codexPageDismissedKey)
            defaults.set(HostStore.aiPageOfferVersion, forKey: HostStore.codexPageOfferedVersionKey)
        case .addTemplate(.antigravity):
            defaults.set(false, forKey: HostStore.antigravityPageDismissedKey)
            defaults.set(HostStore.aiPageOfferVersion, forKey: HostStore.antigravityPageOfferedVersionKey)
        default:
            break
        }
    }

    func hasPage(_ pageID: String) -> Bool {
        autoPageTargets.contains { $0.pageID == pageID }
    }

    func ensureCodexPage() {
        ensureAIPage { try HostStore.ensureCodexPage() }
    }

    func ensureAntigravityPage() {
        ensureAIPage { try HostStore.ensureAntigravityPage() }
    }

    private func ensureAIPage(_ apply: () throws -> HostConfig?) {
        guard let server else { return }
        do {
            guard let updated = try apply() else { return }
            configError = nil
            server.replaceConfig(updated)
            configReplaced()
        } catch {
            layoutUpdateError = Self.layoutUpdateFailure(error)
        }
    }

    /// Adds a key on iPad portrait or an iPhone layout as one change (one save, one Undo): the
    /// layout is first frozen as shown (so no other key moves), then the key goes on
    /// the iPad layout at `baseSlot`, then to `slot` in `variant`.
    func addKey(pageID: String, variant: LayoutVariant, at slot: GridSlot, baseSlot: GridSlot) {
        commitPages { loaded in
            var config = loaded
            config = try config.applying(.customize(pageID: pageID, variant: variant), grid: HostStore.grid)
            // A customized layout can still leave keys without an entry (placed automatically);
            // freeze every key where it is shown, so the new one moves nobody (Codex #95).
            if let p = config.pages.firstIndex(where: { $0.pageID == pageID }),
               let shown = config.pages[p].resolvedLayout(variant) {
                config.pages[p].layouts[variant] = shown
            }
            let before = Set(config.pages.flatMap { $0.controls.map(\.controlID) })
            let added = try config.applying(.addKey(pageID: pageID, at: baseSlot, title: "New Key", action: nil),
                                            grid: HostStore.grid)
            guard let id = added.pages.first(where: { $0.pageID == pageID })?
                .controls.first(where: { !before.contains($0.controlID) })?.controlID else { return added }
            return try added.applying(.moveControl(controlID: id, variant: variant, to: slot), grid: HostStore.grid)
        }
    }

    func undoPageEdit() {
        guard let previous = pageUndo.last?.before else { return }
        guard server?.core.config == pageUndo.last?.after else {
            pageUndo.removeAll()
            canUndoPageEdit = false
            pageEditError = "Undo is not available after a change made outside the editor."
            return
        }
        commitPages(undo: true) { _ in previous }
    }

    private func commitPages(undo: Bool = false, _ change: (HostConfig) throws -> HostConfig) {
        guard let server else { return }
        let loaded: HostConfig
        do {
            loaded = try HostStore.readConfigFile()
        } catch {
            pageEditError = "Could not read config.json: \(HostStore.describe(error))"
            return
        }
        guard loaded == server.core.config else {
            pageEditError = "config.json was changed outside the editor. Reload first."
            return
        }
        let next: HostConfig
        do {
            next = try change(loaded)
        } catch let error as PageEditError {
            pageEditError = error.message
            return
        } catch {
            pageEditError = "Could not make the change."
            return
        }
        guard next != loaded else {
            pageEditError = nil
            return
        }
        do {
            try HostStore.backUpConfigOnce()
            try HostStore.saveConfig(next)
        } catch {
            pageEditError = "Could not save: \(error.localizedDescription)"
            return
        }
        if undo {
            pageUndo.removeLast()
        } else {
            if let last = pageUndo.last, last.after != loaded { pageUndo.removeAll() }
            pageUndo.append((loaded, next))
            if pageUndo.count > 50 { pageUndo.removeFirst() }
        }
        canUndoPageEdit = !pageUndo.isEmpty
        pageEditError = nil
        configError = nil
        server.replaceConfig(next)
        configReplaced()
    }

    func updateAutoPages() {
        let config = server?.core.config
        editorConfig = config
        autoPageRules = config?.autoPages ?? []
        autoPageTargets = config?.pages ?? []
        idleHomeMinutes = config?.settings.idleHomeMinutes ?? AutoPages.defaultIdleHomeMinutes
    }

    private static func describe(_ error: AutoPageEditError?) -> String {
        switch error {
        case .tooManyRules?: return "At most \(AutoPages.maxRules) rules are allowed."
        case .unknownPage(let page)?: return "Page not found: \(page)"
        case .badApp?: return "Choose an app or enter a bundle ID (e.g. us.zoom.xos)."
        case .duplicate?: return "There is already a rule for this condition."
        case .badIndex?, .badMinutes?, nil: return "Could not make the change."
        }
    }

    // MARK: Claude Code permission prompts (security.md 5.5)

    /// The menu switch. Saved in `config.json` (`settings.claudeApprovals`, docs/config.md) the
    /// same way as the VPN switch: the file is read again and only this setting changes.
    /// Turning it off answers open prompts `none` and closes the iPad's cards.
    func setClaudeApprovals(_ on: Bool) {
        setSetting { $0.settings.claudeApprovals = on }
    }

    /// The "Allow replies to Claude" switch (`settings.claudeReplies`, security.md 5.16), saved
    /// like the approvals switch. Off: every reply and target key is disabled at once.
    func setClaudeReplies(_ on: Bool) {
        setSetting { $0.settings.claudeReplies = on }
    }

    /// One setting of `config.json`: the file is read again and only this setting changes, so a
    /// file that does not load is never overwritten. On a failure the switches show the running
    /// config again.
    private func setSetting(_ change: (inout HostConfig) -> Void) {
        guard let server else { return }
        let loaded: HostConfig
        do {
            loaded = try HostStore.readConfigFile()
        } catch {
            configError = HostStore.describe(error)
            return configReplaced()
        }
        configError = nil
        var config = loaded
        change(&config)
        do {
            try HostStore.saveConfig(config)
        } catch {
            configError = "Could not save the setting: \(error.localizedDescription)"
            return configReplaced()
        }
        server.replaceConfig(config)
        configReplaced()
    }

    /// The published values that mirror the running config, read again.
    private func configReplaced() {
        updatePermissions()
        updateRemoteAccess()
        updateClaudeApprovals()
        updateWeather()
        updateAutoPages()
    }

    /// "May answer Claude permission prompts" for one device (devices.json, security.md 5.5).
    func setClaudeApprovals(_ device: PairedDevice, _ on: Bool) {
        server?.setClaudeApprovals(deviceID: device.deviceID, on)
    }

    /// Per device, off by default (security.md 5.16 "Typed text").
    func setClaudeCompose(_ device: PairedDevice, _ on: Bool) {
        server?.setClaudeCompose(deviceID: device.deviceID, on)
    }

    func setClaudeComposeConfirm(_ device: PairedDevice, _ on: Bool) {
        server?.setClaudeComposeConfirm(deviceID: device.deviceID, on)
    }

    private func updateClaudeApprovals() {
        claudeApprovals = server?.core.config.settings.claudeApprovals ?? false
        claudePermissionError = server?.claudePermissionFailure
        claudeReplies = server?.core.config.settings.claudeReplies ?? false
        claudeChannelError = server?.claudeChannelFailure
        claudeChannelCount = server?.claudeChannelCount ?? 0
    }

    private func updateRemoteAccess() {
        allowVPN = server?.core.config.settings.allowVPN ?? false
        vpnAddress = server?.vpnAddress
        fixedPortUnavailable = server?.fixedPortUnavailable ?? false
    }

    // MARK: Open at login

    /// Read again whenever the panel opens: the user can change it in System Settings.
    func updateLoginItem() {
        loginItem = LoginItem.state
    }

    func setLoginItem(_ on: Bool) {
        loginItemError = LoginItem.set(on)
        updateLoginItem()
        if loginItem == .needsApproval { LoginItem.openSystemSettings() }
    }

    func openLoginItemSettings() {
        LoginItem.openSystemSettings()
    }

    /// Copies a `curl` example for push tiles; `renew` writes a new token first (security.md 5.11).
    func copyPushExample(renew: Bool = false) {
        guard let example = server?.pushExample(renew: renew) else {
            pushNote = "Could not write the token file."
            return
        }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(example, forType: .string)
        pushNote = renew ? "New token written, example on the clipboard. The old token no longer works."
            : "curl example on the clipboard. Token: ~/Library/Application Support/deckOS/push-auth"
    }

    /// Copies the FL Studio mixer script into FL Studio's folder (security.md 5.13).
    func installFLStudioScript() {
        do {
            try FLStudioScript.install()
            flStudioNote = "Script installed. In FL Studio: Options \u{2192} MIDI Settings (F10), select the "
                + "\u{201C}deckOS\u{201D} input, turn on Enable and set Controller type to \u{201C}deckOS\u{201D}. "
                + "Then select \u{201C}deckOS\u{201D} in the Output list and give both the same Port number. "
                + "If it is not listed, restart FL Studio."
        } catch {
            flStudioNote = FLStudioScript.describe(error)
        }
    }

    /// Copies the Ableton Live mixer script into Live's User Library (security.md 5.13).
    func installAbletonScript() {
        do {
            try AbletonScript.install()
            abletonNote = "Script installed. Restart Live, then in Settings \u{2192} Link, Tempo & MIDI choose "
                + "\u{201C}deckOS\u{201D} as a Control Surface, with \u{201C}deckOS\u{201D} as its Input and Output."
        } catch {
            abletonNote = AbletonScript.describe(error)
        }
    }

    /// Asks for the OBS WebSocket password in a secure field and stores it in the Keychain
    /// (security.md 5.12). An empty answer deletes it.
    func askOBSPassword() {
        let alert = NSAlert()
        alert.messageText = "OBS WebSocket Password"
        alert.informativeText = "The password in OBS → Tools → WebSocket Server Settings. Stored in the Keychain; "
            + "use a strong password."
        let field = NSSecureTextField(frame: NSRect(x: 0, y: 0, width: 240, height: 24))
        alert.accessoryView = field
        alert.addButton(withTitle: "Save")
        alert.addButton(withTitle: "Cancel")
        NSApp.activate(ignoringOtherApps: true)
        alert.window.initialFirstResponder = field
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        guard OBSPassword.save(field.stringValue) else {
            obsStatus = "Could not save the password to the Keychain"
            return
        }
        server?.obsPasswordChanged()
    }

    // MARK: Permissions (security.md 10)

    func requestAccessibility() {
        Permissions.requestAccessibility()
        Permissions.openSettings(.accessibility)
    }

    /// Writes the status line bridge and hook script and copies the `statusLine`, `env` and
    /// `hooks` settings for `~/.claude/settings.json` (protocol.md 7.6, security.md 5.2-5.4), for "Copy Settings Instead"; nothing is written to that file here.
    func installClaudeBridge() {
        do {
            let setting = try ClaudeBridge.install()
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(setting, forType: .string)
            claudeBridgeNote = "Setting copied to the clipboard: add it to ~/.claude/settings.json."
        } catch {
            claudeBridgeNote = "Could not write the bridge: \(error.localizedDescription)"
        }
    }

    /// Checks Claude Code's settings for the panel row, off the main queue (reads settings.json).
    func updateClaudeSetUp() {
        DispatchQueue.global(qos: .utility).async { [weak self] in
            let done = ClaudeSetup.check().isSetUp
            DispatchQueue.main.async { self?.claudeSetUp = done }
        }
    }

    func openSetupAssistant(step: SetupStep? = nil) {
        SetupWindow.shared.show(controller: self, step: step)
    }

    /// Copies the two Terminal lines that register DeckHost as the `deckos` channel and add the
    /// `claude-deck` alias (security.md 5.16). DeckHost never edits `~/.claude.json` or shell files.
    func copyClaudeChannelSetup() {
        let path = (Bundle.main.executablePath ?? "/Applications/DeckHost.app/Contents/MacOS/DeckHost")
            .replacingOccurrences(of: "'", with: "'\\''")
        let lines = "claude mcp add --scope user deckos -- '\(path)' \(ClaudeChannelHelper.argument)\n"
            + "alias claude-deck='claude --dangerously-load-development-channels server:deckos'\n"
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(lines, forType: .string)
        let note = "Commands copied to the clipboard: run them in Terminal and add the alias to ~/.zshrc."
        claudeChannelNote = note
        // The note gives way to the live state (sessions, errors) after a while.
        DispatchQueue.main.asyncAfter(deadline: .now() + 20) { [weak self] in
            if self?.claudeChannelNote == note { self?.claudeChannelNote = nil }
        }
    }

    func openAutomationSettings() {
        Permissions.openSettings(.automation)
    }

    /// Accessibility is tracked live; Automation is asked by macOS on first use, so it is listed
    /// whenever a configured action needs it.
    private func updatePermissions() {
        guard let core = server?.core else { return }
        var missing = core.config.requiredPermissions.subtracting(core.grantedPermissions)
        if core.config.requiredPermissions.contains(.automation) { missing.insert(.automation) }
        missingPermissions = missing
    }

    private func handle(_ event: HostServer.Event) {
        switch event {
        case .pairingPending(let p): pending = p
        case .pairingAbandoned(let id): if pending?.deviceID == id { pending = nil }
        case .devicesChanged: devices = server?.core.registry.devices ?? []
        case .connectionsChanged: connectedIDs = server?.connectedDeviceIDs ?? []
        case .listening(let on):
            status = on ? "Listening" : (devices.isEmpty ? "No paired devices" : "Off")
        case .pairingClosed:
            // The 120 s window ended: hide the QR so an expired code is not shown.
            invite = nil
        case .permissionsChanged:
            updatePermissions()
        case .desktopChanged:
            // Sent on every app launch and quit: publish only a changed list (no redraw otherwise).
            let names = server?.displays.map { $0.isBuiltin ? "\($0.name) (builtin)" : $0.name } ?? []
            if names != displayNames { displayNames = names }
            // `display` matches part of a name, or `builtin` (config.md "Open app"); names past
            // the field's 64 bytes are cut on a character boundary.
            let choices = server?.displays.map { d in
                d.isBuiltin ? ("Mac Display", "builtin") : (d.name, Self.cut(d.name, bytes: 64))
            } ?? []
            if !choices.elementsEqual(displayChoices, by: ==) { displayChoices = choices }
        case .tokenReceiverChanged:
            tokenReceiverError = server?.tokenReceiverFailure
        case .claudePermissionsChanged:
            updateClaudeApprovals()
        case .weatherChanged:
            weatherError = server?.weatherFailure
        case .obsChanged:
            obsStatus = server?.obsStatus
        case .remoteAccessChanged:
            updateRemoteAccess()
            // The port check finishes after the QR is drawn: drop `a` if the port is taken.
            if invite != nil { inviteAddress = server?.vpnAddress }
        }
    }
}

/// The menu bar panel, in the macOS style (Apple HIG): the system menu material behind it,
/// grouped rows with a coloured symbol, a standard switch, and menu-like rows at the bottom.
/// Light and dark follow the system.
struct HostPanel: View {
    let controller: HostController
    @Environment(\.openWindow) private var openWindow
    @Environment(\.openSettings) private var openSettings

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            header
            warnings
            devicesSection
            Divider().padding(.horizontal, 4)
            footer
        }
        .padding(12)
        .frame(width: 340)
    }

    private var header: some View {
        HStack {
            Text("deckOS").font(.headline)
            Spacer()
            HStack(spacing: 6) {
                Circle()
                    .fill(controller.connectedIDs.isEmpty ? Color.secondary : Color.green)
                    .frame(width: 7, height: 7)
                    .accessibilityHidden(true)
                Text(statusText)
            }
            .font(.subheadline)
            .foregroundStyle(.secondary)
        }
        .padding(.horizontal, 4)
    }

    private var statusText: String {
        let n = controller.connectedIDs.count
        return n > 0 ? "\(n) device\(n == 1 ? "" : "s") connected" : controller.status
    }

    @ViewBuilder private var warnings: some View {
        if let error = controller.configError {
            PanelRow(symbol: "exclamationmark.triangle.fill", tint: .red,
                     title: "config.json Not Loaded", subtitle: error) {
                Button("Edit…") { controller.editConfig() }
            }
            .modifier(Grouped())
        }
        if let error = controller.layoutUpdateError {
            PanelRow(symbol: "exclamationmark.triangle.fill", tint: .orange, title: "New Page Layouts Not Saved",
                     subtitle: error)
                .modifier(Grouped())
        }
        if let error = controller.tokenReceiverError {
            PanelRow(symbol: "exclamationmark.triangle.fill", tint: .orange, title: error)
                .modifier(Grouped())
        }
        if controller.missingPermissions.contains(.accessibility) {
            PanelRow(symbol: "hand.raised.fill", tint: .orange, title: "Accessibility Permission Needed",
                     subtitle: "For shortcuts, media keys, screen lock and moving windows.") {
                Button("Allow…") { controller.requestAccessibility() }
            }
            .modifier(Grouped())
        }
        if controller.missingPermissions.contains(.automation) {
            PanelRow(symbol: "gearshape.2.fill", tint: .orange, title: "Automation Permission Needed",
                     subtitle: "Shut Down, Restart and Log Out ask for it on first use.") {
                Button("Open Settings…") { controller.openAutomationSettings() }
            }
            .modifier(Grouped())
        }
    }

    /// Paired devices and whether they are connected; removing and per-device switches are in
    /// Settings → Devices and Settings → Claude.
    private var devicesSection: some View {
        VStack(alignment: .leading, spacing: 6) {
            SectionTitle("Devices")
            VStack(spacing: 0) {
                if controller.devices.isEmpty {
                    PanelRow(symbol: "ipad.and.iphone", tint: .gray, title: "No paired devices")
                }
                ForEach(Array(controller.devices.enumerated()), id: \.element.deviceID) { i, device in
                    if i > 0 { Divider().padding(.leading, 36) }
                    let connected = controller.connectedIDs.contains(device.deviceID)
                    PanelRow(symbol: "ipad.and.iphone", tint: connected ? .blue : .gray,
                             title: device.label(among: controller.devices),
                             subtitle: connected ? "Connected" : device.lastSeenText)
                }
            }
            .modifier(Grouped())
        }
    }

    private var footer: some View {
        VStack(spacing: 0) {
            MenuRow(title: "Pair Device…") {
                controller.startPairing()
                openWindow(id: "pair")
                NSApp.activate(ignoringOtherApps: true)
            }
            MenuRow(title: "Edit Pages…") { showSettings(controller, tab: .pages, open: openSettings) }
            MenuRow(title: "Settings…", shortcut: "⌘,") { showSettings(controller, open: openSettings) }
                .keyboardShortcut(",")
            MenuRow(title: "Reload", shortcut: "⌘R") { controller.reloadConfig() }
                .keyboardShortcut("r")
            MenuRow(title: "Quit deckOS", shortcut: "⌘Q") { NSApplication.shared.terminate(nil) }
                .keyboardShortcut("q")
        }
    }
}

/// A row like the ones in Control Center and System Settings: a white symbol in a coloured
/// circle, a title and an optional secondary line, and an optional control on the right.
private struct PanelRow<Accessory: View>: View {
    let symbol: String
    let tint: Color
    let title: String
    var subtitle: String?
    @ViewBuilder var accessory: Accessory

    init(symbol: String, tint: Color, title: String, subtitle: String? = nil,
         @ViewBuilder accessory: () -> Accessory) {
        self.symbol = symbol
        self.tint = tint
        self.title = title
        self.subtitle = subtitle
        self.accessory = accessory()
    }

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: symbol)
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(.white)
                .frame(width: 26, height: 26)
                .background(Circle().fill(tint))
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 1) {
                Text(title)
                    .fixedSize(horizontal: false, vertical: true)
                if let subtitle {
                    Text(subtitle)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            Spacer(minLength: 4)
            accessory.controlSize(.small)
        }
        .padding(.vertical, 6)
    }
}

extension PanelRow where Accessory == EmptyView {
    init(symbol: String, tint: Color, title: String, subtitle: String? = nil) {
        self.init(symbol: symbol, tint: tint, title: title, subtitle: subtitle) { EmptyView() }
    }
}

/// A rounded group of rows on a light system fill.
private struct Grouped: ViewModifier {
    func body(content: Content) -> some View {
        content
            .padding(.horizontal, 8)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(.quinary))
    }
}

private struct SectionTitle: View {
    let text: String
    init(_ text: String) { self.text = text }

    var body: some View {
        Text(text)
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(.secondary)
            .padding(.horizontal, 4)
            .accessibilityAddTraits(.isHeader)
    }
}

/// A row that looks like a menu item: highlighted in the accent colour under the pointer,
/// with its keyboard shortcut on the right.
private struct MenuRow: View {
    let title: String
    var shortcut: String?
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            HStack {
                Text(title)
                Spacer()
                if let shortcut {
                    Text(shortcut).foregroundStyle(hovering ? Color.white.opacity(0.8) : Color.secondary)
                }
            }
            .foregroundStyle(hovering ? Color.white : Color.primary)
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .background(RoundedRectangle(cornerRadius: 5, style: .continuous)
                .fill(hovering ? Color.accentColor : Color.clear))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
    }
}

struct PairingView: View {
    let controller: HostController
    /// The drawn QR and the text it holds; kept only while this view is open.
    @State private var qr: (text: String, image: NSImage?)?

    var body: some View {
        VStack(spacing: 16) {
            if let p = controller.pending {
                Text("Add “\(p.deviceName)”?").font(.title2)
                Text("The code on the iPad must match this one:")
                Text("\(String(p.sas.prefix(3))) \(String(p.sas.suffix(3)))")
                    .font(.system(size: 40, weight: .semibold, design: .monospaced))
                    .speechSpellsOutCharacters()
                HStack {
                    Button("Deny") { controller.answer(accept: false) }
                    Button("Add") { controller.answer(accept: true) }.keyboardShortcut(.defaultAction)
                }
            } else if let invite = controller.invite {
                Text("Scan this code with deckOS on the iPad").font(.title2)
                let uri = invite.uri(address: controller.inviteAddress)
                Group {
                    if let image = qr?.text == uri ? qr?.image : qrImage(uri) {
                        Image(nsImage: image).interpolation(.none).resizable().frame(width: 260, height: 260)
                            .accessibilityLabel("Pairing QR Code")
                    }
                }
                .task(id: uri) { qr = (uri, qrImage(uri)) }
                Text("The code is valid for 2 minutes and works once.").foregroundStyle(.secondary)
                Button("Cancel") { controller.stopPairing() }
            } else if let name = controller.pairedName {
                Text("“\(name)” is paired.").font(.title2)
            } else {
                Text("Pairing is off.")
                Button("New Code") { controller.startPairing() }
            }
        }
        .padding(24)
        .frame(minWidth: 340, maxWidth: .infinity, maxHeight: .infinity)
        .onDisappear { if controller.pending == nil { controller.stopPairing() } }
    }

    /// The QR holds the one-use secret; it is only drawn on screen (security.md 4.2 step 2).
    private func qrImage(_ text: String) -> NSImage? {
        let filter = CIFilter.qrCodeGenerator()
        filter.message = Data(text.utf8)
        filter.correctionLevel = "M"
        guard let output = filter.outputImage else { return nil }
        let scaled = output.transformed(by: CGAffineTransform(scaleX: 8, y: 8))
        let rep = NSCIImageRep(ciImage: scaled)
        let image = NSImage(size: rep.size)
        image.addRepresentation(rep)
        return image
    }
}

/// A short text field that saves on Return or when it loses focus.
struct CityField: View {
    let city: String
    let onCommit: (String) -> Void
    @State private var text = ""
    @FocusState private var focused: Bool

    var body: some View {
        TextField("City", text: $text)
            .textFieldStyle(.roundedBorder)
            .controlSize(.small)
            .frame(width: 120)
            .focused($focused)
            .onAppear { text = city }
            .onChange(of: city) { _, new in if !focused { text = new } }
            .onSubmit { commit() }
            .onChange(of: focused) { _, now in if !now { commit() } }
    }

    /// Saves, and shows the city as it is kept (an empty field shows the default again).
    private func commit() {
        onCommit(text)
        text = OpenMeteo.city(text)
    }
}
