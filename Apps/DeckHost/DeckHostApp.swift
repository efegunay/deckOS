import AppKit
import CoreImage.CIFilterBuiltins
import DeckCore
import SwiftUI

/// Mac host: menu bar item, pairing window and device list. Settings UI comes later; the
/// configuration is `config.json` (docs/config.md), edited by hand and reloaded from the menu.
@main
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
    /// Why the Claude Code token receiver is not running (security.md 5.3).
    @Published var tokenReceiverError: String?
    /// Paired devices with a live, authenticated connection.
    @Published var connectedIDs: Set<String> = []
    /// "Send Claude Code permission prompts to the iPad" (`settings.claudeApprovals`,
    /// security.md 5.5) and why the hook's socket is not open, if it is not.
    @Published var claudeApprovals = false
    @Published var claudePermissionError: String?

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
    func reloadConfig() {
        guard FileManager.default.fileExists(atPath: HostStore.configURL.path) else {
            configError = "config.json bulunamadı"
            return
        }
        let (config, error) = HostStore.loadConfig()
        configError = error
        guard error == nil else { return }
        server?.replaceConfig(config)
        updatePermissions()
        updateRemoteAccess()
        updateClaudeApprovals()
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

    // MARK: Claude Code permission prompts (security.md 5.5)

    /// The menu switch. Saved in `config.json` (`settings.claudeApprovals`, docs/config.md) the
    /// same way as the VPN switch: the file is read again and only this setting changes.
    /// Turning it off answers open prompts `none` and closes the iPad's cards.
    func setClaudeApprovals(_ on: Bool) {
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
        config.settings.claudeApprovals = on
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
    }

    private func updateRemoteAccess() {
        allowVPN = server?.core.config.settings.allowVPN ?? false
        vpnAddress = server?.vpnAddress
        fixedPortUnavailable = server?.fixedPortUnavailable ?? false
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
            claudePermissionError = server?.claudePermissionFailure
        case .remoteAccessChanged:
            updateRemoteAccess()
            // The port check finishes after the QR is drawn: drop `a` if the port is taken.
            if invite != nil { inviteAddress = server?.vpnAddress }
        }
    }
}

/// The Stüdyo look of the iPad app, on the Mac (dark, one amber accent).
enum HostStyle {
    static let background = Color(red: 0.051, green: 0.055, blue: 0.063)      // #0D0E10
    static let surface = Color(red: 0.090, green: 0.098, blue: 0.110)         // #17191C
    static let raised = Color(red: 0.141, green: 0.149, blue: 0.165)          // #24262A
    static let edge = Color(red: 0.173, green: 0.184, blue: 0.204)            // #2C2F34
    static let text = Color(red: 0.949, green: 0.949, blue: 0.953)
    static let secondaryText = Color(red: 0.541, green: 0.553, blue: 0.576)
    static let accent = Color(red: 0.961, green: 0.647, blue: 0.141)          // #F5A524
    static let ok = Color(red: 0.239, green: 0.839, blue: 0.549)
    static let warnFill = Color(red: 0.165, green: 0.122, blue: 0.039)        // #2A1F0A
    static let warnText = Color(red: 0.961, green: 0.769, blue: 0.420)
    static let errorFill = Color(red: 0.227, green: 0.090, blue: 0.098)
    static let errorText = Color(red: 0.949, green: 0.627, blue: 0.655)
}

/// The menu bar panel: status, warnings, devices, remote access, displays, configuration.
struct HostPanel: View {
    @ObservedObject var controller: HostController
    @Environment(\.openWindow) private var openWindow
    /// The device whose × was pressed: its row asks before removing (security.md 4.4).
    @State private var confirmRemove: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            header
            warnings
            devicesCard
            remoteAccessCard
            displaysCard
            claudeCard
            footer
        }
        .padding(14)
        .frame(width: 360)
        .background(HostStyle.background)
        .foregroundStyle(HostStyle.text)
        .tint(HostStyle.accent)
        .environment(\.colorScheme, .dark)
        // A half-finished "remove?" does not wait for the next time the panel opens.
        .onDisappear { confirmRemove = nil }
    }

    private var header: some View {
        HStack {
            Text("deckOS").font(.system(size: 16, weight: .bold))
            Spacer()
            HStack(spacing: 7) {
                Circle()
                    .fill(controller.connectedIDs.isEmpty ? HostStyle.secondaryText : HostStyle.ok)
                    .frame(width: 7, height: 7)
                Text(statusText).font(.system(size: 12, weight: .medium))
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 5)
            .background(Capsule().fill(HostStyle.surface))
        }
    }

    private var statusText: String {
        let n = controller.connectedIDs.count
        return n > 0 ? "\(n) iPad bağlı" : controller.status
    }

    @ViewBuilder private var warnings: some View {
        if let error = controller.configError {
            Banner(text: "config.json yüklenmedi: \(error)", fill: HostStyle.errorFill,
                   ink: HostStyle.errorText, button: "Düzenle…") { controller.editConfig() }
        }
        if let error = controller.tokenReceiverError {
            Text(error)
                .font(.system(size: 12))
                .foregroundStyle(HostStyle.warnText)
                .fixedSize(horizontal: false, vertical: true)
        }
        if controller.missingPermissions.contains(.accessibility) {
            Banner(text: "Kısayol, medya tuşları, ekran kilidi ve pencere taşıma için "
                       + "Erişilebilirlik izni gerekli.",
                   fill: HostStyle.warnFill, ink: HostStyle.warnText, button: "İzin ver…") {
                controller.requestAccessibility()
            }
        }
        if controller.missingPermissions.contains(.automation) {
            Banner(text: "Kapat, yeniden başlat ve oturumu kapat ilk kullanımda Otomasyon izni ister.",
                   fill: HostStyle.warnFill, ink: HostStyle.warnText, button: "Ayarları aç…") {
                controller.openAutomationSettings()
            }
        }
    }

    private var devicesCard: some View {
        Card {
            HStack {
                CardTitle("CİHAZLAR")
                Spacer()
                Button("+ Eşleştir") {
                    controller.startPairing()
                    openWindow(id: "pair")
                    NSApp.activate(ignoringOtherApps: true)
                }
                .buttonStyle(.plain)
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(HostStyle.accent)
            }
            if controller.devices.isEmpty {
                Text("Eşleşmiş cihaz yok").foregroundStyle(HostStyle.secondaryText)
            }
            ForEach(controller.devices, id: \.deviceID) { device in
                deviceRow(device)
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
            .controlSize(.small)
            .padding(.vertical, 3)
        } else {
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 10) {
                    Circle().fill(connected ? HostStyle.ok : HostStyle.edge).frame(width: 8, height: 8)
                    Text(device.name).lineLimit(1)
                    Spacer()
                    Text(connected ? "bağlı" : lastSeen(device))
                        .font(.system(size: 12))
                        .foregroundStyle(HostStyle.secondaryText)
                    Button {
                        confirmRemove = device.deviceID
                    } label: {
                        Image(systemName: "xmark").font(.system(size: 10, weight: .bold))
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(HostStyle.secondaryText)
                    .help("Bu cihazı kaldır")
                    .accessibilityLabel("\(device.name) kaldır")
                }
                // Per device, off for a new device (security.md 5.5): a second paired iPad (e.g. a
                // family member's) cannot approve commands unless it is marked here.
                Toggle("Claude izinlerine cevap verebilir", isOn: Binding(
                    get: { device.claudeApprovals }, set: { controller.setClaudeApprovals(device, $0) }))
                    .toggleStyle(.checkbox)
                    .controlSize(.small)
                    .font(.system(size: 12))
                    .foregroundStyle(HostStyle.secondaryText)
                    .padding(.leading, 18)
            }
            .padding(.vertical, 3)
        }
    }

    private func lastSeen(_ device: PairedDevice) -> String {
        guard let date = device.lastSeen else { return "hiç bağlanmadı" }
        let f = RelativeDateTimeFormatter()
        f.locale = Locale(identifier: "tr_TR")
        f.unitsStyle = .short
        return f.localizedString(for: date, relativeTo: Date())
    }

    private var remoteAccessCard: some View {
        Card {
            Toggle("VPN üzerinden erişime izin ver", isOn: Binding(
                get: { controller.allowVPN }, set: { controller.setAllowVPN($0) }))
                .toggleStyle(.switch)
            if controller.allowVPN {
                Group {
                    if controller.fixedPortUnavailable {
                        Text("Port \(String(DeckProtocol.port)) kullanımda; uzaktan erişim çalışmaz.")
                            .foregroundStyle(HostStyle.warnText)
                    } else if let address = controller.vpnAddress {
                        Text("Uzak adres: \(address)").textSelection(.enabled)
                    } else {
                        Text("Tailscale adresi bulunamadı. Tailscale açık mı?")
                            .foregroundStyle(HostStyle.warnText)
                    }
                    Text("Uzaktan bağlantılarda betikler kapalı.")
                }
                .font(.system(size: 12))
                .foregroundStyle(HostStyle.secondaryText)
            }
        }
    }

    private var displaysCard: some View {
        Card {
            CardTitle("EKRANLAR")
            if controller.displayNames.isEmpty {
                Text("Ekran yok").foregroundStyle(HostStyle.secondaryText)
            } else {
                // Names to use in `app.open` `display` (config.md).
                FlowChips(items: controller.displayNames)
            }
        }
    }

    /// Pano tiles read Claude Code's status line through this bridge (protocol.md 7.6).
    private var claudeCard: some View {
        Card {
            HStack {
                CardTitle("CLAUDE CODE")
                Spacer()
                Button("Köprüyü kur…") { controller.installClaudeBridge() }
                    .buttonStyle(.plain)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(HostStyle.accent)
            }
            if let note = controller.claudeBridgeNote {
                Text(note)
                    .font(.system(size: 12))
                    .foregroundStyle(HostStyle.secondaryText)
                    .fixedSize(horizontal: false, vertical: true)
            }
            // security.md 5.5: off by default; only devices marked in the list above get prompts,
            // never over VPN. Any error leaves the question in the terminal.
            Toggle("Claude izin sorularını iPad'e gönder", isOn: Binding(
                get: { controller.claudeApprovals }, set: { controller.setClaudeApprovals($0) }))
                .toggleStyle(.switch)
            if controller.claudeApprovals {
                Group {
                    if let error = controller.claudePermissionError {
                        Text(error).foregroundStyle(HostStyle.warnText)
                    } else if !controller.devices.contains(where: \.claudeApprovals) {
                        Text("Hiçbir cihaz işaretli değil; Cihazlar listesinde işaretle.")
                            .foregroundStyle(HostStyle.warnText)
                    }
                    Text("Bash ve WebFetch iPad'den onaylanabilir; dosya araçları yalnızca reddedilir. "
                         + "VPN üzerinden kapalı.")
                }
                .font(.system(size: 12))
                .foregroundStyle(HostStyle.secondaryText)
                .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private var footer: some View {
        HStack(spacing: 8) {
            Button("Yapılandırma…") { controller.editConfig() }
                .frame(maxWidth: .infinity)
            Button("Yeniden yükle") { controller.reloadConfig() }
                .keyboardShortcut("r")
                .frame(maxWidth: .infinity)
            Button("Çık") { NSApplication.shared.terminate(nil) }
                .keyboardShortcut("q")
        }
        .controlSize(.regular)
    }
}

private struct Card<Content: View>: View {
    @ViewBuilder let content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 6) { content }
            .padding(.horizontal, 12)
            .padding(.vertical, 10)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(HostStyle.surface))
    }
}

private struct CardTitle: View {
    let text: String
    init(_ text: String) { self.text = text }

    var body: some View {
        Text(text).font(.system(size: 11, weight: .semibold)).foregroundStyle(HostStyle.secondaryText)
    }
}

/// A warning with one action, at the top of the panel.
private struct Banner: View {
    let text: String
    let fill: Color
    let ink: Color
    let button: String
    let action: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Label(text, systemImage: "exclamationmark.triangle.fill")
                .foregroundStyle(ink)
                .fixedSize(horizontal: false, vertical: true)
            Button(button, action: action).controlSize(.small)
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(fill))
    }
}

/// Display names as wrapping chips.
private struct FlowChips: View {
    let items: [String]

    var body: some View {
        ChipLayout(spacing: 6) {
            ForEach(items, id: \.self) { name in
                Text(name)
                    .font(.system(size: 12))
                    .padding(.horizontal, 9)
                    .padding(.vertical, 4)
                    .background(Capsule().fill(HostStyle.raised))
                    .textSelection(.enabled)
            }
        }
    }
}

/// Left-to-right layout that wraps to the next line.
private struct ChipLayout: SwiftUI.Layout {
    var spacing: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width ?? .infinity
        var x: CGFloat = 0, y: CGFloat = 0, row: CGFloat = 0, widest: CGFloat = 0
        for s in subviews {
            let size = s.sizeThatFits(.unspecified)
            if x > 0, x + size.width > width { x = 0; y += row + spacing; row = 0 }
            x += size.width + spacing
            row = max(row, size.height)
            widest = max(widest, x - spacing)
        }
        return CGSize(width: min(widest, width), height: y + row)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var x = bounds.minX, y = bounds.minY, row: CGFloat = 0
        for s in subviews {
            let size = s.sizeThatFits(.unspecified)
            if x > bounds.minX, x + size.width > bounds.maxX { x = bounds.minX; y += row + spacing; row = 0 }
            s.place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(size))
            x += size.width + spacing
            row = max(row, size.height)
        }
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
