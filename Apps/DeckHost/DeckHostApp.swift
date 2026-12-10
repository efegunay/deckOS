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
        MenuBarExtra("deckOS", systemImage: "square.grid.3x3") {
            HostMenu(controller: controller)
        }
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

    /// Writes the status line bridge and copies the `statusLine` setting for
    /// `~/.claude/settings.json` (protocol.md 7.6). DeckHost never edits that file itself.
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
        case .remoteAccessChanged:
            updateRemoteAccess()
            // The port check finishes after the QR is drawn: drop `a` if the port is taken.
            if invite != nil { inviteAddress = server?.vpnAddress }
        }
    }
}

struct HostMenu: View {
    @ObservedObject var controller: HostController
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        Text("deckOS: \(controller.status)")
        Divider()
        Button("Yeni cihaz eşleştir…") {
            controller.startPairing()
            openWindow(id: "pair")
            NSApp.activate(ignoringOtherApps: true)
        }
        Menu("Cihazlar") {
            if controller.devices.isEmpty { Text("Cihaz yok") }
            ForEach(controller.devices, id: \.deviceID) { device in
                Button("Kaldır: \(device.name)") { controller.remove(device) }
            }
        }
        Divider()
        Toggle("VPN üzerinden erişime izin ver", isOn: Binding(
            get: { controller.allowVPN }, set: { controller.setAllowVPN($0) }))
        if controller.allowVPN {
            if controller.fixedPortUnavailable {
                Text("Port \(String(DeckProtocol.port)) kullanımda; uzaktan erişim çalışmaz.")
            } else if let address = controller.vpnAddress {
                Text("Uzak adres: \(address)")
            } else {
                Text("Tailscale adresi bulunamadı. Tailscale açık mı?")
            }
            Text("Uzaktan bağlantılarda betikler kapalı.")
        }
        Menu("Ekranlar") {
            if controller.displayNames.isEmpty { Text("Ekran yok") }
            ForEach(controller.displayNames, id: \.self) { Text($0) }
        }
        Divider()
        Button("Yapılandırmayı düzenle…") { controller.editConfig() }
        Button("Yapılandırmayı yeniden yükle") { controller.reloadConfig() }
            .keyboardShortcut("r")
        if let error = controller.configError {
            Text("config.json yüklenmedi: \(error)")
        }
        Button("Claude Code köprüsünü kur…") { controller.installClaudeBridge() }
        if let note = controller.claudeBridgeNote { Text(note) }
        if let error = controller.tokenReceiverError { Text(error) }
        if controller.missingPermissions.contains(.accessibility) {
            Divider()
            Text("Kısayol, medya tuşları, ekran kilidi ve pencere taşıma için Erişilebilirlik izni gerekli.")
            Button("Erişilebilirlik izni ver…") { controller.requestAccessibility() }
        }
        if controller.missingPermissions.contains(.automation) {
            Divider()
            Text("Kapat, yeniden başlat ve oturumu kapat ilk kullanımda Otomasyon izni ister.")
            Button("Otomasyon ayarlarını aç…") { controller.openAutomationSettings() }
        }
        Divider()
        Button("deckOS'tan çık") { NSApplication.shared.terminate(nil) }
            .keyboardShortcut("q")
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
