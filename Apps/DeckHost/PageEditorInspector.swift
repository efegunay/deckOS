import AppKit
import DeckCore
import SwiftUI
import UniformTypeIdentifiers

/// The selected key in the page editor: title, action, "Ask on the Mac" (K8), size, hiding in a
/// per-screen layout, delete. Only the actions the editor writes can be chosen
/// (`Action.isEditorWritable`); any other action in the file is shown and left as it is.
struct KeyInspector: View {
    @ObservedObject var controller: HostController
    let control: ControlConfig
    let page: PageConfig
    let config: HostConfig?
    let layout: EditorLayout
    let onDelete: () -> Void

    @State private var title = ""
    @State private var choice = ActionChoice.none
    @State private var urlText = ""
    @State private var shortcutName = ""
    @State private var confirmDelete = false
    @FocusState private var titleFocused: Bool
    @FocusState private var urlFocused: Bool
    @State private var urlError: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 10) {
                ActionIcon(control: control).frame(width: 38, height: 38)
                TextField("Title", text: $title)
                    .textFieldStyle(.roundedBorder)
                    .focused($titleFocused)
                    .onSubmit { saveTitle() }
                    // Saved when the field loses focus too, not only on Return.
                    .onChange(of: titleFocused) { _, now in if !now { saveTitle() } }
                    .disabled(control.kind != .key)
            }
            // Another key picked on the canvas replaces this inspector without moving focus.
            .onDisappear {
                if titleFocused { saveTitle() }
                if urlFocused { saveURL() }
            }
            if control.kind != .key {
                note("A fader or knob. Its action is set in config.json.")
            } else if let source = control.show {
                note("A Dashboard tile: \(source.defaultTitle). What it shows is set in config.json.")
            } else {
                actionSection
                Toggle("Ask on the Mac before running", isOn: Binding(
                    get: { control.confirmOnMac },
                    set: { save(action: control.action, confirm: $0) }))
                    .disabled(control.action == nil || control.action?.runsOnce == false)
            }
            sizeSection
            if let variant = layout.variant {
                Button("Hide on \(layout.title)") {
                    controller.editPages(.hideControl(controlID: control.controlID, variant: variant))
                }
            }
            Divider()
            if confirmDelete {
                HStack {
                    Text("Delete this key?")
                    Spacer()
                    Button("Cancel") { confirmDelete = false }
                    Button("Delete", role: .destructive) {
                        controller.editPages(.removeControl(controlID: control.controlID))
                        onDelete()
                    }
                }
            } else {
                Button("Delete Key", role: .destructive) { confirmDelete = true }
            }
        }
        .onAppear(perform: load)
        .onChange(of: control) { _, _ in load() }
    }

    private func load() {
        title = control.title ?? ""
        choice = ActionChoice(control.action)
        if case .openURL(let u)? = control.action { urlText = u } else { urlText = "" }
        if case .appleShortcut(let n)? = control.action { shortcutName = n } else { shortcutName = "" }
    }

    /// "youtube.com/…" becomes "https://youtube.com/…"; the address must pass the url.open rule
    /// (security.md 5.19) before it is saved.
    private func saveURL() {
        // The field closes when another action is picked; its focus loss must not save over it.
        guard choice == .url else { return }
        var text = urlText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { urlError = nil; return }
        // "youtube.com/…", "example.com:8080/x", "localhost:3000": a web address without https://.
        // A host (a dot, or localhost) with no ":" before the first "/", or with ":port", gets
        // https://. App links stay: "tel:5551234", "x-apple.systempreferences:com.apple…" (Codex #95).
        let authority = text.prefix { $0 != "/" }
        let parts = authority.split(separator: ":", maxSplits: 1, omittingEmptySubsequences: false)
        let host = parts.first.map(String.init) ?? ""
        let hostLike = host.contains(".") || host == "localhost"
        let port = parts.count > 1 ? parts[1] : ""
        if !text.contains("://"), hostLike, parts.count == 1 || (!port.isEmpty && port.allSatisfy(\.isNumber)) {
            text = "https://" + text
        }
        guard Action.openableURL(text) != nil else {
            urlError = "Not an address deckOS can open. Use a web address (https://…) or an app link."
            return
        }
        urlError = nil
        urlText = text
        if case .openURL(text)? = control.action { return }
        if title.isEmpty || title == "New Key", let host = URL(string: text)?.host {
            title = host.hasPrefix("www.") ? String(host.dropFirst(4)) : host
        }
        save(action: .openURL(text))
    }

    private func saveTitle() {
        guard control.kind == .key, title != (control.title ?? "") else { return }
        save(action: control.action)
    }

    private func note(_ text: String) -> some View {
        Text(text).font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
    }

    /// Saves the title with `action`. A new kind of action gets its own "Ask on the Mac" default
    /// (K8: on for irreversible system actions).
    private func save(action: Action?, confirm: Bool? = nil) {
        // K8: a newly chosen irreversible system action always starts with the question on.
        let changed = action != control.action
        var ask = confirm ?? (action?.kind == control.action?.kind ? control.confirmOnMac
            : (action?.confirmsOnMacByDefault ?? false))
        if confirm == nil, changed, action?.confirmsOnMacByDefault == true { ask = true }
        controller.editPages(.updateKey(controlID: control.controlID, title: title, action: action,
                                        confirmOnMac: ask))
    }

    // MARK: Action

    @ViewBuilder private var actionSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Action").font(.caption).foregroundStyle(.secondary)
            if choice == .other, let action = control.action {
                note("\(action.kind.rawValue): set in config.json. Choose another action to replace it.")
            }
            Picker("Action", selection: Binding(get: { choice }, set: { pick($0) })) {
                ForEach(ActionChoice.allCases.filter { $0 != .other || choice == .other }, id: \.self) {
                    Text($0.title).tag($0)
                }
            }
            .labelsHidden()
            fields
        }
    }

    /// A new app renames the key to the app's name, unless the user typed a title of their own
    /// (anything other than empty, "New Key" or the old app's name).
    private func pickApp(_ action: Action) {
        if case .openApp(let newID, _) = action {
            var oldID: String?
            if case .openApp(let id, _)? = control.action { oldID = id }
            let current = title.trimmingCharacters(in: .whitespaces)
            let oldNames = [oldID, oldID.flatMap(AppField.name(for:))].compactMap { $0 }
            if newID != oldID, current.isEmpty || current == "New Key" || oldNames.contains(current),
               let name = AppField.name(for: newID) {
                title = name
            }
        }
        save(action: action)
    }

    private var currentShortcut: DeckCore.KeyboardShortcut? {
        if case .keyboardShortcut(let s)? = control.action { return s }
        return nil
    }

    private func pick(_ new: ActionChoice) {
        choice = new
        // Saved at once when the choice needs nothing more; otherwise when its field is filled.
        if let action = new.defaultAction { save(action: action) }
        if new == .none { save(action: nil) }
    }

    @ViewBuilder private var fields: some View {
        switch choice {
        case .app:
            AppField(action: control.action, displays: controller.displayChoices) { pickApp($0) }
        case .shortcut:
            // A new recording keeps the chosen target app.
            ShortcutRecorder(shortcut: currentShortcut) { recorded in
                var s = recorded
                s.bundleID = currentShortcut?.bundleID
                save(action: .keyboardShortcut(s))
            }
            ShortcutTargetField(shortcut: currentShortcut) { save(action: .keyboardShortcut($0)) }
        case .appleShortcut:
            TextField("Shortcut name", text: $shortcutName)
                .textFieldStyle(.roundedBorder)
                .onSubmit { if !shortcutName.isEmpty { save(action: .appleShortcut(name: shortcutName)) } }
            note("The name of a shortcut in the Shortcuts app. Press Return to save.")
        case .url:
            TextField("https://…", text: $urlText)
                .textFieldStyle(.roundedBorder)
                .focused($urlFocused)
                .onSubmit { saveURL() }
                // Saved when the field loses focus too, not only on Return.
                .onChange(of: urlFocused) { _, now in if !now { saveURL() } }
            if let urlError {
                Text(urlError).font(.callout).foregroundStyle(.orange)
                    .fixedSize(horizontal: false, vertical: true)
            } else {
                note("A web address or an app link. Saved when you press Return or leave the field.")
            }
        case .media:
            Picker("Key", selection: Binding(
                get: { if case .mediaKey(let k)? = control.action { return k }; return MediaKey.playPause },
                set: { save(action: .mediaKey($0)) })) {
                ForEach(MediaKey.allCases, id: \.self) { Text(MediaKeyName.title($0)).tag($0) }
            }
            .labelsHidden()
        case .mixr:
            Picker("Audio", selection: Binding(
                get: { MixrChoice(control.action) ?? .outputMute },
                set: { save(action: $0.action) })) {
                ForEach(MixrChoice.allCases, id: \.self) { Text($0.title).tag($0) }
            }
            .labelsHidden()
            note("Needs the Mixr app on this Mac.")
        case .page:
            Picker("Page", selection: Binding(
                get: { PageChoice(control.action) ?? .next },
                set: { save(action: $0.action) })) {
                Text("Next Page").tag(PageChoice.next)
                Text("Previous Page").tag(PageChoice.previous)
                Text("Back").tag(PageChoice.back)
                Divider()
                ForEach(config?.pages ?? [], id: \.pageID) { p in
                    Text(p.title).tag(PageChoice.go(p.pageID))
                }
            }
            .labelsHidden()
        case .system:
            Picker("System", selection: Binding(
                get: { if case .system(let a)? = control.action { return a }; return SystemAction.lockScreen },
                set: { save(action: .system($0)) })) {
                ForEach(SystemAction.allCases, id: \.self) { Text(SystemName.title($0)).tag($0) }
            }
            .labelsHidden()
        case .claudeWrite:
            note("Opens a sheet on the device to type to Claude. Needs Can Type to Claude in Settings.")
        case .claudeSession:
            ClaudeSessionFields(action: control.action) { save(action: $0) }
        case .none, .other:
            EmptyView()
        }
    }

    // MARK: Size

    private var sizeSection: some View {
        let slot = currentSlot
        let grid = layout.grid
        return VStack(alignment: .leading, spacing: 6) {
            Text("Size on \(layout.title)").font(.caption).foregroundStyle(.secondary)
            if let slot {
                HStack {
                    Stepper("Width \(slot.colSpan)", value: Binding(
                        get: { slot.colSpan },
                        set: { resize(slot, w: $0, h: slot.rowSpan) }), in: 1 ... grid.columns)
                    Stepper("Height \(slot.rowSpan)", value: Binding(
                        get: { slot.rowSpan },
                        set: { resize(slot, w: slot.colSpan, h: $0) }), in: 1 ... grid.rows)
                }
                .controlSize(.small)
            } else {
                note("Hidden on this layout.")
            }
        }
    }

    private var currentSlot: GridSlot? {
        guard let variant = layout.variant else { return control.slot }
        var preview = page
        if preview.layouts[variant] == nil { preview.layouts[variant] = [:] }
        if case .at(let s)? = preview.resolvedLayout(variant)?[control.controlID] { return s }
        return nil
    }

    private func resize(_ slot: GridSlot, w: Int, h: Int) {
        let grid = layout.grid
        let target = GridSlot(col: min(slot.col, grid.columns - w), row: min(slot.row, grid.rows - h),
                              colSpan: w, rowSpan: h)
        controller.editPages(.moveControl(controlID: control.controlID, variant: layout.variant, to: target))
    }
}

/// The kinds of action the editor offers; `other` stands for one set in the file only.
enum ActionChoice: Hashable, CaseIterable {
    case none, app, shortcut, appleShortcut, url, media, mixr, page, system, claudeWrite, claudeSession, other

    init(_ action: Action?) {
        switch action {
        case nil: self = .none
        case .openApp?: self = .app
        case .keyboardShortcut?: self = .shortcut
        case .appleShortcut?: self = .appleShortcut
        case .openURL?: self = .url
        case .mediaKey?: self = .media
        case let a? where MixrChoice(a) != nil: self = .mixr
        case .page?: self = .page
        case .system?: self = .system
        case .claudeCompose?: self = .claudeWrite
        case .claudeNewSession?: self = .claudeSession
        default: self = .other
        }
    }

    var title: String {
        switch self {
        case .none: return "None"
        case .app: return "Open App"
        case .shortcut: return "Keyboard Shortcut"
        case .appleShortcut: return "Run Shortcut"
        case .url: return "Open URL"
        case .media: return "Media Control"
        case .mixr: return "Mixr Audio"
        case .page: return "Go to Page"
        case .system: return "System"
        case .claudeWrite: return "Write to Claude"
        case .claudeSession: return "New Claude Session"
        case .other: return "Set in config.json"
        }
    }

    /// The action saved as soon as the kind is picked; nil when a field must be filled first.
    var defaultAction: Action? {
        switch self {
        case .media: return .mediaKey(.playPause)
        case .mixr: return .mixrOutputMute
        case .page: return .page(.next)
        case .system: return .system(.lockScreen)
        // Opens the "Write…" sheet on the device; no text is stored (security.md 5.16).
        case .claudeWrite: return .claudeCompose
        case .claudeSession: return .claudeNewSession(folder: nil, terminal: .terminal)
        default: return nil
        }
    }
}

enum MixrChoice: Hashable, CaseIterable {
    case volumeUp, volumeDown, outputMute, micMute, talk

    init?(_ action: Action?) {
        switch action {
        case .mixrOutputVolume(let step)? where (step ?? 0) > 0: self = .volumeUp
        case .mixrOutputVolume(let step)? where (step ?? 0) < 0: self = .volumeDown
        case .mixrOutputMute?: self = .outputMute
        case .mixrInputMute?: self = .micMute
        case .mixrInputTalk?: self = .talk
        default: return nil
        }
    }

    var action: Action {
        switch self {
        case .volumeUp: return .mixrOutputVolume(step: 0.1)
        case .volumeDown: return .mixrOutputVolume(step: -0.1)
        case .outputMute: return .mixrOutputMute
        case .micMute: return .mixrInputMute
        case .talk: return .mixrInputTalk
        }
    }

    var title: String {
        switch self {
        case .volumeUp: return "Volume Up"
        case .volumeDown: return "Volume Down"
        case .outputMute: return "Mute Output"
        case .micMute: return "Mute Microphone"
        case .talk: return "Push to Talk"
        }
    }
}

enum PageChoice: Hashable {
    case next, previous, back, go(String)

    init?(_ action: Action?) {
        guard case .page(let t)? = action else { return nil }
        switch t {
        case .next: self = .next
        case .previous: self = .previous
        case .back: self = .back
        case .go(let id): self = .go(id)
        }
    }

    var action: Action {
        switch self {
        case .next: return .page(.next)
        case .previous: return .page(.previous)
        case .back: return .page(.back)
        case .go(let id): return .page(.go(pageID: id))
        }
    }
}

enum MediaKeyName {
    static func title(_ key: MediaKey) -> String {
        switch key {
        case .playPause: return "Play/Pause"
        case .next: return "Next Track"
        case .previous: return "Previous Track"
        case .volumeUp: return "Volume Up"
        case .volumeDown: return "Volume Down"
        case .mute: return "Mute"
        }
    }
}

enum SystemName {
    static func title(_ action: SystemAction) -> String {
        switch action {
        case .lockScreen: return "Lock Screen"
        case .sleep: return "Sleep"
        case .logOut: return "Log Out"
        case .restart: return "Restart"
        case .shutDown: return "Shut Down"
        case .quitAllApps: return "Quit All Apps"
        }
    }
}

/// Open App: pick an app in Finder or from the running apps; only its bundle ID is saved.
private struct AppField: View {
    let action: Action?
    /// (shown name, value saved in `display`): `builtin` for the Mac's own display.
    let displays: [(String, String)]
    let onPick: (Action) -> Void

    private var bundleID: String? {
        if case .openApp(let id, _)? = action { return id }
        return nil
    }
    private var display: String? {
        if case .openApp(_, let d)? = action { return d }
        return nil
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(appName ?? "No app chosen").foregroundStyle(bundleID == nil ? .secondary : .primary)
            HStack {
                Button("Choose App…") { choose() }
                Menu("Running") {
                    ForEach(Self.runningApps, id: \.1) { name, id in
                        Button(name) { onPick(.openApp(bundleID: id, display: display)) }
                    }
                }
                .fixedSize()
            }
            if let id = bundleID, !displays.isEmpty {
                Picker("Display", selection: Binding(
                    get: { display ?? "" },
                    set: { onPick(.openApp(bundleID: id, display: $0.isEmpty ? nil : $0)) })) {
                    Text("Any display").tag("")
                    ForEach(Array(displays.enumerated()), id: \.offset) { _, d in Text(d.0).tag(d.1) }
                }
            }
        }
    }

    private var appName: String? {
        guard let id = bundleID else { return nil }
        return Self.name(for: id) ?? id
    }

    /// The app's name as Finder shows it, if it is installed.
    static func name(for bundleID: String) -> String? {
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) else { return nil }
        let name = FileManager.default.displayName(atPath: url.path)
        return name.hasSuffix(".app") ? String(name.dropLast(4)) : name
    }

    /// Regular apps that run now, as (shown name, bundle ID), sorted by name.
    static var runningApps: [(String, String)] {
        var seen = Set<String>()
        return NSWorkspace.shared.runningApplications
            .filter { $0.activationPolicy == .regular }
            .compactMap { app in
                guard let id = app.bundleIdentifier, seen.insert(id).inserted else { return nil }
                return (app.localizedName ?? id, id)
            }
            .sorted { $0.0.localizedCaseInsensitiveCompare($1.0) == .orderedAscending }
    }

    private func choose() {
        guard let id = Self.chooseBundleID() else { return }
        onPick(.openApp(bundleID: id, display: display))
    }

    /// Asks for an app in Finder; its bundle ID, or nil if cancelled.
    static func chooseBundleID() -> String? {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.application]
        panel.directoryURL = URL(fileURLWithPath: "/Applications")
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        guard panel.runModal() == .OK, let url = panel.url else { return nil }
        return Bundle(url: url)?.bundleIdentifier
    }
}

/// Keyboard shortcut "Send to": the frontmost app, or an app DeckHost opens or brings to the
/// front first (config.md "Keyboard shortcut"). Only the bundle ID is saved.
private struct ShortcutTargetField: View {
    let shortcut: DeckCore.KeyboardShortcut?
    let onChange: (DeckCore.KeyboardShortcut) -> Void

    var body: some View {
        HStack {
            Text("Send to").foregroundStyle(.secondary)
            Menu(targetName) {
                Button("Frontmost App") { set(nil) }
                Divider()
                Button("Choose App…") { if let id = AppField.chooseBundleID() { set(id) } }
                Menu("Running") {
                    ForEach(AppField.runningApps, id: \.1) { name, id in
                        Button(name) { set(id) }
                    }
                }
            }
            .fixedSize()
        }
        // A target needs a recorded shortcut first.
        .disabled(shortcut == nil)
        if shortcut?.bundleID != nil {
            note("Opens the app or brings it to the front, then presses the keys.")
        }
    }

    private var targetName: String {
        guard let id = shortcut?.bundleID else { return "Frontmost App" }
        return AppField.name(for: id) ?? id
    }

    private func set(_ bundleID: String?) {
        guard var s = shortcut else { return }
        s.bundleID = bundleID
        onChange(s)
    }

    private func note(_ text: String) -> some View {
        Text(text).font(.caption).foregroundStyle(.secondary)
    }
}

/// Records a keyboard shortcut: click, then press the keys. Escape cancels. Only key codes and
/// modifiers are recorded; the target app is set in "Send to" (config.md "Keyboard shortcut").
private struct ShortcutRecorder: View {
    let shortcut: DeckCore.KeyboardShortcut?
    let onRecord: (DeckCore.KeyboardShortcut) -> Void
    @State private var recording = false
    @State private var monitor: Any?

    var body: some View {
        Button {
            recording ? stop() : start()
        } label: {
            HStack {
                Text(shortcut.map(ShortcutText.text) ?? "None").font(.title3.monospaced())
                Spacer()
                Text(recording ? "Press the keys…" : "Record").foregroundStyle(.secondary)
            }
            .padding(8)
            .background(RoundedRectangle(cornerRadius: 7).strokeBorder(recording ? Color.accentColor : .secondary,
                                                                     lineWidth: recording ? 2 : 1))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onDisappear(perform: stop)
    }

    private func start() {
        recording = true
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            defer { stop() }
            if event.keyCode == 53 { return nil }   // kVK_Escape: cancel
            var mods = Set<DeckCore.KeyboardShortcut.Modifier>()
            let flags = event.modifierFlags
            if flags.contains(.command) { mods.insert(.command) }
            if flags.contains(.option) { mods.insert(.option) }
            if flags.contains(.control) { mods.insert(.control) }
            if flags.contains(.shift) { mods.insert(.shift) }
            if flags.contains(.function), !ShortcutText.isFunctionRowOrArrow(Int(event.keyCode)) {
                mods.insert(.function)
            }
            onRecord(DeckCore.KeyboardShortcut(keyCode: Int(event.keyCode), modifiers: mods))
            return nil
        }
    }

    private func stop() {
        recording = false
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
    }
}

/// How a shortcut is shown: ⌃⌥⇧⌘ then the key, as in macOS menus.
enum ShortcutText {
    static func text(_ s: DeckCore.KeyboardShortcut) -> String {
        var t = ""
        if s.modifiers.contains(.function) { t += "fn " }
        if s.modifiers.contains(.control) { t += "⌃" }
        if s.modifiers.contains(.option) { t += "⌥" }
        if s.modifiers.contains(.shift) { t += "⇧" }
        if s.modifiers.contains(.command) { t += "⌘" }
        return t + key(s.keyCode)
    }

    /// Arrows and F-keys carry the fn flag by themselves on macOS; it is not a modifier the user pressed.
    static func isFunctionRowOrArrow(_ code: Int) -> Bool {
        (123...126).contains(code) || fKeys[code] != nil || [115, 116, 119, 121, 117].contains(code)
    }

    // US ANSI layout key codes (kVK_*).
    private static let names: [Int: String] = [
        0: "A", 11: "B", 8: "C", 2: "D", 14: "E", 3: "F", 5: "G", 4: "H", 34: "I", 38: "J", 40: "K",
        37: "L", 46: "M", 45: "N", 31: "O", 35: "P", 12: "Q", 15: "R", 1: "S", 17: "T", 32: "U",
        9: "V", 13: "W", 7: "X", 16: "Y", 6: "Z",
        29: "0", 18: "1", 19: "2", 20: "3", 21: "4", 23: "5", 22: "6", 26: "7", 28: "8", 25: "9",
        49: "Space", 36: "↩", 48: "⇥", 51: "⌫", 117: "⌦", 53: "⎋",
        123: "←", 124: "→", 125: "↓", 126: "↑", 115: "↖", 119: "↘", 116: "⇞", 121: "⇟",
        27: "-", 24: "=", 33: "[", 30: "]", 41: ";", 39: "'", 43: ",", 47: ".", 44: "/", 42: "\\", 50: "`",
    ]
    private static let fKeys: [Int: String] = [
        122: "F1", 120: "F2", 99: "F3", 118: "F4", 96: "F5", 97: "F6", 98: "F7", 100: "F8",
        101: "F9", 109: "F10", 103: "F11", 111: "F12",
    ]

    static func key(_ code: Int) -> String {
        names[code] ?? fKeys[code] ?? "Key \(code)"
    }
}

/// Folder and terminal app of a `claude.newSession` key (security.md 5.18). The folder is chosen
/// here on the Mac, never on the iPad (K2); it is written with `~` for the home folder.
struct ClaudeSessionFields: View {
    let action: Action?
    let save: (Action) -> Void

    private var folder: String? {
        if case .claudeNewSession(let f, _)? = action { return f }
        return nil
    }

    private var terminal: ClaudeTerminal {
        if case .claudeNewSession(_, let t)? = action { return t }
        return .terminal
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Label(folder ?? "~", systemImage: "folder")
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .help(folder ?? "Home folder")
                Spacer()
                Button("Choose…") { chooseFolder() }
            }
            Picker("Open in", selection: Binding(get: { terminal },
                                                 set: { save(.claudeNewSession(folder: folder, terminal: $0)) })) {
                ForEach(ClaudeTerminal.allCases, id: \.self) { Text($0.displayName).tag($0) }
            }
            Text("Starts claude-deck in this folder. Needs Allow Replies to Claude; confirm the channel "
                 + "prompt in the terminal.")
                .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        }
    }

    private func chooseFolder() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = false
        panel.prompt = "Choose"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        var path = url.path
        if path == home { path = "~" } else if path.hasPrefix(home + "/") { path = "~" + path.dropFirst(home.count) }
        guard ClaudeNewSession.isValidFolder(path) else {
            NSSound.beep()
            return
        }
        save(.claudeNewSession(folder: path == "~" ? nil : path, terminal: terminal))
    }
}
