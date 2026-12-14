import AppKit
import DeckCore
import SwiftUI

/// The Settings window's tabs. `HostController.settingsTab` picks one before the window opens.
enum SettingsTab: Hashable {
    case general, devices, pages, claude, integrations
}

/// The standard Settings window (⌘,): everything that used to crowd the menu bar panel. Every
/// switch writes `config.json` or `devices.json` through `HostController`, the same calls the
/// panel used, so the file rules stay as they were (docs/config.md, security.md 5.5, 5.16, 9).
struct SettingsView: View {
    @Bindable var controller: HostController

    var body: some View {
        TabView(selection: $controller.settingsTab) {
            GeneralSettings(controller: controller)
                .modifier(SettingsPane())
                .tabItem { Label("General", systemImage: "gearshape") }
                .tag(SettingsTab.general)
            DevicesSettings(controller: controller)
                .modifier(SettingsPane())
                .tabItem { Label("Devices", systemImage: "ipad.and.iphone") }
                .tag(SettingsTab.devices)
            PageEditorView(controller: controller)
                .frame(minWidth: PageEditorView.minWidth, maxWidth: .infinity,
                       minHeight: PageEditorView.minHeight, maxHeight: .infinity)
                .tabItem { Label("Pages", systemImage: "square.grid.2x2") }
                .tag(SettingsTab.pages)
            ClaudeSettingsTab(controller: controller)
                .modifier(SettingsPane())
                .tabItem { Label("Claude", systemImage: "text.bubble") }
                .tag(SettingsTab.claude)
            IntegrationsSettings(controller: controller)
                .modifier(SettingsPane())
                .tabItem { Label("Integrations", systemImage: "puzzlepiece.extension") }
                .tag(SettingsTab.integrations)
        }
        .onAppear { controller.refreshForSettings() }
        .background(ResizableWindow())
    }
}

/// Lets the user resize the window it sits in from its edges and corners. SwiftUI's Settings
/// window is fixed size by default; the scene's `.windowResizability(.contentMinSize)` keeps the
/// smallest size each tab needs.
struct ResizableWindow: NSViewRepresentable {
    func makeNSView(context: Context) -> NSView { Probe() }
    func updateNSView(_ nsView: NSView, context: Context) {}

    private final class Probe: NSView {
        private var observer: NSObjectProtocol?

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            if let observer { NotificationCenter.default.removeObserver(observer) }
            observer = nil
            guard let window else { return }
            Self.allowResize(window)
            // Switching tabs resizes the window and may reset its style; put it back each time.
            observer = NotificationCenter.default.addObserver(
                forName: NSWindow.didResizeNotification, object: window, queue: .main) { note in
                if let window = note.object as? NSWindow { Self.allowResize(window) }
            }
        }

        /// Resizable, with no upper limit; the tab's content still sets the smallest size.
        static func allowResize(_ window: NSWindow) {
            if !window.styleMask.contains(.resizable) { window.styleMask.insert(.resizable) }
            let big = NSSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
            if window.contentMaxSize != big { window.contentMaxSize = big }
        }

        deinit {
            if let observer { NotificationCenter.default.removeObserver(observer) }
        }
    }
}

/// Shows the Settings window on `tab` and brings DeckHost to the front: as a menu bar app it is
/// not active when the panel's button is pressed.
@MainActor
func showSettings(_ controller: HostController, tab: SettingsTab? = nil,
                  open: OpenSettingsAction) {
    if let tab { controller.settingsTab = tab }
    // Activate first: a menu bar app is not active, and the window would open behind others.
    NSApp.activate(ignoringOtherApps: true)
    open()
}

// MARK: General

private struct GeneralSettings: View {
    @Bindable var controller: HostController

    var body: some View {
        Form {
            Section("Startup") {
                LabeledContent {
                    if controller.loginItem == .needsApproval {
                        Button("Open Login Items…") { controller.openLoginItemSettings() }
                    } else {
                        Toggle("Open at Login", isOn: Binding(
                            get: { controller.loginItem == .on }, set: { controller.setLoginItem($0) }))
                            .labelsHidden()
                            .toggleStyle(.switch)
                            .disabled(controller.loginItem == .notInstalled)
                    }
                } label: {
                    Text("Open at Login")
                    if let note = loginItemNote { Text(note) }
                }
                if controller.updater.isAvailable {
                    LabeledContent("Updates") {
                        Button("Check for Updates…") { controller.updater.checkForUpdates() }
                            .disabled(!controller.canCheckForUpdates)
                    }
                }
            }
            Section {
                LabeledContent {
                    HStack {
                        Button("Open…") { controller.editConfig() }
                        Button("Show in Finder") { controller.showConfigInFinder() }
                        Button("Reload") { controller.reloadConfig() }
                    }
                } label: {
                    Text("config.json")
                    if let error = controller.configError {
                        Text("Not loaded: \(error)").foregroundStyle(.red)
                    } else {
                        Text("~/Library/Application Support/deckOS")
                    }
                }
                LabeledContent {
                    Button("Use New Layout…") { controller.useNewLayout() }
                } label: {
                    Text("Layout")
                    Text(controller.newLayoutNote
                         ?? "Home with Needs You, AI, Audio and Deck tabs. Keeps your own pages; backs up first.")
                }
                LabeledContent {
                    Button("Open…") { controller.openSetupAssistant() }
                } label: {
                    Text("Setup Assistant")
                    Text("Permissions, Claude Code and pairing, step by step.")
                }
            } header: {
                Text("Configuration")
            }
            Section("Permissions") {
                permissionRow("Accessibility", note: "Shortcuts, media keys, screen lock and moving windows.",
                              missing: controller.missingPermissions.contains(.accessibility),
                              button: "Allow…") { controller.requestAccessibility() }
                permissionRow("Automation", note: "Shut Down, Restart and Log Out ask for it on first use.",
                              missing: controller.missingPermissions.contains(.automation),
                              button: "Open Settings…") { controller.openAutomationSettings() }
            }
        }
        .formStyle(.grouped)
    }

    /// Only a permission a configured key needs is reported missing (security.md 10).
    private func permissionRow(_ title: String, note: String, missing: Bool, button: String,
                               action: @escaping () -> Void) -> some View {
        LabeledContent {
            if missing {
                Button(button, action: action)
            } else {
                Label("No action needed", systemImage: "checkmark.circle.fill")
                    .foregroundStyle(.secondary)
            }
        } label: {
            Text(title)
            Text(note)
        }
    }

    private var loginItemNote: String? {
        if let error = controller.loginItemError { return error }
        switch controller.loginItem {
        case .on: return "deckOS opens by itself at login and after a crash."
        case .off: return nil
        case .needsApproval: return "Turn on DeckHost in System Settings → General → Login Items."
        case .notInstalled: return "Installed copy only: install with scripts/setup.sh."
        }
    }
}

// MARK: Devices

private struct DevicesSettings: View {
    @Bindable var controller: HostController
    @Environment(\.openWindow) private var openWindow
    /// The device whose remove button was pressed: asks before removing (security.md 4.4).
    @State private var confirmRemove: PairedDevice?

    var body: some View {
        Form {
            Section {
                if controller.devices.isEmpty {
                    Text("No paired devices").foregroundStyle(.secondary)
                }
                ForEach(controller.devices, id: \.deviceID) { device in
                    let connected = controller.connectedIDs.contains(device.deviceID)
                    LabeledContent {
                        Button("Remove…") { confirmRemove = device }
                    } label: {
                        Label {
                            Text(device.label(among: controller.devices))
                            Text(connected ? "Connected" : device.lastSeenText)
                        } icon: {
                            Image(systemName: "ipad.and.iphone")
                                .foregroundStyle(connected ? Color.accentColor : Color.secondary)
                        }
                    }
                }
            } header: {
                Text("Paired Devices")
            } footer: {
                HStack {
                    Spacer()
                    Button("Pair Device…") {
                        controller.startPairing()
                        openWindow(id: "pair")
                    }
                }
            }
            Section {
                Toggle(isOn: Binding(get: { controller.allowVPN }, set: { controller.setAllowVPN($0) })) {
                    Text("Allow Access over VPN")
                    Text(vpnNote)
                }
            } header: {
                Text("Remote Access")
            }
            Section {
                if controller.displayNames.isEmpty {
                    Text("No displays").foregroundStyle(.secondary)
                }
                // Two identical monitors can share a name.
                ForEach(Array(controller.displayNames.enumerated()), id: \.offset) { _, name in
                    Text(name).textSelection(.enabled)
                }
            } header: {
                Text("Displays")
            } footer: {
                Text("An Open App key can open its app on one of these displays.")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
        .confirmationDialog("Remove “\(confirmRemove?.name ?? "")”?",
                            isPresented: Binding(get: { confirmRemove != nil },
                                                 set: { if !$0 { confirmRemove = nil } }),
                            presenting: confirmRemove) { device in
            Button("Remove", role: .destructive) {
                controller.remove(device)
                confirmRemove = nil
            }
            Button("Cancel", role: .cancel) { confirmRemove = nil }
        } message: { _ in
            Text("The device has to be paired again to connect.")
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
}

/// The size of every preference tab except the page editor, which needs more room.
private struct SettingsPane: ViewModifier {
    func body(content: Content) -> some View {
        content.frame(minWidth: 560, maxWidth: .infinity, minHeight: 480, maxHeight: .infinity)
    }
}

extension PairedDevice {
    /// "Never connected" or how long ago the device was last seen, in English.
    var lastSeenText: String {
        guard let date = lastSeen else { return "Never connected" }
        return Self.relative.localizedString(for: date, relativeTo: Date())
    }

    private static let relative: RelativeDateTimeFormatter = {
        let f = RelativeDateTimeFormatter()
        f.locale = Locale(identifier: "en_US")
        f.unitsStyle = .short
        return f
    }()
}

// MARK: Claude

private struct ClaudeSettingsTab: View {
    @Bindable var controller: HostController

    var body: some View {
        Form {
            Section {
                LabeledContent {
                    Button("Set Up…") { controller.openSetupAssistant(step: .claude) }
                } label: {
                    Text("Claude Code Bridge")
                    if let note = setUpNote { Text(note) }
                }
            } footer: {
                Text("Usage limits, sessions and tokens on the Dashboard come through this bridge.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            // security.md 5.5: off by default; only marked devices get prompts, never over VPN.
            Section {
                Toggle(isOn: Binding(get: { controller.claudeApprovals },
                                     set: { controller.setClaudeApprovals($0) })) {
                    Text("Send Claude Permission Prompts to Devices")
                    Text(approvalsNote)
                }
                // security.md 5.16: fixed texts from config.json, marked devices only, never over VPN.
                LabeledContent {
                    HStack {
                        Button("Copy Commands") { controller.copyClaudeChannelSetup() }
                            .help("Copies the two Terminal lines that let Claude Code take replies from a device")
                        Toggle("Allow Replies to Claude", isOn: Binding(
                            get: { controller.claudeReplies }, set: { controller.setClaudeReplies($0) }))
                            .labelsHidden()
                            .toggleStyle(.switch)
                    }
                } label: {
                    Text("Allow Replies to Claude")
                    Text(repliesNote)
                }
            } header: {
                Text("Answer Claude from a Device")
            }
            // Per device, off for a new device (security.md 5.5, 5.16): a second paired device
            // (e.g. a family member's) cannot approve commands or send replies unless marked.
            Section {
                if controller.devices.isEmpty {
                    Text("No paired devices").foregroundStyle(.secondary)
                }
                ForEach(controller.devices, id: \.deviceID) { device in
                    Toggle(device.label(among: controller.devices), isOn: Binding(
                        get: { device.claudeApprovals }, set: { controller.setClaudeApprovals(device, $0) }))
                }
            } header: {
                Text("Can Reply to Claude")
            } footer: {
                Text("Only marked devices get permission prompts and can send replies. Bash and WebFetch "
                     + "can be approved; file tools can only be denied. Off over VPN.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            // security.md 5.16 "Typed text": free text needs this second mark, off for a new
            // device; the device asks for Face ID or its passcode before each send.
            Section {
                if controller.devices.isEmpty {
                    Text("No paired devices").foregroundStyle(.secondary)
                }
                ForEach(controller.devices, id: \.deviceID) { device in
                    Toggle(device.label(among: controller.devices), isOn: Binding(
                        get: { device.claudeCompose }, set: { controller.setClaudeCompose(device, $0) }))
                        .disabled(!device.claudeApprovals)
                    if device.claudeApprovals && device.claudeCompose {
                        Toggle("Confirm Typed Text on This Mac", isOn: Binding(
                            get: { device.claudeComposeConfirm },
                            set: { controller.setClaudeComposeConfirm(device, $0) }))
                            .padding(.leading, 16)
                    }
                }
            } header: {
                Text("Can Type to Claude")
            } footer: {
                Text("Marked devices can type any text to the Claude session shown on the key, after "
                     + "Face ID or the device passcode. Needs Can Reply to Claude. Off over VPN. With "
                     + "confirmation on, the text waits for Send on this Mac.")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
    }

    /// Live state first; the last "Copy Settings Instead" note while not connected.
    private var setUpNote: String? {
        if controller.claudeSetUp == true { return "Connected" }
        return controller.claudeBridgeNote ?? (controller.claudeSetUp == false ? "Not connected" : nil)
    }

    private var noDevice: Bool { !controller.devices.contains(where: \.claudeApprovals) }

    /// security.md 5.5.
    private var approvalsNote: String {
        guard controller.claudeApprovals else { return "Off" }
        if let error = controller.claudePermissionError { return error }
        return noDevice ? "No device is marked; mark one below." : "On"
    }

    /// security.md 5.16.
    private var repliesNote: String {
        if let note = controller.claudeChannelNote { return note }
        guard controller.claudeReplies else { return "Off" }
        if let error = controller.claudeChannelError { return error }
        if noDevice { return "No device is marked; mark one below." }
        switch controller.claudeChannelCount {
        case 0: return "No open session: start Claude Code with claude-deck."
        case let n: return "\(n) session\(n == 1 ? "" : "s") connected."
        }
    }
}

// MARK: Integrations

private struct IntegrationsSettings: View {
    @Bindable var controller: HostController

    var body: some View {
        Form {
            // security.md 5.7: the city is sent only to Open-Meteo.
            Section {
                LabeledContent {
                    CityField(city: controller.weatherCity) { controller.setWeatherCity($0) }
                } label: {
                    Text("City")
                    Text(controller.weatherError ?? "From Open-Meteo, every 30 minutes")
                }
            } header: {
                Text("Weather")
            }
            // security.md 5.15: Codex hooks for the Codex page, added from the setup window.
            Section {
                LabeledContent {
                    Button("Set Up…") { controller.openSetupAssistant(step: .codex) }
                } label: {
                    Text("Codex Hooks")
                    Text("Sessions and tokens on the Codex page")
                }
            } header: {
                Text("Codex")
            }
            // security.md 5.21: Antigravity hooks for the Antigravity page, added from the setup window.
            Section {
                LabeledContent {
                    Button("Set Up…") { controller.openSetupAssistant(step: .antigravity) }
                } label: {
                    Text("Antigravity Hooks")
                    Text("Sessions and tokens on the Antigravity page")
                }
            } header: {
                Text("Antigravity")
            }
            // security.md 5.12: typed here, kept in the Keychain only.
            Section {
                LabeledContent {
                    Button("Enter OBS Password…") { controller.askOBSPassword() }
                } label: {
                    Text("OBS WebSocket")
                    Text(controller.obsStatus ?? "No key uses OBS.")
                }
            } header: {
                Text("OBS")
            }
            // security.md 5.13: the script that moves FL Studio's mixer from the FL Mixer page.
            Section {
                LabeledContent {
                    Button("Install Script") { controller.installFLStudioScript() }
                } label: {
                    Text("Mixer Script")
                    Text(controller.flStudioNote
                        ?? "For the FL Studio Mixer page (Edit Pages \u{2192} ready-made pages)")
                }
            } header: {
                Text("FL Studio")
            }
            // security.md 5.13: the Remote Script that moves Live's mixer from the Ableton Live page.
            Section {
                LabeledContent {
                    Button("Install Script") { controller.installAbletonScript() }
                } label: {
                    Text("Mixer Script")
                    Text(controller.abletonNote
                        ?? "For the Ableton Live Mixer page (Edit Pages \u{2192} ready-made pages)")
                }
            } header: {
                Text("Ableton Live")
            }
            // security.md 5.13: Logic's own Mackie Control support on the "deckOS Logic" MIDI port pair.
            Section {
                LabeledContent {
                    EmptyView()
                } label: {
                    Text("Mackie Control")
                    Text("For the Logic Pro Mixer page: in Logic, Control Surfaces \u{2192} Setup, Mackie Control "
                        + "with \u{201C}deckOS Logic\u{201D} as input and output. No script.")
                }
            } header: {
                Text("Logic Pro")
            }
            // security.md 5.11: local scripts only, token in push-auth.
            Section {
                LabeledContent {
                    HStack {
                        Button("Copy Push Example") { controller.copyPushExample() }
                        Button("Renew Token") { controller.copyPushExample(renew: true) }
                    }
                } label: {
                    Text("Pushed Values")
                    Text(controller.pushNote ?? "Scripts push values to 127.0.0.1:4318")
                }
            } header: {
                Text("Scripts")
            }
        }
        .formStyle(.grouped)
    }
}

extension PairedDevice {
    /// The device's name, with when it was paired when another device has the same name: iOS gives
    /// apps only "iPhone" or "iPad" as the name, so three phones all read "iPhone".
    func label(among devices: [PairedDevice]) -> String {
        guard devices.contains(where: { $0.deviceID != deviceID && $0.name == name }) else { return name }
        return "\(name), paired \(pairedAt.formatted(date: .abbreviated, time: .shortened))"
    }
}
