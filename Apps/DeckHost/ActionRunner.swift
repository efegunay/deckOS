import AppKit
import ApplicationServices
import DeckCore
import Foundation
import os

/// Runs the actions this build supports: open or switch to an app, send a keyboard shortcut,
/// run an Apple Shortcut, system actions (Phase 3), Mixr keys, faders and rotaries through
/// Mixr's local API (Phase 4, protocol.md 9) and media keys (Phase 5). Page keys never get here:
/// DeckCore handles them per connection (protocol.md 7.3). Every target (bundle ID, key code,
/// shortcut name) comes from the Mac's config; the network only says "key down" (security.md
/// K1, K2, K3, section 5). Main queue only.
final class ActionRunner {
    static let supported: Set<Action.Kind> = Set<Action.Kind>([.openApp, .openURL, .keyboardShortcut,
                                                               .appleShortcut,
                                                               .system, .mediaKey,
                                                               // Sent by HostServer to a channel helper,
                                                               // never run here (security.md 5.16).
                                                               .claudeReply, .claudeTarget, .claudeCompose,
                                                               // Opens Terminal or iTerm (security.md 5.18).
                                                               .claudeNewSession])
        .union(HostCore.mixrActions)
        .union(HostCore.obsActions)
        .union(HostCore.outputActions)

    /// Mixr's API client; Mixr actions fail while it is nil or not connected.
    var mixr: MixrClient?
    /// OBS client; OBS actions fail while it is nil or not connected (security.md 5.12).
    var obs: OBSClient?
    /// Called after a Now Playing card button ran, so the card is read again soon (security.md 5.6).
    var onMediaCommand: (() -> Void)?
    /// Sends messages the FL Studio Mixer page made (security.md 5.13). HostServer sets it.
    var sendMessages: (([OutputMessage]) -> Bool)?
    /// Presses a meeting key in the call's app (`MeetingMonitor`, security.md 5.20).
    var meeting: ((MeetingKey, @escaping (Bool) -> Void) -> Void)?
    /// Runs `quit` when the app may be quit: Music and Spotify wait for Now Playing scripts in
    /// flight, which would relaunch them (security.md 5.6). Nil: quit at once.
    var beforeQuit: ((_ bundleID: String?, _ quit: @escaping () -> Void) -> Void)?
    /// Builds and sends the MIDI/OSC messages for an input on a control (security.md 5.13);
    /// false if they could not be sent. HostServer sets it: the values live in `HostCore.outputs`.
    var output: ((_ controlID: String, _ event: InputEvent) -> Bool)?
    /// Ends a held note on a control (key up, cancel, closed connection; K7).
    var releaseOutput: ((_ controlID: String) -> Void)?

    private let log = Logger(subsystem: "com.efegunay.deckos.host", category: "actions")
    /// Shortcuts, `pmset` and confirm prompts in flight (K8: one per control, at most 4).
    private var running = RunningActions()

    /// Runs the control's action. `completion(false)` reports `action_failed` to the remote;
    /// a press ignored because the same action still runs (K8), or cancelled on the Mac, calls
    /// nothing. `current` returns the control as the running config has it now (nil if it is
    /// gone or cannot run), so a reload while the prompt is open wins (protocol.md 6.4).
    func run(_ control: ControlConfig, current: @escaping (String) -> ControlConfig?,
             completion: @escaping (Bool) -> Void) {
        guard let action = control.action else { return completion(false) }
        guard control.confirmOnMac else { return perform(action, controlID: control.controlID, completion) }
        // "Confirm on Mac" (K8): the action runs only after "Run" on the Mac.
        guard running.begin(control.controlID) else { return }
        ConfirmPrompt.ask(title: Self.promptTitle(control.title, action)) { [weak self] ok in
            guard let self else { return }
            self.running.end(control.controlID)
            // "Cancel" is the user's choice, not a failure; a changed control does not run.
            guard ok, let now = current(control.controlID), now.action == action else { return }
            self.perform(action, controlID: control.controlID, completion)
        }
    }

    private func perform(_ action: Action, controlID: String, _ completion: @escaping (Bool) -> Void) {
        switch action {
        case .openApp(let bundleID, let display):
            openApp(bundleID, display: display, completion)
        case .keyboardShortcut(let shortcut):
            if let bundleID = shortcut.bundleID {
                sendShortcut(shortcut, to: bundleID, controlID: controlID, completion)
            } else {
                completion(Self.post(shortcut))
            }
        case .openURL(let text):
            // The address is from the Mac's config; the iPad only said "down" (security.md 5.19).
            guard let url = Action.openableURL(text) else { return completion(false) }
            completion(NSWorkspace.shared.open(url))
        case .mediaKey(let key):
            completion(Self.post(key))
        case .appleShortcut(let name):
            // argv, no shell; the name is from the Mac's config (security.md 5, K3).
            runProcess("/usr/bin/shortcuts", ["run", name], controlID: controlID, completion)
        case .system(let system):
            perform(system, controlID: controlID, completion)
        case .mixrAppVolume, .mixrAppMute, .mixrAppOutput, .mixrOutputVolume, .mixrOutputMute,
             .mixrInputMute:
            runMixr(action, event: .key(.down), completion)
        case .obs(let a):
            // Scene and input names come from the Mac's config; the iPad only said "down" (K3).
            guard let obs else { return completion(false) }
            obs.send(a, completion: completion)
        case .midi, .osc:
            // Channel, note, address and arguments come from the Mac's config (K3).
            completion(output?(controlID, .key(.down)) ?? false)
        case .claudeNewSession(let folder, let terminal):
            // Fixed command, folder from the Mac's config; DeckCore checked the device (5.18).
            ClaudeLauncher.launch(folder: folder, terminal: terminal, completion: completion)
        case .mixrInputTalk:
            // Held, not run once: HostServer opens the microphone while the key is pressed
            // (`updateTalk`). Here only report whether Mixr can do it.
            completion(mixr?.state.input?.canMute == true)
        default:
            completion(false)
        }
    }

    /// A held action ended: its key went up, was cancelled, or its control changed (K7).
    func release(controlID: String) {
        releaseOutput?(controlID)
    }

    /// A validated fader or rotary input on a control with a value-taking action
    /// (`Action.acceptsValue`). The value is a number checked by DeckCore and goes to Mixr's API
    /// as a number, never into a command (K3).
    ///
    /// A control that asks for "confirm on Mac" never gets here (no prompt per value, K8):
    /// DeckCore refuses it, and this checks again.
    func runInput(_ control: ControlConfig, event: InputEvent, completion: @escaping (Bool) -> Void) {
        guard let action = control.action, action.acceptsValue, !control.confirmOnMac else {
            return completion(false)
        }
        switch action {
        case .midi, .osc:
            completion(output?(control.controlID, event) ?? false)
        default:
            runMixr(action, event: event, completion)
        }
    }

    // MARK: Mixr (protocol.md 9)

    private func runMixr(_ action: Action, event: InputEvent, _ completion: @escaping (Bool) -> Void) {
        // A volume key without `step` does nothing (config.md); that is not a failure.
        switch (action, event) {
        case (.mixrAppVolume(_, nil), .key), (.mixrOutputVolume(nil), .key): return completion(true)
        default: break
        }
        guard let mixr, let request = mixr.state.request(for: action, event: event) else {
            return completion(false)
        }
        mixr.send(request, completion: completion)
    }

    // MARK: Apps

    /// Opens the app, or brings it to the front if it already runs. With `display` (config.md),
    /// its windows then move to that display; a display that is not connected (e.g. closed lid)
    /// is skipped and the app only opens.
    private func openApp(_ bundleID: String, display: String?, _ completion: @escaping (Bool) -> Void) {
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) else {
            return completion(false)
        }
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.activates = true
        NSWorkspace.shared.openApplication(at: url, configuration: configuration) { app, error in
            DispatchQueue.main.async { [weak self] in
                // Unhide a hidden app so "switch to" always shows it.
                _ = app?.unhide()
                completion(error == nil)
                guard let self, let app, let display else { return }
                let displays = DesktopMonitor.displays()
                guard let target = DisplayMatch.find(display, in: displays) else {
                    self.log.notice("display \(display, privacy: .public) not connected; opened in place")
                    return
                }
                self.moveWhenReady(pid: app.processIdentifier, to: target, displays: displays, attempts: 20)
            }
        }
    }

    /// A just-launched app needs a moment for its first window: try every 0.25 s, up to 5 s.
    /// The Accessibility calls run off the main queue (WindowMover); a busy mover counts as "not yet".
    private func moveWhenReady(pid: pid_t, to target: DisplayInfo, displays: [DisplayInfo], attempts: Int) {
        WindowMover.run(pid: pid, to: target, displays: displays) { [weak self] outcome in
            guard let self else { return }
            switch outcome {
            case .moved:
                return
            case .failed:
                return self.log.notice("could not move windows to \(target.name, privacy: .public)")
            case .noWindow, .busy:
                guard attempts > 0 else { return self.log.notice("no window to move after 5 s") }
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) { [weak self] in
                    self?.moveWhenReady(pid: pid, to: target, displays: displays, attempts: attempts - 1)
                }
            }
        }
    }

    // MARK: Dynamic pages (protocol.md 7.5, security.md 5.1)

    /// Runs a dynamic control's action. Every target comes from the host's own lists; the
    /// network only chose a slot (K1).
    func runDynamic(_ run: DynamicRun, completion: @escaping (Bool) -> Void) {
        switch run {
        case .output(let messages):
            completion(sendMessages?(messages) ?? false)
        case .finalCut(let key):
            guard let front = NSWorkspace.shared.frontmostApplication,
                  let bundleID = front.bundleIdentifier, FinalCut.bundleIDs.contains(bundleID)
            else { return completion(false) }
            completion(Self.post(key.shortcut, to: front.processIdentifier))
        case .meeting(let key):
            guard let meeting else { return completion(false) }
            meeting(key, completion)
        case .mixr(let action, let event):
            runMixr(action, event: event, completion)
        case .app(.activate(let app)):
            guard let running = Self.running(app) else { return completion(false) }
            _ = running.unhide()
            completion(running.activate())
        case .app(.moveWindows(let app, let display)):
            guard let running = Self.running(app) else { return completion(false) }
            // The display must still be connected.
            let displays = DesktopMonitor.displays()
            guard let target = displays.first(where: { $0.id == display.id }) else { return completion(false) }
            _ = running.unhide()
            // Off the main queue with a timeout: a hung app must not stall other keys (WindowMover).
            WindowMover.run(pid: app.pid, to: target, displays: displays) { outcome in
                _ = running.activate()
                completion(outcome == .moved)
            }
        case .app(.quit(let app)):
            // A normal quit: the app asks to save unsaved work. Never force (security.md 5.1).
            guard let running = Self.running(app), app.bundleID != "com.apple.finder" else { return completion(false) }
            quitWhenSafe(app.bundleID) { completion(running.terminate()) }
        case .app(.playPause(let playback)):
            // Fixed AppleScript text from DeckCore, argv, no shell (K3, K8).
            runProcess("/usr/bin/osascript", ["-e", playback.appleScriptSource],
                       controlID: "playPause.\(playback.bundleID)", completion)
        case .app(.media(let playback, let part)):
            // Now Playing card button: fixed text from DeckCore that does nothing if the app is
            // not running (security.md 5.6, K3).
            runProcess("/usr/bin/osascript", ["-e", playback.commandScript(part)],
                       controlID: "media.\(playback.bundleID).\(part.rawValue)") { [weak self] ok in
                self?.onMediaCommand?()
                completion(ok)
            }
        }
    }

    /// Quits through `beforeQuit`, so Music and Spotify are not relaunched (security.md 5.6).
    private func quitWhenSafe(_ bundleID: String?, _ quit: @escaping () -> Void) {
        if let beforeQuit { beforeQuit(bundleID, quit) } else { quit() }
    }

    /// The app if it still runs with the same pid and bundle ID (a pid may have been reused).
    private static func running(_ app: RunningApp) -> NSRunningApplication? {
        guard let running = NSRunningApplication(processIdentifier: app.pid), !running.isTerminated,
              running.bundleIdentifier == app.bundleID else { return nil }
        return running
    }

    // MARK: Keyboard (Accessibility, security.md 10)

    /// Longest wait for the target app to come to the front (config.md "Keyboard shortcut").
    private static let shortcutAppTimeout: TimeInterval = 3

    /// A shortcut with a target app (from the Mac's config, K2): if the app is not running it is
    /// only opened, no keys; if it runs it is brought to the front and, once frontmost, gets the
    /// keys. If it is not frontmost in time the keys are not sent, so they never reach another
    /// app (security.md 5). One at a time per control (K8).
    private func sendShortcut(_ shortcut: KeyboardShortcut, to bundleID: String, controlID: String,
                              _ completion: @escaping (Bool) -> Void) {
        // Without Accessibility the keys cannot be posted; do not open the app for nothing.
        guard AXIsProcessTrusted() else { return completion(false) }
        if let front = NSWorkspace.shared.frontmostApplication, front.bundleIdentifier == bundleID {
            return completion(Self.post(shortcut))
        }
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) else {
            return completion(false)
        }
        guard running.begin(controlID) else { return }
        let finish: (Bool) -> Void = { [weak self] ok in
            self?.running.end(controlID)
            completion(ok)
        }
        // An app that is not running yet opens its own window at launch, so the press only opens
        // it and sends no keys; otherwise a "new window" shortcut leaves two (config.md).
        // Still launching counts as not running: it is about to show that window too.
        let wasRunning = NSRunningApplication.runningApplications(withBundleIdentifier: bundleID)
            .contains { $0.isFinishedLaunching }
        // Counted from the press, launch included (config.md: at most 3 s).
        let deadline = Date().addingTimeInterval(Self.shortcutAppTimeout)
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.activates = true
        NSWorkspace.shared.openApplication(at: url, configuration: configuration) { app, error in
            DispatchQueue.main.async { [weak self] in
                guard let self, let app, error == nil else { return finish(false) }
                guard wasRunning else { return finish(true) }
                _ = app.unhide()
                self.postWhenFrontmost(shortcut, pid: app.processIdentifier, deadline: deadline, finish)
            }
        }
    }

    /// A meeting key without a button to press: DeckCore's fixed shortcut, sent to the call's app
    /// (or its browser) once it is in front (security.md 5.20).
    func sendMeetingShortcut(_ shortcut: KeyboardShortcut, done: @escaping () -> Void) {
        guard let bundleID = shortcut.bundleID else { return done() }
        sendShortcut(shortcut, to: bundleID, controlID: "meeting.\(shortcut.keyCode)") { _ in done() }
    }

    /// Checks every 50 ms; once the app is frontmost, waits 100 ms more so a just-opened app has
    /// its key window, checks again and posts.
    private func postWhenFrontmost(_ shortcut: KeyboardShortcut, pid: pid_t, deadline: Date,
                                   _ completion: @escaping (Bool) -> Void) {
        let isFront = { NSWorkspace.shared.frontmostApplication?.processIdentifier == pid }
        guard isFront() else {
            guard Date() < deadline else {
                log.notice("shortcut target app not frontmost in time; keys not sent")
                return completion(false)
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) { [weak self] in
                guard let self else { return completion(false) }
                self.postWhenFrontmost(shortcut, pid: pid, deadline: deadline, completion)
            }
            return
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) {
            guard isFront() else {
                return completion(false)
            }
            completion(Self.post(shortcut))
        }
    }

    /// Posts key down and key up with the modifiers. Needs the Accessibility permission.
    static func post(_ shortcut: KeyboardShortcut, to pid: pid_t? = nil) -> Bool {
        guard AXIsProcessTrusted(), (0...127).contains(shortcut.keyCode) else { return false }
        let source = CGEventSource(stateID: .hidSystemState)
        let key = CGKeyCode(shortcut.keyCode)
        guard let down = CGEvent(keyboardEventSource: source, virtualKey: key, keyDown: true),
              let up = CGEvent(keyboardEventSource: source, virtualKey: key, keyDown: false) else {
            return false
        }
        var flags = CGEventFlags()
        for modifier in shortcut.modifiers {
            switch modifier {
            case .command: flags.insert(.maskCommand)
            case .option: flags.insert(.maskAlternate)
            case .control: flags.insert(.maskControl)
            case .shift: flags.insert(.maskShift)
            case .function: flags.insert(.maskSecondaryFn)
            }
        }
        down.flags = flags
        up.flags = flags
        if let pid {
            down.postToPid(pid)
            up.postToPid(pid)
        } else {
            down.post(tap: .cghidEventTap)
            up.post(tap: .cghidEventTap)
        }
        return true
    }

    // MARK: Media keys (security.md 5, 10)

    /// Posts the media key the way a Mac keyboard does (an `NX_SYSDEFINED` event, subtype 8),
    /// so it reaches the app that owns "Now Playing" and volume keys show the system overlay.
    /// Needs the Accessibility permission. Nothing from the network is in the event (K3).
    static func post(_ key: MediaKey) -> Bool {
        guard AXIsProcessTrusted() else { return false }
        // NX_KEYTYPE_* from IOKit/hidsystem/ev_keymap.h. Next/previous are FAST/REWIND, the
        // codes the F9/F7 keys send.
        let code: Int
        switch key {
        case .volumeUp: code = 0       // NX_KEYTYPE_SOUND_UP
        case .volumeDown: code = 1     // NX_KEYTYPE_SOUND_DOWN
        case .mute: code = 7           // NX_KEYTYPE_MUTE
        case .playPause: code = 16     // NX_KEYTYPE_PLAY
        case .next: code = 19          // NX_KEYTYPE_FAST
        case .previous: code = 20      // NX_KEYTYPE_REWIND
        }
        for down in [true, false] {
            let state = down ? 0xa : 0xb
            guard let event = NSEvent.otherEvent(
                with: .systemDefined, location: .zero,
                modifierFlags: NSEvent.ModifierFlags(rawValue: UInt(state << 8)),
                timestamp: 0, windowNumber: 0, context: nil, subtype: 8,
                data1: (code << 16) | (state << 8), data2: -1), let cg = event.cgEvent else { return false }
            cg.post(tap: .cghidEventTap)
        }
        return true
    }

    // MARK: System actions

    private func perform(_ action: SystemAction, controlID: String, _ completion: @escaping (Bool) -> Void) {
        switch action {
        case .sleep:
            runProcess("/usr/bin/pmset", ["sleepnow"], controlID: controlID, completion)
        case .lockScreen:
            // Control-Command-Q, the system "Lock Screen" shortcut (kVK_ANSI_Q = 12).
            completion(Self.post(KeyboardShortcut(keyCode: 12, modifiers: [.control, .command])))
        case .quitAllApps:
            let own = Bundle.main.bundleIdentifier
            for app in NSWorkspace.shared.runningApplications
            where app.activationPolicy == .regular && app.bundleIdentifier != own
                && app.bundleIdentifier != "com.apple.finder" {
                // A normal quit: apps still ask to save unsaved work.
                quitWhenSafe(app.bundleIdentifier) { app.terminate() }
            }
            completion(true)
        case .logOut:
            completion(sendToLoginWindow("rlgo"))    // kAEReallyLogOut
        case .restart:
            completion(sendToLoginWindow("rest"))    // kAERestart
        case .shutDown:
            completion(sendToLoginWindow("shut"))    // kAEShutDown
        }
    }

    /// Log out, restart and shut down are Apple Events to loginwindow (Apple QA1134). They need
    /// the Automation permission; macOS asks on first use (security.md 10).
    private func sendToLoginWindow(_ eventID: String) -> Bool {
        let target = NSAppleEventDescriptor(bundleIdentifier: "com.apple.loginwindow")
        let event = NSAppleEventDescriptor(eventClass: Self.fourCC("aevt"), eventID: Self.fourCC(eventID),
                                           targetDescriptor: target, returnID: -1, transactionID: 0)
        do {
            _ = try event.sendEvent(options: [.noReply], timeout: 10)
            return true
        } catch {
            log.error("loginwindow event failed: \(error.localizedDescription, privacy: .public)")
            return false
        }
    }

    private static func fourCC(_ code: String) -> FourCharCode {
        code.utf8.reduce(0) { ($0 << 8) | FourCharCode($1) }
    }

    // MARK: Processes (K3, K8)

    /// Fixed executable and argv, no shell. Output is discarded, never sent to the remote; the
    /// process is stopped after 30 s (for `shortcuts`, work already handed to the system's
    /// Shortcuts runner may still finish); a second press while it runs is ignored (K8).
    private func runProcess(_ path: String, _ arguments: [String], controlID: String,
                            _ completion: @escaping (Bool) -> Void) {
        guard running.begin(controlID) else { return }
        let process = Process()
        process.executableURL = URL(fileURLWithPath: path)
        process.arguments = arguments
        process.standardInput = FileHandle.nullDevice
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        var finished = false
        let finish: (Bool) -> Void = { [weak self] ok in
            guard !finished else { return }
            finished = true
            self?.running.end(controlID)
            completion(ok)
        }
        process.terminationHandler = { p in
            let ok = p.terminationReason == .exit && p.terminationStatus == 0
            DispatchQueue.main.async { finish(ok) }
        }
        do {
            try process.run()
        } catch {
            let reason = error.localizedDescription
            log.error("could not start \(path, privacy: .public): \(reason, privacy: .public)")
            return finish(false)
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + RunningActions.timeoutSeconds) { [weak self] in
            guard process.isRunning else { return }
            self?.log.notice("stopped \(path, privacy: .public) after 30 s")
            process.terminate()
        }
    }

    /// The confirm prompt's title. An Open URL key always shows where it goes (scheme and host),
    /// so a title from an imported file cannot hide an `smb:` or app link (security.md 5.19).
    static func promptTitle(_ title: String?, _ action: Action) -> String {
        if case .openURL(let url) = action {
            let summary = urlSummary(url)
            guard let title, !title.isEmpty, title != summary else { return summary }
            return "\(title) (\(summary))"
        }
        return title ?? describe(action)
    }

    /// "smb://evil", "https://youtube.com", "vscode:": scheme and host, no path or query.
    static func urlSummary(_ text: String) -> String {
        guard let url = URL(string: text), let scheme = url.scheme else { return text }
        if let host = url.host(percentEncoded: true), !host.isEmpty { return "\(scheme)://\(host)" }
        return "\(scheme):"
    }

    /// Fallback title for the confirm prompt when the control has none.
    static func describe(_ action: Action) -> String {
        switch action {
        case .system(.shutDown): return "Shut Down"
        case .system(.restart): return "Restart"
        case .system(.logOut): return "Log Out"
        case .system(.quitAllApps): return "Quit All Apps"
        case .system(.sleep): return "Sleep"
        case .system(.lockScreen): return "Lock Screen"
        case .openApp(let id, _): return id
        case .openURL(let url): return Self.urlSummary(url)
        case .appleShortcut(let name): return name
        case .mediaKey(let key): return key.rawValue
        case .claudeNewSession(let folder, _): return "New Claude Session in " + ClaudeNewSession.label(folder)
        default: return action.kind.rawValue
        }
    }
}

/// "Confirm on Mac" prompt (security.md K8). A floating, non-modal alert so the server keeps
/// running; "Cancel" is the default button and no answer within 30 s counts as cancel.
final class ConfirmPrompt: NSObject {
    private static var open: [ConfirmPrompt] = []
    private let alert = NSAlert()
    private var done: ((Bool) -> Void)?

    static func ask(title: String, completion: @escaping (Bool) -> Void) {
        ask(title: "Run “\(title)”?", message: nil, confirmTitle: "Run", completion: completion)
    }

    /// - Parameters:
    ///   - message: shown above the 30 s note, e.g. the typed text to Claude (security.md 5.16).
    static func ask(title: String, message: String?, confirmTitle: String,
                    completion: @escaping (Bool) -> Void) {
        let prompt = ConfirmPrompt()
        open.append(prompt)
        prompt.show(title: title, message: message, confirmTitle: confirmTitle, completion: completion)
    }

    private func show(title: String, message: String?, confirmTitle: String,
                      completion: @escaping (Bool) -> Void) {
        done = completion
        alert.messageText = title
        let note = "Requested from a paired device. Canceled if not confirmed within 30 seconds."
        alert.informativeText = message.map { "\($0)\n\n\(note)" } ?? note
        alert.alertStyle = .warning
        let cancel = alert.addButton(withTitle: "Cancel")
        let run = alert.addButton(withTitle: confirmTitle)
        cancel.target = self
        cancel.action = #selector(reject)
        run.target = self
        run.action = #selector(accept)
        // Return cancels; running takes a click.
        cancel.keyEquivalent = "\r"
        run.keyEquivalent = ""
        alert.layout()
        alert.window.level = .floating
        alert.window.center()
        NSApp.activate(ignoringOtherApps: true)
        alert.window.makeKeyAndOrderFront(nil)
        DispatchQueue.main.asyncAfter(deadline: .now() + RunningActions.timeoutSeconds) { [weak self] in
            self?.finish(false)
        }
    }

    @objc private func accept() { finish(true) }
    @objc private func reject() { finish(false) }

    private func finish(_ ok: Bool) {
        guard let done else { return }
        self.done = nil
        alert.window.orderOut(nil)
        Self.open.removeAll { $0 === self }
        done(ok)
    }
}

/// macOS permissions for actions (security.md 10).
enum Permissions {
    /// Accessibility is read directly. Automation cannot be read without a prompt, so it counts
    /// as granted; macOS asks on first use and a refusal shows as `action_failed`.
    static func granted() -> Set<HostPermission> {
        AXIsProcessTrusted() ? [.accessibility, .automation] : [.automation]
    }

    /// Shows the system Accessibility prompt (once per app; later it only opens Settings).
    static func requestAccessibility() {
        let options = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary
        _ = AXIsProcessTrustedWithOptions(options)
    }

    static func openSettings(_ permission: HostPermission) {
        let pane = permission == .accessibility ? "Privacy_Accessibility" : "Privacy_Automation"
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?\(pane)") {
            NSWorkspace.shared.open(url)
        }
    }
}
