import AppKit
import CoreImage.CIFilterBuiltins
import DeckCore
import SwiftUI

/// Mac host: menu bar item, pairing window, device list and the automatic page rules window.
/// The rest of the configuration is `config.json` (docs/config.md), edited by hand and reloaded
/// from the menu.
/// Started by `DeckHostMain` (ClaudeChannelHelper.swift) unless DeckHost runs as a channel helper.
struct DeckHostApp: App {
    @StateObject private var controller = HostController()

    var body: some Scene {
        MenuBarExtra {
            HostPanel(controller: controller)
        } label: {
            // Filled while an iPad is connected; a warning sign when something needs the user.
            Image(systemName: controller.needsAttention ? "exclamationmark.triangle"
                  : (controller.connectedIDs.isEmpty ? "square.grid.3x3" : "square.grid.3x3.fill"))
                .accessibilityLabel("deckOS")
        }
        .menuBarExtraStyle(.window)
        Window("Pair Device", id: "pair") {
            PairingView(controller: controller)
        }
        .windowResizability(.contentSize)
        Window("Automatic Pages", id: "autoPages") {
            AutoPagesView(controller: controller)
        }
        .windowResizability(.contentSize)
    }
}

final class HostController: ObservableObject {
    @Published var status = "Starting…"
    @Published var devices: [PairedDevice] = []
    @Published var invite: PairingInvite?
    /// The VPN address put in the QR (`a`, protocol.md 10), if VPN access is on.
    @Published var inviteAddress: String?
    /// "Allow access over VPN" (security.md 9) and what the menu says about it.
    @Published var allowVPN = false
    @Published var vpnAddress: String?
    @Published var fixedPortUnavailable = false
    @Published var pending: PendingPairing?
    @Published var pairedName: String?
    /// Why `config.json` was not loaded, for the menu.
    @Published var configError: String?
    /// Permissions the configured actions need and the host does not have (security.md 10).
    @Published var missingPermissions: Set<HostPermission> = []
    /// Connected display names, for `app.open` `display` (config.md).
    @Published var displayNames: [String] = []
    /// Result of "Install Claude Code bridge" (security.md 5.2), shown in the menu.
    @Published var claudeBridgeNote: String?
    /// Whether Claude Code has the deckOS settings and scripts (SetupAssistant.swift); nil until checked.
    @Published var claudeSetUp: Bool?
    /// The push row's note (security.md 5.11).
    @Published var pushNote: String?
    /// Why the Claude Code token receiver is not running (security.md 5.3).
    @Published var tokenReceiverError: String?
    /// Weather tile city (`settings.weatherCity`) and why it has no data (security.md 5.7).
    @Published var weatherCity = OpenMeteo.defaultCity
    @Published var weatherError: String?
    /// OBS connection for the panel; nil while no key uses OBS (security.md 5.12).
    @Published var obsStatus: String?
    /// Paired devices with a live, authenticated connection.
    @Published var connectedIDs: Set<String> = []
    /// "Send Claude Code permission prompts to the iPad" (`settings.claudeApprovals`,
    /// security.md 5.5) and why the hook's socket is not open, if it is not.
    @Published var claudeApprovals = false
    @Published var claudePermissionError: String?
    /// "Allow replies to Claude" (`settings.claudeReplies`, security.md 5.16), its socket error
    /// and how many sessions were started with the channel.
    @Published var claudeReplies = false
    @Published var claudeChannelError: String?
    @Published var claudeChannelCount = 0
    @Published var claudeChannelNote: String?
    /// Automatic page rules and the idle return as the running config has them (config.md
    /// "Automatic Pages"), the pages they may show, and why the last edit was refused.
    @Published var autoPageRules: [AutoPageRule] = []
    @Published var autoPageTargets: [PageConfig] = []
    @Published var idleHomeMinutes = AutoPages.defaultIdleHomeMinutes
    @Published var autoPageError: String?
    /// "Open at login" (LoginItem.swift) and why the last change failed.
    @Published var loginItem = LoginItem.State.off
    @Published var loginItemError: String?
    /// In-app updates (AppUpdater.swift, security.md 14.2).
    let updater = AppUpdater()
    @Published var canCheckForUpdates = false

    /// A missing permission or a config error: the menu bar icon shows a warning.
    var needsAttention: Bool { configError != nil || missingPermissions.contains(.accessibility) }

    private var server: HostServer?

    init() {
        let hostID = HostStore.hostID()
        do {
            let identity = try HostIdentity.loadOrCreate(hostID: hostID)
            let (config, configError) = HostStore.loadConfig()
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
        server?.replaceConfig(config)
        updatePermissions()
        updateRemoteAccess()
        updateClaudeApprovals()
        updateWeather()
        updateAutoPages()
    }

    // MARK: Remote access (security.md 9)

    /// The menu switch. Saved in `config.json` (`settings.allowVPN`, docs/config.md): the file
    /// is read again and only this setting changes, so a file that does not load is never
    /// overwritten. Edits saved but not yet reloaded are loaded with it.
    func setAllowVPN(_ on: Bool) {
        guard let server else { return }
        let loaded: HostConfig
        do {
            loaded = try HostStore.readConfigFile()
        } catch {
            configError = HostStore.describe(error)
            return updateRemoteAccess()
        }
        configError = nil
        var config = loaded
        config.settings.allowVPN = on
        do {
            try HostStore.saveConfig(config)
        } catch {
            configError = "Could not save the setting: \(error.localizedDescription)"
            return updateRemoteAccess()
        }
        server.replaceConfig(config)
        updatePermissions()
        updateRemoteAccess()
    }

    // MARK: Weather (security.md 5.7)

    /// The panel's city field. Saved in `config.json` (`settings.weatherCity`) the same way as
    /// the VPN switch: the file is read again and only this setting changes.
    func setWeatherCity(_ text: String) {
        guard let server else { return }
        let city = OpenMeteo.city(text)
        guard city != OpenMeteo.city(server.core.config.settings.weatherCity) else { return updateWeather() }
        let loaded: HostConfig
        do {
            loaded = try HostStore.readConfigFile()
        } catch {
            configError = HostStore.describe(error)
            return updateWeather()
        }
        configError = nil
        var config = loaded
        config.settings.weatherCity = city
        do {
            try HostStore.saveConfig(config)
        } catch {
            configError = "Could not save the setting: \(error.localizedDescription)"
            return updateWeather()
        }
        server.replaceConfig(config)
        updatePermissions()
        updateRemoteAccess()
        updateWeather()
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
        updatePermissions()
        updateRemoteAccess()
        updateAutoPages()
    }

    func updateAutoPages() {
        let config = server?.core.config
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
        setClaudeSetting { $0.settings.claudeApprovals = on }
    }

    /// The "Allow replies to Claude" switch (`settings.claudeReplies`, security.md 5.16), saved
    /// like the approvals switch. Off: every reply and target key is disabled at once.
    func setClaudeReplies(_ on: Bool) {
        setClaudeSetting { $0.settings.claudeReplies = on }
    }

    private func setClaudeSetting(_ change: (inout HostConfig) -> Void) {
        guard let server else { return }
        let loaded: HostConfig
        do {
            loaded = try HostStore.readConfigFile()
        } catch {
            configError = HostStore.describe(error)
            return updateClaudeApprovals()
        }
        configError = nil
        var config = loaded
        change(&config)
        do {
            try HostStore.saveConfig(config)
        } catch {
            configError = "Could not save the setting: \(error.localizedDescription)"
            return updateClaudeApprovals()
        }
        server.replaceConfig(config)
        updatePermissions()
        updateRemoteAccess()
        updateClaudeApprovals()
    }

    /// "May answer Claude permission prompts" for one device (devices.json, security.md 5.5).
    func setClaudeApprovals(_ device: PairedDevice, _ on: Bool) {
        server?.setClaudeApprovals(deviceID: device.deviceID, on)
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
            displayNames = server?.displays.map { $0.isBuiltin ? "\($0.name) (builtin)" : $0.name } ?? []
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
    @ObservedObject var controller: HostController
    @Environment(\.openWindow) private var openWindow
    /// The device whose remove button was pressed: its row asks before removing (security.md 4.4).
    @State private var confirmRemove: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            header
            warnings
            devicesSection
            remoteAccessSection
            displaysSection
            autoPagesSection
            weatherSection
            if controller.obsStatus != nil { obsSection }
            claudeSection
            generalSection
            Divider().padding(.horizontal, 4)
            footer
        }
        .padding(12)
        .frame(width: 340)
        .onAppear {
            controller.loginItemError = nil
            controller.updateLoginItem()
            controller.updateClaudeSetUp()
        }
        // A half-finished "remove?" does not wait for the next time the panel opens.
        .onDisappear { confirmRemove = nil }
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
        return n > 0 ? "\(n) iPad\(n == 1 ? "" : "s") connected" : controller.status
    }

    @ViewBuilder private var warnings: some View {
        if let error = controller.configError {
            PanelRow(symbol: "exclamationmark.triangle.fill", tint: .red,
                     title: "config.json Not Loaded", subtitle: error) {
                Button("Edit…") { controller.editConfig() }
            }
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
            PanelRow(symbol: "gearshape.2.fill", tint: .orange, title: "Automation Permission",
                     subtitle: "Shut Down, Restart and Log Out ask for it on first use.") {
                Button("Open Settings…") { controller.openAutomationSettings() }
            }
            .modifier(Grouped())
        }
    }

    private var devicesSection: some View {
        VStack(alignment: .leading, spacing: 6) {
            SectionTitle("Devices")
            VStack(spacing: 0) {
                if controller.devices.isEmpty {
                    PanelRow(symbol: "ipad", tint: .gray, title: "No paired devices")
                }
                ForEach(Array(controller.devices.enumerated()), id: \.element.deviceID) { i, device in
                    if i > 0 { Divider().padding(.leading, 36) }
                    deviceRow(device)
                }
            }
            .modifier(Grouped())
            HStack {
                Spacer()
                Button("Pair Device…") {
                    controller.startPairing()
                    openWindow(id: "pair")
                    NSApp.activate(ignoringOtherApps: true)
                }
            }
        }
    }

    @ViewBuilder private func deviceRow(_ device: PairedDevice) -> some View {
        let connected = controller.connectedIDs.contains(device.deviceID)
        if confirmRemove == device.deviceID {
            HStack(spacing: 8) {
                Text("Remove “\(device.name)”?").lineLimit(1)
                Spacer()
                Button("Cancel") { confirmRemove = nil }
                Button("Remove", role: .destructive) {
                    confirmRemove = nil
                    controller.remove(device)
                }
            }
            .padding(.vertical, 6)
        } else {
            VStack(alignment: .leading, spacing: 2) {
                PanelRow(symbol: "ipad", tint: connected ? .blue : .gray, title: device.name,
                         subtitle: connected ? "Connected" : lastSeen(device)) {
                    Button {
                        confirmRemove = device.deviceID
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                    }
                    .buttonStyle(.borderless)
                    .foregroundStyle(.secondary)
                    .help("Remove this device")
                    .accessibilityLabel("Remove \(device.name)")
                }
                // Per device, off for a new device (security.md 5.5, 5.16): a second paired iPad
                // (e.g. a family member's) cannot approve commands or send replies unless marked.
                Toggle("Can Reply to Claude", isOn: Binding(
                    get: { device.claudeApprovals }, set: { controller.setClaudeApprovals(device, $0) }))
                    .toggleStyle(.checkbox)
                    .controlSize(.small)
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
                    .padding(.leading, 36)
            }
        }
    }

    private func lastSeen(_ device: PairedDevice) -> String {
        guard let date = device.lastSeen else { return "Never connected" }
        let f = RelativeDateTimeFormatter()
        f.locale = Locale(identifier: "en_US")
        f.unitsStyle = .short
        return f.localizedString(for: date, relativeTo: Date())
    }

    private var remoteAccessSection: some View {
        VStack(alignment: .leading, spacing: 6) {
            SectionTitle("Remote Access")
            PanelRow(symbol: "network", tint: .blue, title: "Allow Access over VPN",
                     subtitle: vpnNote) {
                Toggle("Allow Access over VPN", isOn: Binding(
                    get: { controller.allowVPN }, set: { controller.setAllowVPN($0) }))
                    .toggleStyle(.switch)
                    .controlSize(.mini)
                    .labelsHidden()
            }
            .modifier(Grouped())
        }
    }

    /// What the VPN row says under its title (security.md 9).
    private var vpnNote: String {
        guard controller.allowVPN else { return "Off" }
        let scripts = "Scripts are off on remote connections."
        if controller.fixedPortUnavailable {
            return "Port \(String(DeckProtocol.port)) is in use; remote access does not work. \(scripts)"
        }
        if let address = controller.vpnAddress { return "Remote address: \(address). \(scripts)" }
        return "No Tailscale address found. Is Tailscale on? \(scripts)"
    }

    private var displaysSection: some View {
        VStack(alignment: .leading, spacing: 6) {
            SectionTitle("Displays")
            // Names to use in `app.open` `display` (config.md).
            PanelRow(symbol: "display", tint: .gray,
                     title: controller.displayNames.isEmpty ? "No displays"
                         : controller.displayNames.joined(separator: ", "))
                .textSelection(.enabled)
                .modifier(Grouped())
        }
    }

    /// OBS WebSocket password (security.md 5.12): typed here, kept in the Keychain only.
    private var obsSection: some View {
        VStack(alignment: .leading, spacing: 6) {
            SectionTitle("OBS")
            PanelRow(symbol: "video.fill", tint: .purple, title: "OBS WebSocket",
                     subtitle: controller.obsStatus) {
                Button("Enter OBS Password…") { controller.askOBSPassword() }
            }
            .modifier(Grouped())
        }
    }

    /// Automatic page rules (config.md "Automatic Pages"): edited in their own window.
    private var autoPagesSection: some View {
        VStack(alignment: .leading, spacing: 6) {
            SectionTitle("Automatic Pages")
            PanelRow(symbol: "rectangle.stack.fill", tint: .blue,
                     title: controller.autoPageRules.isEmpty ? "No rules"
                         : "\(controller.autoPageRules.count) rule\(controller.autoPageRules.count == 1 ? "" : "s")",
                     subtitle: controller.idleHomeMinutes == 0 ? "Return to first page is off"
                         : "First page after \(controller.idleHomeMinutes) min untouched") {
                Button("Edit…") {
                    controller.updateAutoPages()
                    openWindow(id: "autoPages")
                    NSApp.activate(ignoringOtherApps: true)
                }
            }
            .modifier(Grouped())
        }
    }

    /// The weather tile's city (security.md 5.7): typed here, sent only to Open-Meteo.
    private var weatherSection: some View {
        VStack(alignment: .leading, spacing: 6) {
            SectionTitle("Weather")
            PanelRow(symbol: "cloud.sun.fill", tint: .blue, title: "City",
                     subtitle: controller.weatherError ?? "From Open-Meteo, every 30 minutes") {
                CityField(city: controller.weatherCity) { controller.setWeatherCity($0) }
            }
            .modifier(Grouped())
        }
    }

    /// Dashboard tiles read Claude Code's status line through this bridge (protocol.md 7.6).
    private var claudeSection: some View {
        VStack(alignment: .leading, spacing: 6) {
            // The setup assistant's Claude Code step: diff, then write on request (security.md 5.2).
            PanelRow(symbol: "terminal.fill", tint: .gray, title: "Claude Code Bridge",
                     subtitle: claudeSetUpNote) {
                Button("Set Up…") { controller.openSetupAssistant(step: .claude) }
            }
            // Push tiles (security.md 5.11): local scripts only, token in push-auth.
            PanelRow(symbol: "arrow.down.to.line", tint: .purple, title: "Pushed Values",
                     subtitle: controller.pushNote ?? "Scripts push values to 127.0.0.1:4318") {
                Menu("Example") {
                    Button("Copy Push Example") { controller.copyPushExample() }
                    Button("Renew Token") { controller.copyPushExample(renew: true) }
                }
                .fixedSize()
            }
            // security.md 5.5: off by default; only devices marked in the list above get prompts,
            // never over VPN. Any error leaves the question in the terminal.
            PanelRow(symbol: "checkmark.shield.fill", tint: .orange,
                     title: "Send Claude Permission Prompts to iPad", subtitle: claudeApprovalsNote) {
                Toggle("Send Claude Permission Prompts to iPad", isOn: Binding(
                    get: { controller.claudeApprovals }, set: { controller.setClaudeApprovals($0) }))
                    .toggleStyle(.switch)
                    .controlSize(.mini)
                    .labelsHidden()
            }
            // security.md 5.16: off by default; fixed texts from config.json, marked devices only,
            // never over VPN; sessions must start with `claude-deck`.
            PanelRow(symbol: "text.bubble.fill", tint: .orange,
                     title: "Allow Replies to Claude", subtitle: claudeRepliesNote) {
                Button("Set Up…") { controller.copyClaudeChannelSetup() }
                Toggle("Allow Replies to Claude", isOn: Binding(
                    get: { controller.claudeReplies }, set: { controller.setClaudeReplies($0) }))
                    .toggleStyle(.switch)
                    .controlSize(.mini)
                    .labelsHidden()
            }
        }
        .modifier(Grouped())
    }

    /// Live state first; the last "Copy Settings Instead" note while not connected.
    private var claudeSetUpNote: String? {
        if controller.claudeSetUp == true { return "Connected" }
        return controller.claudeBridgeNote ?? (controller.claudeSetUp == false ? "Not connected" : nil)
    }

    /// What the replies row says under its title (security.md 5.16).
    private var claudeRepliesNote: String {
        if let note = controller.claudeChannelNote { return note }
        guard controller.claudeReplies else { return "Off" }
        if let error = controller.claudeChannelError { return error }
        if !controller.devices.contains(where: \.claudeApprovals) {
            return "No device is marked; mark one in the Devices list."
        }
        switch controller.claudeChannelCount {
        case 0: return "No open session: start Claude Code with claude-deck. Off over VPN."
        default:
            let n = controller.claudeChannelCount
            return "\(n) session\(n == 1 ? "" : "s") connected. Off over VPN."
        }
    }

    /// What the approvals row says under its title (security.md 5.5).
    private var claudeApprovalsNote: String {
        guard controller.claudeApprovals else { return "Off" }
        if let error = controller.claudePermissionError { return error }
        let rule = "Bash and WebFetch can be approved; file tools can only be denied. Off over VPN."
        if !controller.devices.contains(where: \.claudeApprovals) {
            return "No device is marked; mark one in the Devices list. " + rule
        }
        return rule
    }

    /// "Open at login" (LoginItem.swift). Disabled for a copy outside an Applications folder.
    private var generalSection: some View {
        PanelRow(symbol: "power", tint: .green, title: "Open at Login", subtitle: loginItemNote) {
            if controller.loginItem == .needsApproval {
                Button("Settings…") { controller.openLoginItemSettings() }
            } else {
                Toggle("Open at Login", isOn: Binding(
                    get: { controller.loginItem == .on }, set: { controller.setLoginItem($0) }))
                    .toggleStyle(.switch)
                    .controlSize(.mini)
                    .labelsHidden()
                    .disabled(controller.loginItem == .notInstalled)
            }
        }
        .modifier(Grouped())
    }

    private var loginItemNote: String? {
        if let error = controller.loginItemError { return error }
        switch controller.loginItem {
        case .on: return "deckOS opens by itself at login and after a crash."
        case .off: return nil
        case .needsApproval: return "Turn on DeckHost in System Settings → General → Login Items."
        case .notInstalled: return "Installed copy only: install with scripts/install-host.sh."
        }
    }

    private var footer: some View {
        VStack(spacing: 0) {
            MenuRow(title: "Setup Assistant…") { controller.openSetupAssistant() }
            MenuRow(title: "Open Configuration…") { controller.editConfig() }
            MenuRow(title: "Reload", shortcut: "⌘R") { controller.reloadConfig() }
                .keyboardShortcut("r")
            if controller.updater.isAvailable {
                MenuRow(title: "Check for Updates…") { controller.updater.checkForUpdates() }
                    .disabled(!controller.canCheckForUpdates)
            }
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
    @ObservedObject var controller: HostController

    var body: some View {
        VStack(spacing: 16) {
            if let p = controller.pending {
                Text("Add “\(p.deviceName)”?").font(.title2)
                Text("The code on the iPad must match this one:")
                Text("\(String(p.sas.prefix(3))) \(String(p.sas.suffix(3)))")
                    .font(.system(size: 40, weight: .semibold, design: .monospaced))
                HStack {
                    Button("Deny") { controller.answer(accept: false) }
                    Button("Add") { controller.answer(accept: true) }.keyboardShortcut(.defaultAction)
                }
            } else if let invite = controller.invite {
                Text("Scan this code with deckOS on the iPad").font(.title2)
                if let image = qrImage(invite.uri(address: controller.inviteAddress)) {
                    Image(nsImage: image).interpolation(.none).resizable().frame(width: 260, height: 260)
                }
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
        .frame(minWidth: 340)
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
private struct CityField: View {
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
