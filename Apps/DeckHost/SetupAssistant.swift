import AppKit
import CoreServices
import DeckCore
import EventKit
import SwiftUI

/// "Set Up deckOS": the first-run window (docs/setup-and-testing.md 1.2). It opens by itself on the
/// first launch with no paired device, and from "Setup Assistant…" in the menu. Steps: permissions
/// with live state (security.md 10), Claude Code (security.md 5.2: the change to
/// `~/.claude/settings.json` is shown as a diff and written only when the user presses the button,
/// with a backup first), pairing QR (security.md 4.2), and Open at Login. Nothing here is reachable
/// from the iPad (K1).
final class SetupWindow: NSObject, NSWindowDelegate {
    static let shared = SetupWindow()
    /// Set when the window first opens, so it does not open by itself again.
    static let shownKey = "setupAssistantShown"

    private var window: NSWindow?
    private let state = SetupState()
    private weak var controller: HostController?

    /// First launch: nothing paired and the window never shown.
    static func shouldOpenAtLaunch(devices: [PairedDevice]) -> Bool {
        devices.isEmpty && !UserDefaults.standard.bool(forKey: shownKey)
    }

    func show(controller: HostController, step: SetupStep? = nil) {
        UserDefaults.standard.set(true, forKey: Self.shownKey)
        self.controller = controller
        // From a Settings "Set Up…" button: that step alone, with Done instead of Continue, so
        // the window does not walk on into pairing (Efe 2026-12-12: it showed the QR).
        state.single = step != nil
        if let step { state.step = step }
        if window == nil {
            let view = SetupView(controller: controller, state: state) { [weak self] in self?.window?.close() }
            let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 640, height: 700),
                                  styleMask: [.titled, .closable, .miniaturizable, .resizable],
                                  backing: .buffered, defer: false)
            window.title = "Set Up deckOS"
            // Resizable from the corners; the view sets the smallest size (`SetupView.minSize`).
            let host = NSHostingView(rootView: view)
            host.sizingOptions = [.minSize]
            window.contentView = host
            window.contentMinSize = SetupView.minSize
            window.isReleasedWhenClosed = false
            window.delegate = self
            window.center()
            self.window = window
        }
        state.start()
        NSApp.activate(ignoringOtherApps: true)
        window?.makeKeyAndOrderFront(nil)
    }

    func windowWillClose(_ notification: Notification) {
        state.stop()
        // A QR this window opened is not left valid behind it (security.md 4.2); one from the
        // "Pair Device" window stays.
        if state.startedPairing, let controller, controller.pending == nil, controller.invite != nil {
            controller.stopPairing()
        }
        state.startedPairing = false
    }
}

enum SetupStep: Int, CaseIterable {
    case welcome, permissions, claude, codex, antigravity, pair, finish

    var title: String {
        switch self {
        case .welcome: return "Welcome"
        case .permissions: return "Permissions"
        case .claude: return "Claude Code"
        case .codex: return "Codex"
        case .antigravity: return "Antigravity"
        case .pair: return "Pair iPad"
        case .finish: return "Finish"
        }
    }
}

/// Live state for the window: permissions polled every second while it is open, and the Claude
/// Code check.
@Observable
final class SetupState {
    var step = SetupStep.welcome {
        didSet { if step == .permissions { refresh() } }
    }
    /// Opened for one step only (`SetupWindow.show(step:)`).
    var single = false
    var accessibility = false
    var automation = AutomationState.unknown
    var calendar = EKAuthorizationStatus.notDetermined
    var claude = ClaudeSetup.Check()
    /// What the last Claude Code write did, or why it failed.
    var claudeResult: String?
    var claudeFailed = false
    var codex = CodexSetup.Check()
    var codexResult: String?
    var codexFailed = false
    var antigravity = AntigravitySetup.Check()
    var antigravityResult: String?
    var antigravityFailed = false
    /// "Open at Login" choice, applied by Done (it restarts DeckHost once, LoginItem.set).
    var openAtLogin = true
    /// The pairing code shown in the Pair step was opened by this window.
    var startedPairing = false
    /// An Automation prompt is waiting for the user: no polling behind it.
    private var askingAutomation = false

    enum AutomationState: Equatable { case unknown, granted, notAsked, denied }

    private var timer: Timer?
    private let queue = DispatchQueue(label: "com.efegunay.deckos.host.setup", qos: .userInitiated)
    private let eventStore = EKEventStore()

    func start() {
        guard timer == nil else { return }
        refresh()
        refreshClaude()
        refreshCodex()
        refreshAntigravity()
        let t = Timer(timeInterval: 1, repeats: true) { [weak self] _ in self?.refresh() }
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    func stop() {
        timer?.invalidate()
        timer = nil
    }

    /// Only changed values are assigned, so the window is not redrawn every second.
    /// Only the Permissions step shows them: nothing is checked on the other steps.
    func refresh() {
        guard step == .permissions else { return }
        let trusted = AXIsProcessTrusted()
        if trusted != accessibility { accessibility = trusted }
        let status = EKEventStore.authorizationStatus(for: .event)
        if status != calendar { calendar = status }
        guard !askingAutomation else { return }
        queue.async { [weak self] in
            let state = Self.automationState(ask: false)
            DispatchQueue.main.async { if self?.automation != state { self?.automation = state } }
        }
    }

    func refreshClaude() {
        queue.async { [weak self] in
            let check = ClaudeSetup.check()
            DispatchQueue.main.async { self?.claude = check }
        }
    }

    func refreshCodex() {
        queue.async { [weak self] in
            let check = CodexSetup.check()
            DispatchQueue.main.async { self?.codex = check }
        }
    }

    func refreshAntigravity() {
        queue.async { [weak self] in
            let check = AntigravitySetup.check()
            DispatchQueue.main.async { self?.antigravity = check }
        }
    }

    // MARK: Permissions (security.md 10)

    func requestAccessibility() {
        Permissions.requestAccessibility()
        Permissions.openSettings(.accessibility)
    }

    /// Asks macOS for Automation of loginwindow (Log Out, Restart, Shut Down). The call waits
    /// for the user's answer, so it runs off the main queue. Denied once, only Settings can change it.
    func requestAutomation() {
        if automation == .denied { return Permissions.openSettings(.automation) }
        guard !askingAutomation else { return }
        askingAutomation = true
        queue.async { [weak self] in
            let state = Self.automationState(ask: true)
            DispatchQueue.main.async {
                self?.askingAutomation = false
                self?.automation = state
            }
        }
    }

    func requestCalendar() {
        guard calendar == .notDetermined else { return Self.openCalendarSettings() }
        eventStore.requestFullAccessToEvents { [weak self] _, _ in
            DispatchQueue.main.async { self?.refresh() }
        }
    }

    static func openCalendarSettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Calendars") {
            NSWorkspace.shared.open(url)
        }
    }

    /// loginwindow is always running, so the answer is never "app not found".
    private static func automationState(ask: Bool) -> AutomationState {
        let target = NSAppleEventDescriptor(bundleIdentifier: "com.apple.loginwindow")
        guard let desc = target.aeDesc else { return .unknown }
        let status = AEDeterminePermissionToAutomateTarget(desc, typeWildCard, typeWildCard, ask)
        switch status {
        case 0: return .granted  // noErr
        case -1744: return .notAsked  // errAEEventWouldRequireUserConsent
        case -1743: return .denied  // errAEEventNotPermitted
        default: return .unknown
        }
    }

    // MARK: Claude Code (security.md 5.2)

    func applyClaude() {
        guard let plan = claude.plan else { return }
        queue.async { [weak self] in
            let result: (String, Bool)
            do {
                let backup = try ClaudeSetup.apply(plan)
                result = (backup.map { "Done. Backup: \($0). Start Claude Code again to use it." }
                          ?? "Done. Start Claude Code again to use it.", false)
            } catch {
                result = (ClaudeSetup.describe(error), true)
            }
            let check = ClaudeSetup.check()
            DispatchQueue.main.async {
                self?.claudeResult = result.0
                self?.claudeFailed = result.1
                self?.claude = check
            }
        }
    }
}

extension SetupState {
    // MARK: Codex (security.md 5.15)

    func applyCodex(onApplied: (() -> Void)? = nil) {
        guard let plan = codex.plan else { return }
        queue.async { [weak self] in
            let result: (String, Bool)
            var succeeded = false
            do {
                let backup = try CodexSetup.apply(plan)
                let trust = "In Codex, type /hooks and trust the deckOS hooks; Codex skips them until then."
                result = (backup.map { "Done. Backup: \($0). \(trust)" } ?? "Done. \(trust)", false)
                succeeded = true
            } catch {
                result = (CodexSetup.describe(error), true)
            }
            let check = CodexSetup.check()
            DispatchQueue.main.async {
                self?.codexResult = result.0
                self?.codexFailed = result.1
                self?.codex = check
                if succeeded { onApplied?() }
            }
        }
    }

    // MARK: Antigravity (security.md 5.21)

    func applyAntigravity(onApplied: (() -> Void)? = nil) {
        guard let plan = antigravity.plan else { return }
        queue.async { [weak self] in
            let result: (String, Bool)
            var succeeded = false
            do {
                let backup = try AntigravitySetup.apply(plan)
                let note = "Sessions and tokens appear on the Antigravity page from the next turn."
                result = (backup.map { "Done. Backup: \($0). \(note)" } ?? "Done. \(note)", false)
                succeeded = true
            } catch {
                result = (AntigravitySetup.describe(error), true)
            }
            let check = AntigravitySetup.check()
            DispatchQueue.main.async {
                self?.antigravityResult = result.0
                self?.antigravityFailed = result.1
                self?.antigravity = check
                if succeeded { onApplied?() }
            }
        }
    }
}

/// The Claude Code part: reads `~/.claude/settings.json`, plans the merge (DeckCore
/// `ClaudeSettings`, the same rules as scripts/claude-settings.py) and writes it on request.
enum ClaudeSetup {
    struct Check: Equatable {
        var plan: ClaudeSettings.Plan?
        var error: String?
        /// The bridge and hook scripts exist with this build's text.
        var scriptsCurrent = false
        /// `~/.claude` exists (Claude Code has run on this Mac).
        var claudeFound = false
        /// The plan as a diff, made once per check (not on every redraw).
        var diff: [ClaudeSettings.DiffLine] = []
        var checked = false

        var isSetUp: Bool { error == nil && plan?.unchanged == true && scriptsCurrent }
    }

    enum SetupError: Error {
        case changed, notAFile, notText, writeFailed(Int32)
    }

    static var settingsURL: URL {
        FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".claude/settings.json")
    }

    static func check() -> Check {
        var check = Check(checked: true)
        var isDir: ObjCBool = false
        check.claudeFound = FileManager.default.fileExists(
            atPath: settingsURL.deletingLastPathComponent().path, isDirectory: &isDir) && isDir.boolValue
        check.scriptsCurrent = scriptsCurrent()
        do {
            let plan = try ClaudeSettings.plan(current: try readSettings(), bridge: "{\n" + ClaudeBridge.settings + "\n}")
            check.plan = plan
            if !plan.unchanged { check.diff = ClaudeSettings.diff(plan.oldText, plan.newText) }
        } catch {
            check.error = describe(error)
        }
        return check
    }

    private static func scriptsCurrent() -> Bool {
        [(ClaudeBridge.scriptURL, ClaudeBridge.script), (ClaudeBridge.hookScriptURL, ClaudeBridge.hookScript),
         (ClaudeBridge.permissionScriptURL, ClaudePermission.hookScript)].allSatisfy { url, text in
            (try? Data(contentsOf: url)) == Data(text.utf8)
                && FileManager.default.isExecutableFile(atPath: url.path)
        }
    }

    /// The file's text, or nil when there is none. Larger than `ClaudeSettings.maxBytes`, not a
    /// regular file or not UTF-8: refused, nothing is written.
    static func readSettings() throws -> String? {
        let url = settingsURL.resolvingSymlinksInPath()
        let fm = FileManager.default
        guard fm.fileExists(atPath: settingsURL.path) else {
            // A symlink whose target is missing: refused, so it is never replaced by a plain file.
            if (try? fm.destinationOfSymbolicLink(atPath: settingsURL.path)) != nil { throw SetupError.notAFile }
            return nil
        }
        let attributes = try fm.attributesOfItem(atPath: url.path)
        guard attributes[.type] as? FileAttributeType == .typeRegular else { throw SetupError.notAFile }
        if let size = attributes[.size] as? NSNumber, size.intValue > ClaudeSettings.maxBytes {
            throw ClaudeSettings.MergeError.tooLarge
        }
        guard let text = String(data: try Data(contentsOf: url), encoding: .utf8) else { throw SetupError.notText }
        return text
    }

    /// Writes the scripts, then the planned settings (claude-settings.py does the same): only if
    /// the file still has the text the user saw, a 0600 backup first (never over an older one),
    /// the file's mode kept, a symlinked file kept a symlink. Returns the backup path, if any.
    static func apply(_ plan: ClaudeSettings.Plan) throws -> String? {
        let current = try readSettings()
        guard (current ?? "") == plan.oldText else { throw SetupError.changed }
        _ = try ClaudeBridge.install()
        if plan.unchanged { return nil }
        let fm = FileManager.default
        let real = settingsURL.resolvingSymlinksInPath()
        let folder = real.deletingLastPathComponent()
        try fm.createDirectory(at: folder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        var mode = 0o600
        var backup: String?
        if current != nil {
            mode = (try fm.attributesOfItem(atPath: real.path)[.posixPermissions] as? NSNumber)?.intValue ?? 0o600
            let base = ClaudeSettings.backupName(settingsURL.path, date: Date())
            var name = base, n = 1
            while fm.fileExists(atPath: name) {
                n += 1
                name = "\(base)-\(n)"
            }
            try fm.copyItem(atPath: real.path, toPath: name)
            try fm.setAttributes([.posixPermissions: 0o600], ofItemAtPath: name)
            backup = name
        }
        let tmp = folder.appendingPathComponent(".settings-deckos-\(UUID().uuidString)")
        // Created 0600 (like mkstemp), so the text is never readable by others, then given the mode.
        let fd = open(tmp.path, O_CREAT | O_EXCL | O_WRONLY, 0o600)
        guard fd >= 0 else { throw SetupError.writeFailed(errno) }
        let bytes = Array(plan.newText.utf8)
        let written = bytes.withUnsafeBytes { write(fd, $0.baseAddress, $0.count) }
        let failed = written != bytes.count || fchmod(fd, mode_t(mode & 0o777)) != 0 || fsync(fd) != 0
        let code = errno
        close(fd)
        if failed {
            try? fm.removeItem(at: tmp)
            throw SetupError.writeFailed(code == 0 ? EIO : code)
        }
        // Checked again right before the swap: a save during the script install or the backup
        // is never overwritten (security.md 5.2).
        let now: String?
        do { now = try readSettings() } catch {
            try? fm.removeItem(at: tmp)
            throw error
        }
        guard (now ?? "") == plan.oldText else {
            try? fm.removeItem(at: tmp)
            throw SetupError.changed
        }
        guard rename(tmp.path, real.path) == 0 else {
            let code = errno
            try? fm.removeItem(at: tmp)
            throw SetupError.writeFailed(code)
        }
        return backup
    }

    static func describe(_ error: Error) -> String {
        switch error {
        case ClaudeSettings.MergeError.badJSON: return "~/.claude/settings.json is not valid JSON; fix it first."
        case ClaudeSettings.MergeError.notAnObject: return "~/.claude/settings.json is not a JSON object."
        case ClaudeSettings.MergeError.tooLarge: return "~/.claude/settings.json is larger than 1 MB."
        case ClaudeSettings.MergeError.badBridge: return "Could not prepare the deckOS settings."
        case SetupError.changed: return "settings.json changed since it was shown; check the new change."
        case SetupError.notAFile: return "~/.claude/settings.json is not a regular file."
        case SetupError.notText: return "~/.claude/settings.json is not UTF-8 text."
        case SetupError.writeFailed(let code): return "Could not write settings.json: \(String(cString: strerror(code)))"
        default: return "Could not set up Claude Code: \(error.localizedDescription)"
        }
    }
}

// MARK: - Views

struct SetupView: View {
    let controller: HostController
    @Bindable var state: SetupState
    let close: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            if !state.single {
                stepBar.padding(.vertical, 12)
                Divider()
            }
            Group {
                switch state.step {
                case .welcome: welcome
                case .permissions: permissions
                case .claude: claude
                case .codex: codex
                case .antigravity: antigravity
                case .pair: pair
                case .finish: finish
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .padding(24)
            Divider()
            buttons.padding(16)
        }
        .frame(minWidth: Self.minSize.width, maxWidth: .infinity,
               minHeight: Self.minSize.height, maxHeight: .infinity)
    }

    /// The size the steps were laid out for; the window only grows from here.
    static let minSize = CGSize(width: 640, height: 700)

    private var stepBar: some View {
        HStack(spacing: 12) {
            ForEach(SetupStep.allCases, id: \.self) { step in
                Button {
                    state.step = step
                } label: {
                    HStack(spacing: 5) {
                        Image(systemName: step.rawValue < state.step.rawValue ? "checkmark.circle.fill"
                              : (step == state.step ? "circle.inset.filled" : "circle"))
                            .foregroundStyle(step.rawValue <= state.step.rawValue ? Color.accentColor : .secondary)
                            .accessibilityHidden(true)
                        Text(step.title)
                            .foregroundStyle(step == state.step ? .primary : .secondary)
                    }
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(step == state.step ? .isSelected : [])
                .accessibilityValue(step.rawValue < state.step.rawValue ? "Done" : "")
            }
        }
        .font(.subheadline)
    }

    private var buttons: some View {
        HStack {
            if state.step != .welcome, !state.single {
                Button("Back") { move(-1) }
            }
            Spacer()
            if state.single {
                Button("Done") { close() }.keyboardShortcut(.defaultAction)
            } else if state.step == .finish {
                Button("Done") { finishSetup() }.keyboardShortcut(.defaultAction)
            } else {
                Button(state.step == .welcome ? "Get Started" : "Continue") { move(1) }
                    .keyboardShortcut(.defaultAction)
            }
        }
    }

    /// Next or previous step. Pairing is passed over when a device is already paired; it stays
    /// one click away in the step bar.
    private func move(_ by: Int) {
        guard var next = SetupStep(rawValue: state.step.rawValue + by) else { return }
        if next == .pair, !controller.devices.isEmpty, let over = SetupStep(rawValue: next.rawValue + by) {
            next = over
        }
        state.step = next
    }

    private func finishSetup() {
        let wanted = state.openAtLogin
        close()
        // Changing it restarts DeckHost once (LoginItem.set), so it is the last thing done.
        if controller.loginItem != .notInstalled, wanted != (controller.loginItem == .on) {
            controller.setLoginItem(wanted)
        }
    }

    // MARK: Steps

    private var welcome: some View {
        VStack(alignment: .leading, spacing: 14) {
            Image(systemName: "square.grid.3x3.fill")
                .font(.system(size: 44))
                .foregroundStyle(Color.accentColor)
                .accessibilityHidden(true)
            Text("Welcome to deckOS").font(.largeTitle.weight(.semibold))
            Text("deckOS turns your iPad into a control deck for this Mac. This short setup gives deckOS "
                 + "the permissions it needs, connects Claude Code and Codex and pairs your iPad.")
                .fixedSize(horizontal: false, vertical: true)
            Text("Every step can be skipped and done later from deckOS Settings "
                 + "(General → Setup Assistant).")
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private var permissions: some View {
        VStack(alignment: .leading, spacing: 14) {
            header("Permissions", "macOS asks you for each one. deckOS works without them, but some keys do not.")
            SetupRow(symbol: "hand.raised.fill", tint: .blue, title: "Accessibility",
                     detail: "Keyboard shortcuts, media keys, screen lock and moving windows.",
                     status: state.accessibility ? .done : .todo) {
                if !state.accessibility { Button("Allow…") { state.requestAccessibility() } }
            }
            SetupRow(symbol: "gearshape.2.fill", tint: .orange, title: "Automation",
                     detail: automationDetail, status: automationStatus) {
                switch state.automation {
                case .granted, .unknown: EmptyView()
                case .notAsked: Button("Allow…") { state.requestAutomation() }
                case .denied: Button("Open Settings…") { state.requestAutomation() }
                }
            }
            SetupRow(symbol: "calendar", tint: .red, title: "Calendars (optional)",
                     detail: "Your next events on the iPad's calendar tile. deckOS only reads them.",
                     status: calendarStatus) {
                switch state.calendar {
                case .fullAccess: EmptyView()
                case .notDetermined: Button("Allow…") { state.requestCalendar() }
                default: Button("Open Settings…") { state.requestCalendar() }
                }
            }
        }
    }

    private var automationDetail: String {
        switch state.automation {
        case .denied: return "Log Out, Restart and Shut Down keys. Turned off: allow DeckHost in "
            + "System Settings → Privacy & Security → Automation."
        case .unknown: return "Log Out, Restart and Shut Down keys. macOS asks on first use."
        default: return "Log Out, Restart and Shut Down keys. Music and Spotify ask on first use."
        }
    }

    private var automationStatus: SetupStatus {
        switch state.automation {
        case .granted: return .done
        case .denied: return .warning
        case .notAsked: return .todo
        case .unknown: return .unknown
        }
    }

    private var calendarStatus: SetupStatus {
        switch state.calendar {
        case .fullAccess: return .done
        case .notDetermined: return .todo
        default: return .warning
        }
    }

    private var claude: some View {
        VStack(alignment: .leading, spacing: 12) {
            header("Claude Code", "Usage limits, token counts and the session list on the iPad come from "
                   + "Claude Code's status line and hooks.")
            claudeStatus
            if let plan = state.claude.plan, !plan.unchanged {
                Text("deckOS adds these lines to ~/.claude/settings.json. Your own settings stay; a backup is "
                     + "made first.")
                    .font(.callout)
                    .fixedSize(horizontal: false, vertical: true)
                ForEach(plan.notes, id: \.self) { note in
                    Label(note, systemImage: "info.circle").font(.caption).foregroundStyle(.secondary)
                }
                DiffView(lines: state.claude.diff)
            }
            HStack {
                if state.claude.plan != nil, !state.claude.isSetUp {
                    Button(state.claude.plan?.unchanged == true ? "Install Scripts" : "Add to settings.json") {
                        state.applyClaude()
                    }
                    .buttonStyle(.borderedProminent)
                }
                Button("Check Again") {
                    state.claudeResult = nil
                    state.refreshClaude()
                }
                Spacer()
                Button("Copy Settings Instead") {
                    controller.installClaudeBridge()
                    state.claudeResult = controller.claudeBridgeNote
                    state.claudeFailed = false
                    state.refreshClaude()
                }
                .help("Writes the scripts and copies the settings, to add them to settings.json yourself.")
            }
            if let result = state.claudeResult {
                Text(result)
                    .font(.caption)
                    .foregroundStyle(state.claudeFailed ? Color.red : Color.secondary)
                    .textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private var codex: some View {
        VStack(alignment: .leading, spacing: 12) {
            header("Codex", "Sessions and tokens on the Codex page come from Codex hooks. Usage limits come "
                   + "from the Codex CLI itself and need no setup.")
            codexStatus
            if let plan = state.codex.plan, !plan.unchanged {
                Text("deckOS adds these hooks to ~/.codex/hooks.json. Your own hooks stay; a backup is made "
                     + "first. The hook sends only the session, the folder name, the model and token counts.")
                    .font(.callout)
                    .fixedSize(horizontal: false, vertical: true)
                ForEach(plan.notes, id: \.self) { note in
                    Label(note, systemImage: "info.circle").font(.caption).foregroundStyle(.secondary)
                }
                DiffView(lines: state.codex.diff)
            }
            HStack {
                if state.codex.plan != nil, !state.codex.isSetUp {
                    Button(state.codex.plan?.unchanged == true ? "Install Script" : "Add to hooks.json") {
                        state.applyCodex { controller.ensureCodexPage() }
                    }
                    .buttonStyle(.borderedProminent)
                }
                if !controller.hasPage(CodexPage.pageID) {
                    Button("Add Codex Page") { controller.ensureCodexPage() }
                }
                Button("Check Again") {
                    state.codexResult = nil
                    state.refreshCodex()
                }
            }
            if let result = state.codexResult {
                Text(result)
                    .font(.caption)
                    .foregroundStyle(state.codexFailed ? Color.red : Color.secondary)
                    .textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    @ViewBuilder private var codexStatus: some View {
        let check = state.codex
        if !check.checked {
            SetupRow(symbol: "chevron.left.forwardslash.chevron.right", tint: .teal, title: "Checking…",
                     detail: nil, status: .unknown)
        } else if let error = check.error {
            SetupRow(symbol: "chevron.left.forwardslash.chevron.right", tint: .teal, title: "Cannot set up",
                     detail: error, status: .warning)
        } else if check.isSetUp {
            SetupRow(symbol: "chevron.left.forwardslash.chevron.right", tint: .teal, title: "Codex hooks are added",
                     detail: "If the Codex page stays empty, type /hooks in Codex and trust the deckOS hooks.",
                     status: .done)
        } else {
            SetupRow(symbol: "chevron.left.forwardslash.chevron.right", tint: .teal, title: "Not connected yet",
                     detail: check.codexFound ? nil : "Codex was not found. Install the Codex CLI or app first, "
                         + "or set it up now and it is used once Codex is installed.",
                     status: .todo)
        }
    }

    private var antigravity: some View {
        VStack(alignment: .leading, spacing: 12) {
            header("Antigravity", "Sessions and today's totals on the Antigravity page come from "
                   + "Antigravity hooks. Usage limits come from the agy CLI itself and need no setup.")
            antigravityStatus
            if let plan = state.antigravity.plan, !plan.unchanged {
                Text("deckOS adds a deckos hook group to ~/.gemini/config/hooks.json. Your own hooks stay; "
                     + "a backup is made first. The hook sends only the session, the workspace folder name, "
                     + "the model and token counts.")
                    .font(.callout)
                    .fixedSize(horizontal: false, vertical: true)
                ForEach(plan.notes, id: \.self) { note in
                    Label(note, systemImage: "info.circle").font(.caption).foregroundStyle(.secondary)
                }
                DiffView(lines: state.antigravity.diff)
            }
            HStack {
                if state.antigravity.plan != nil, !state.antigravity.isSetUp {
                    Button(state.antigravity.plan?.unchanged == true ? "Install Script" : "Add to hooks.json") {
                        state.applyAntigravity { controller.ensureAntigravityPage() }
                    }
                    .buttonStyle(.borderedProminent)
                }
                if !controller.hasPage(AntigravityPage.pageID) {
                    Button("Add Antigravity Page") { controller.ensureAntigravityPage() }
                }
                Button("Check Again") {
                    state.antigravityResult = nil
                    state.refreshAntigravity()
                }
            }
            if let result = state.antigravityResult {
                Text(result)
                    .font(.caption)
                    .foregroundStyle(state.antigravityFailed ? Color.red : Color.secondary)
                    .textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    @ViewBuilder private var antigravityStatus: some View {
        let check = state.antigravity
        if !check.checked {
            SetupRow(symbol: "atom", tint: .indigo, title: "Checking…", detail: nil, status: .unknown)
        } else if let error = check.error {
            SetupRow(symbol: "atom", tint: .indigo, title: "Cannot set up", detail: error, status: .warning)
        } else if check.isSetUp {
            SetupRow(symbol: "atom", tint: .indigo, title: "Antigravity hooks are added",
                     detail: "Sessions started from now on show on the iPad.", status: .done)
        } else {
            SetupRow(symbol: "atom", tint: .indigo, title: "Not connected yet",
                     detail: check.antigravityFound ? nil : "Antigravity was not found. Install Antigravity "
                         + "first, or set it up now and it is used once Antigravity is installed.",
                     status: .todo)
        }
    }

    @ViewBuilder private var claudeStatus: some View {
        let check = state.claude
        if !check.checked {
            SetupRow(symbol: "terminal.fill", tint: .gray, title: "Checking…", detail: nil, status: .unknown)
        } else if let error = check.error {
            SetupRow(symbol: "terminal.fill", tint: .gray, title: "Cannot set up", detail: error, status: .warning)
        } else if check.isSetUp {
            SetupRow(symbol: "terminal.fill", tint: .gray, title: "Claude Code is connected",
                     detail: "Sessions started from now on show on the iPad.", status: .done)
        } else {
            SetupRow(symbol: "terminal.fill", tint: .gray, title: "Not connected yet",
                     detail: check.claudeFound ? nil : "~/.claude was not found. Install Claude Code first, "
                         + "or set it up now and it is used once Claude Code is installed.",
                     status: .todo)
        }
    }

    private var pair: some View {
        VStack(alignment: .leading, spacing: 10) {
            header("Pair your iPad", "Open deckOS on the iPad: it starts with the camera. Scan this code.")
            PairingView(controller: controller)
                .frame(maxWidth: .infinity)
                .onAppear {
                    if controller.invite == nil, controller.pending == nil {
                        controller.startPairing()
                        state.startedPairing = true
                    }
                }
        }
    }

    private var finish: some View {
        VStack(alignment: .leading, spacing: 14) {
            header("All set", "You can open this window again from deckOS Settings → General.")
            SetupRow(symbol: "power", tint: .green, title: "Open at Login",
                     detail: controller.loginItem == .notInstalled
                         ? "Only for the installed copy in Applications (scripts/setup.sh)."
                         : "deckOS starts at login and again after a crash. Applied when you press Done.",
                     status: nil) {
                Toggle("Open at Login", isOn: $state.openAtLogin)
                    .toggleStyle(.switch)
                    .labelsHidden()
                    .disabled(controller.loginItem == .notInstalled)
            }
            SetupRow(symbol: "ipad", tint: .blue, title: "Paired devices",
                     detail: controller.devices.isEmpty ? "None yet. Use Pair Device… in the menu at any time."
                         : controller.devices.map { $0.label(among: controller.devices) }.joined(separator: ", "),
                     status: controller.devices.isEmpty ? .todo : .done) { EmptyView() }
        }
        .onAppear {
            controller.updateLoginItem()
            state.openAtLogin = controller.loginItem != .off
        }
    }

    private func header(_ title: String, _ text: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).font(.title2.weight(.semibold))
            Text(text).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        }
    }
}

/// A step row: coloured symbol, title and detail, live status, and a button.
enum SetupStatus { case done, todo, warning, unknown }

struct SetupRow<Accessory: View>: View {
    let symbol: String
    let tint: Color
    let title: String
    let detail: String?
    let status: SetupStatus?
    let accessory: Accessory

    init(symbol: String, tint: Color, title: String, detail: String?, status: SetupStatus?,
         @ViewBuilder accessory: () -> Accessory) {
        self.symbol = symbol
        self.tint = tint
        self.title = title
        self.detail = detail
        self.status = status
        self.accessory = accessory()
    }

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: symbol)
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(.white)
                .frame(width: 30, height: 30)
                .background(Circle().fill(tint))
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.headline)
                if let detail {
                    Text(detail).font(.caption).foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            Spacer(minLength: 8)
            accessory
            if let status { statusIcon(status) }
        }
        .padding(10)
        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(.quinary))
    }

    @ViewBuilder private func statusIcon(_ status: SetupStatus) -> some View {
        switch status {
        case .done: Image(systemName: "checkmark.circle.fill").foregroundStyle(.green).accessibilityLabel("Done")
        case .todo: Image(systemName: "circle.dashed").foregroundStyle(.secondary).accessibilityLabel("Not done")
        case .warning: Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange)
            .accessibilityLabel("Needs attention")
        case .unknown: ProgressView().controlSize(.small)
        }
    }
}

extension SetupRow where Accessory == EmptyView {
    init(symbol: String, tint: Color, title: String, detail: String?, status: SetupStatus?) {
        self.init(symbol: symbol, tint: tint, title: title, detail: detail, status: status) { EmptyView() }
    }
}

/// The settings.json change, like a unified diff: removed lines red, added lines green.
private struct DiffView: View {
    let lines: [ClaudeSettings.DiffLine]

    var body: some View {
        ScrollView([.vertical, .horizontal]) {
            VStack(alignment: .leading, spacing: 0) {
                ForEach(Array(lines.enumerated()), id: \.offset) { _, line in
                    Text(prefix(line.kind) + line.text)
                        .foregroundStyle(color(line.kind))
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(background(line.kind))
                }
            }
            .font(.system(size: 11, design: .monospaced))
            .textSelection(.enabled)
            .padding(6)
        }
        .frame(maxHeight: .infinity)
        .background(RoundedRectangle(cornerRadius: 6).fill(Color(nsColor: .textBackgroundColor)))
        .overlay(RoundedRectangle(cornerRadius: 6).stroke(Color.secondary.opacity(0.3)))
    }

    private func prefix(_ kind: ClaudeSettings.DiffKind) -> String {
        switch kind {
        case .added: return "+ "
        case .removed: return "- "
        case .same: return "  "
        case .gap: return "  "
        }
    }

    private func color(_ kind: ClaudeSettings.DiffKind) -> Color {
        switch kind {
        case .added: return .green
        case .removed: return .red
        case .same: return .primary
        case .gap: return .secondary
        }
    }

    private func background(_ kind: ClaudeSettings.DiffKind) -> Color {
        switch kind {
        case .added: return .green.opacity(0.12)
        case .removed: return .red.opacity(0.12)
        default: return .clear
        }
    }
}
