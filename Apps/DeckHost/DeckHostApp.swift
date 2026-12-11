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
        Window("Cihaz eşleştir", id: "pair") {
            PairingView(controller: controller)
        }
        .windowResizability(.contentSize)
        Window("Otomatik sayfalar", id: "autoPages") {
            AutoPagesView(controller: controller)
        }
        .windowResizability(.contentSize)
    }
}

final class HostController: ObservableObject {
    @Published var status = "Başlatılıyor…"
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
    /// "Otomatik sayfa"), the pages they may show, and why the last edit was refused.
    @Published var autoPageRules: [AutoPageRule] = []
    @Published var autoPageTargets: [PageConfig] = []
    @Published var idleHomeMinutes = AutoPages.defaultIdleHomeMinutes
    @Published var autoPageError: String?
    /// "Open at login" (LoginItem.swift) and why the last change failed.
    @Published var loginItem = LoginItem.State.off
    @Published var loginItemError: String?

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
            status = devices.isEmpty ? "Eşleşmiş cihaz yok" : "Kapalı"
            server.start()
            updatePermissions()
            updateRemoteAccess()
            updateClaudeApprovals()
            updateWeather()
            updateAutoPages()
            updateLoginItem()
            // Opened outside launchd while "Girişte aç" is on: let launchd's copy take over
            // once this one has launched (security.md 14.1).
            DispatchQueue.main.async { HostLaunch.handOverToAgentIfNeeded() }
            // Ask once at launch if a configured key needs it; the menu explains it later.
            if missingPermissions.contains(.accessibility) { Permissions.requestAccessibility() }
        } catch {
            status = "Host anahtarı hazırlanamadı: \(error)"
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
            configError = "Ayar kaydedilemedi: \(error.localizedDescription)"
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
            configError = "Ayar kaydedilemedi: \(error.localizedDescription)"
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

    // MARK: Automatic pages (config.md "Otomatik sayfa", protocol.md 7.3)

    /// A change from the "Otomatik sayfalar" window. Saved in `config.json` the same way as the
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
            autoPageError = "config.json okunamadı: \(HostStore.describe(error))"
            return updateAutoPages()
        }
        configError = nil
        guard loaded.autoPages == autoPageRules else {
            autoPageError = "config.json elle değişmiş; önce Yeniden yükle."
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
            autoPageError = "Kaydedilemedi: \(error.localizedDescription)"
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
        case .tooManyRules?: return "En fazla \(AutoPages.maxRules) kural olabilir."
        case .unknownPage(let page)?: return "Sayfa bulunamadı: \(page)"
        case .badApp?: return "Uygulama seç ya da paket kimliği yaz (ör. us.zoom.xos)."
        case .duplicate?: return "Bu koşul için zaten bir kural var."
        case .badIndex?, .badMinutes?, nil: return "Değişiklik yapılamadı."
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
            configError = "Ayar kaydedilemedi: \(error.localizedDescription)"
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
            pushNote = "Token dosyası yazılamadı."
            return
        }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(example, forType: .string)
        pushNote = renew ? "Yeni token yazıldı, örnek panoda. Eski token artık çalışmaz."
            : "curl örneği panoda. Token: ~/Library/Application Support/deckOS/push-auth"
    }

    /// Asks for the OBS WebSocket password in a secure field and stores it in the Keychain
    /// (security.md 5.12). An empty answer deletes it.
    func askOBSPassword() {
        let alert = NSAlert()
        alert.messageText = "OBS WebSocket parolası"
        alert.informativeText = "OBS → Araçlar → WebSocket Sunucu Ayarları'ndaki parola. Keychain'de saklanır; "
            + "güçlü bir parola kullan."
        let field = NSSecureTextField(frame: NSRect(x: 0, y: 0, width: 240, height: 24))
        alert.accessoryView = field
        alert.addButton(withTitle: "Kaydet")
        alert.addButton(withTitle: "Vazgeç")
        NSApp.activate(ignoringOtherApps: true)
        alert.window.initialFirstResponder = field
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        guard OBSPassword.save(field.stringValue) else {
            obsStatus = "Parola Keychain'e yazılamadı"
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
    /// `hooks` settings for `~/.claude/settings.json` (protocol.md 7.6, security.md 5.2-5.4). DeckHost never edits that file itself.
    func installClaudeBridge() {
        do {
            let setting = try ClaudeBridge.install()
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(setting, forType: .string)
            claudeBridgeNote = "Ayar panoya kopyalandı: ~/.claude/settings.json içine ekle."
        } catch {
            claudeBridgeNote = "Köprü yazılamadı: \(error.localizedDescription)"
        }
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
        let note = "Komutlar panoya kopyalandı: Terminal'de çalıştır, alias'ı ~/.zshrc'ye ekle."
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
            status = on ? "Dinleniyor" : (devices.isEmpty ? "Eşleşmiş cihaz yok" : "Kapalı")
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
        return n > 0 ? "\(n) iPad bağlı" : controller.status
    }

    @ViewBuilder private var warnings: some View {
        if let error = controller.configError {
            PanelRow(symbol: "exclamationmark.triangle.fill", tint: .red,
                     title: "config.json yüklenmedi", subtitle: error) {
                Button("Düzenle…") { controller.editConfig() }
            }
            .modifier(Grouped())
        }
        if let error = controller.tokenReceiverError {
            PanelRow(symbol: "exclamationmark.triangle.fill", tint: .orange, title: error)
                .modifier(Grouped())
        }
        if controller.missingPermissions.contains(.accessibility) {
            PanelRow(symbol: "hand.raised.fill", tint: .orange, title: "Erişilebilirlik izni gerekli",
                     subtitle: "Kısayol, medya tuşları, ekran kilidi ve pencere taşıma için.") {
                Button("İzin ver…") { controller.requestAccessibility() }
            }
            .modifier(Grouped())
        }
        if controller.missingPermissions.contains(.automation) {
            PanelRow(symbol: "gearshape.2.fill", tint: .orange, title: "Otomasyon izni",
                     subtitle: "Kapat, yeniden başlat ve oturumu kapat ilk kullanımda ister.") {
                Button("Ayarları aç…") { controller.openAutomationSettings() }
            }
            .modifier(Grouped())
        }
    }

    private var devicesSection: some View {
        VStack(alignment: .leading, spacing: 6) {
            SectionTitle("Cihazlar")
            VStack(spacing: 0) {
                if controller.devices.isEmpty {
                    PanelRow(symbol: "ipad", tint: .gray, title: "Eşleşmiş cihaz yok")
                }
                ForEach(Array(controller.devices.enumerated()), id: \.element.deviceID) { i, device in
                    if i > 0 { Divider().padding(.leading, 36) }
                    deviceRow(device)
                }
            }
            .modifier(Grouped())
            HStack {
                Spacer()
                Button("Cihaz eşleştir…") {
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
                Text("“\(device.name)” kaldırılsın mı?").lineLimit(1)
                Spacer()
                Button("Vazgeç") { confirmRemove = nil }
                Button("Kaldır", role: .destructive) {
                    confirmRemove = nil
                    controller.remove(device)
                }
            }
            .padding(.vertical, 6)
        } else {
            VStack(alignment: .leading, spacing: 2) {
                PanelRow(symbol: "ipad", tint: connected ? .blue : .gray, title: device.name,
                         subtitle: connected ? "Bağlı" : lastSeen(device)) {
                    Button {
                        confirmRemove = device.deviceID
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                    }
                    .buttonStyle(.borderless)
                    .foregroundStyle(.secondary)
                    .help("Bu cihazı kaldır")
                    .accessibilityLabel("\(device.name) kaldır")
                }
                // Per device, off for a new device (security.md 5.5, 5.16): a second paired iPad
                // (e.g. a family member's) cannot approve commands or send replies unless marked.
                Toggle("Claude'a cevap verebilir", isOn: Binding(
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
        guard let date = device.lastSeen else { return "Hiç bağlanmadı" }
        let f = RelativeDateTimeFormatter()
        f.locale = Locale(identifier: "tr_TR")
        f.unitsStyle = .short
        return f.localizedString(for: date, relativeTo: Date())
    }

    private var remoteAccessSection: some View {
        VStack(alignment: .leading, spacing: 6) {
            SectionTitle("Uzaktan erişim")
            PanelRow(symbol: "network", tint: .blue, title: "VPN üzerinden erişime izin ver",
                     subtitle: vpnNote) {
                Toggle("VPN üzerinden erişime izin ver", isOn: Binding(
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
        guard controller.allowVPN else { return "Kapalı" }
        let scripts = "Uzaktan bağlantılarda betikler kapalı."
        if controller.fixedPortUnavailable {
            return "Port \(String(DeckProtocol.port)) kullanımda; uzaktan erişim çalışmaz. \(scripts)"
        }
        if let address = controller.vpnAddress { return "Uzak adres: \(address). \(scripts)" }
        return "Tailscale adresi bulunamadı. Tailscale açık mı? \(scripts)"
    }

    private var displaysSection: some View {
        VStack(alignment: .leading, spacing: 6) {
            SectionTitle("Ekranlar")
            // Names to use in `app.open` `display` (config.md).
            PanelRow(symbol: "display", tint: .gray,
                     title: controller.displayNames.isEmpty ? "Ekran yok"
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
                Button("OBS parolasını gir…") { controller.askOBSPassword() }
            }
            .modifier(Grouped())
        }
    }

    /// Automatic page rules (config.md "Otomatik sayfa"): edited in their own window.
    private var autoPagesSection: some View {
        VStack(alignment: .leading, spacing: 6) {
            SectionTitle("Otomatik sayfalar")
            PanelRow(symbol: "rectangle.stack.fill", tint: .blue,
                     title: controller.autoPageRules.isEmpty ? "Kural yok"
                         : "\(controller.autoPageRules.count) kural",
                     subtitle: controller.idleHomeMinutes == 0 ? "İlk sayfaya dönüş kapalı"
                         : "\(controller.idleHomeMinutes) dk dokunulmazsa ilk sayfa") {
                Button("Düzenle…") {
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
            SectionTitle("Hava durumu")
            PanelRow(symbol: "cloud.sun.fill", tint: .blue, title: "Şehir",
                     subtitle: controller.weatherError ?? "Open-Meteo'dan, 30 dakikada bir") {
                CityField(city: controller.weatherCity) { controller.setWeatherCity($0) }
            }
            .modifier(Grouped())
        }
    }

    /// Pano tiles read Claude Code's status line through this bridge (protocol.md 7.6).
    private var claudeSection: some View {
        VStack(alignment: .leading, spacing: 6) {
            PanelRow(symbol: "terminal.fill", tint: .gray, title: "Claude Code köprüsü",
                     subtitle: controller.claudeBridgeNote) {
                Button("Kur…") { controller.installClaudeBridge() }
            }
            // Push tiles (security.md 5.11): local scripts only, token in push-auth.
            PanelRow(symbol: "arrow.down.to.line", tint: .purple, title: "İtilen değerler",
                     subtitle: controller.pushNote ?? "Betikler 127.0.0.1:4318'e değer iter") {
                Menu("Örnek") {
                    Button("İtme örneğini kopyala") { controller.copyPushExample() }
                    Button("Token'ı yenile") { controller.copyPushExample(renew: true) }
                }
                .fixedSize()
            }
            // security.md 5.5: off by default; only devices marked in the list above get prompts,
            // never over VPN. Any error leaves the question in the terminal.
            PanelRow(symbol: "checkmark.shield.fill", tint: .orange,
                     title: "Claude izin sorularını iPad'e gönder", subtitle: claudeApprovalsNote) {
                Toggle("Claude izin sorularını iPad'e gönder", isOn: Binding(
                    get: { controller.claudeApprovals }, set: { controller.setClaudeApprovals($0) }))
                    .toggleStyle(.switch)
                    .controlSize(.mini)
                    .labelsHidden()
            }
            // security.md 5.16: off by default; fixed texts from config.json, marked devices only,
            // never over VPN; sessions must start with `claude-deck`.
            PanelRow(symbol: "text.bubble.fill", tint: .orange,
                     title: "Claude'a cevaplara izin ver", subtitle: claudeRepliesNote) {
                Button("Kur…") { controller.copyClaudeChannelSetup() }
                Toggle("Claude'a cevaplara izin ver", isOn: Binding(
                    get: { controller.claudeReplies }, set: { controller.setClaudeReplies($0) }))
                    .toggleStyle(.switch)
                    .controlSize(.mini)
                    .labelsHidden()
            }
        }
        .modifier(Grouped())
    }

    /// What the replies row says under its title (security.md 5.16).
    private var claudeRepliesNote: String {
        if let note = controller.claudeChannelNote { return note }
        guard controller.claudeReplies else { return "Kapalı" }
        if let error = controller.claudeChannelError { return error }
        if !controller.devices.contains(where: \.claudeApprovals) {
            return "Hiçbir cihaz işaretli değil; Cihazlar listesinde işaretle."
        }
        switch controller.claudeChannelCount {
        case 0: return "Açık oturum yok: Claude Code'u claude-deck ile başlat. VPN'de kapalı."
        default: return "\(controller.claudeChannelCount) oturum bağlı. VPN'de kapalı."
        }
    }

    /// What the approvals row says under its title (security.md 5.5).
    private var claudeApprovalsNote: String {
        guard controller.claudeApprovals else { return "Kapalı" }
        if let error = controller.claudePermissionError { return error }
        let rule = "Bash ve WebFetch onaylanabilir; dosya araçları yalnızca reddedilir. VPN'de kapalı."
        if !controller.devices.contains(where: \.claudeApprovals) {
            return "Hiçbir cihaz işaretli değil; Cihazlar listesinde işaretle. " + rule
        }
        return rule
    }

    /// "Open at login" (LoginItem.swift). Disabled for a copy outside an Applications folder.
    private var generalSection: some View {
        PanelRow(symbol: "power", tint: .green, title: "Girişte aç", subtitle: loginItemNote) {
            if controller.loginItem == .needsApproval {
                Button("Ayarlar…") { controller.openLoginItemSettings() }
            } else {
                Toggle("Girişte aç", isOn: Binding(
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
        case .on: return "Girişte ve çökerse deckOS kendiliğinden açılır."
        case .off: return nil
        case .needsApproval: return "Sistem Ayarları → Genel → Giriş Öğeleri'nde DeckHost'u aç."
        case .notInstalled: return "Yalnızca kurulu kopyada: scripts/install-host.sh ile kur."
        }
    }

    private var footer: some View {
        VStack(spacing: 0) {
            MenuRow(title: "Yapılandırmayı aç…") { controller.editConfig() }
            MenuRow(title: "Yeniden yükle", shortcut: "⌘R") { controller.reloadConfig() }
                .keyboardShortcut("r")
            MenuRow(title: "deckOS’tan çık", shortcut: "⌘Q") { NSApplication.shared.terminate(nil) }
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
                Text("“\(p.deviceName)” eklensin mi?").font(.title2)
                Text("iPad'deki kod bununla aynı olmalı:")
                Text("\(String(p.sas.prefix(3))) \(String(p.sas.suffix(3)))")
                    .font(.system(size: 40, weight: .semibold, design: .monospaced))
                HStack {
                    Button("Reddet") { controller.answer(accept: false) }
                    Button("Ekle") { controller.answer(accept: true) }.keyboardShortcut(.defaultAction)
                }
            } else if let invite = controller.invite {
                Text("iPad'de deckOS ile bu kodu okut").font(.title2)
                if let image = qrImage(invite.uri(address: controller.inviteAddress)) {
                    Image(nsImage: image).interpolation(.none).resizable().frame(width: 260, height: 260)
                }
                Text("Kod 2 dakika geçerli ve tek kullanımlık.").foregroundStyle(.secondary)
                Button("İptal") { controller.stopPairing() }
            } else if let name = controller.pairedName {
                Text("“\(name)” eşleşti.").font(.title2)
            } else {
                Text("Eşleştirme kapalı.")
                Button("Yeni kod oluştur") { controller.startPairing() }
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
        TextField("Şehir", text: $text)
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
