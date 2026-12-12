import Foundation

/// What a control does on the Mac. Lives only in the host configuration and is never sent to
/// a remote (security.md K1, K2). Encoded as `{ "type": "...", ...fields }`.
///
/// Execution is not part of DeckCore; DeckHost runs these. Rules for running them:
/// security.md K3 (no network value enters a command), K4 (scripts opt-in), K8 (limits).
public enum Action: Equatable, Sendable {
    /// `display`: optional part of a display's name (or `builtin`) to move the app's windows to
    /// after opening (config.md, security.md 5). Not connected: the app only opens.
    case openApp(bundleID: String, display: String? = nil)
    case openURL(String)
    case keyboardShortcut(KeyboardShortcut)
    /// Apple Shortcuts by name: `/usr/bin/shortcuts run <name>` with argv, no shell.
    case appleShortcut(name: String)
    case mediaKey(MediaKey)
    /// System output volume. Keys step it; faders set it (0...1).
    case systemVolume(step: Double?)
    case systemMute
    case mixrAppVolume(appID: String, step: Double?)
    case mixrAppMute(appID: String)
    case mixrAppOutput(appID: String, outputUID: String?)
    case mixrOutputVolume(step: Double?)
    case mixrOutputMute
    /// Mutes or unmutes the Mac's default microphone through Mixr (protocol.md 9.2 `input.*`).
    case mixrInputMute
    /// Push-to-talk: the default microphone is open only while the key is held; Mixr mutes it
    /// again by itself if the renewals stop (security.md 8, K7).
    case mixrInputTalk
    case page(PageTarget)
    case system(SystemAction)
    case shell(command: String)
    case appleScript(source: String)
    /// A fixed reply into the target Claude Code session over channels (security.md 5.16).
    case claudeReply(text: String)
    /// Moves the Claude reply target to the next session (security.md 5.16).
    case claudeTarget
    /// Opens the "Write…" sheet on the remote: text typed there goes to the target session
    /// (security.md 5.16 "Typed text"). The key itself carries no text.
    case claudeCompose
    /// Opens a new Claude Code session with the deckOS channel in a folder set on the Mac
    /// (security.md 5.18). `folder` nil: the home folder.
    case claudeNewSession(folder: String?, terminal: ClaudeTerminal)
    /// OBS Studio through obs-websocket on 127.0.0.1 (security.md 5.12).
    case obs(OBSAction)
    /// MIDI out through the "deckOS" virtual source (security.md 5.13).
    case midi(MIDIAction)
    /// One OSC message over UDP to a local address (security.md 5.13).
    case osc(OSCAction)

    public enum Kind: String, Codable, Sendable, CaseIterable {
        case openApp = "app.open"
        case openURL = "url.open"
        case keyboardShortcut = "keyboard.shortcut"
        case appleShortcut = "shortcuts.run"
        case mediaKey = "media.key"
        case systemVolume = "system.volume"
        case systemMute = "system.mute"
        case mixrAppVolume = "mixr.app.volume"
        case mixrAppMute = "mixr.app.mute"
        case mixrAppOutput = "mixr.app.output"
        case mixrOutputVolume = "mixr.output.volume"
        case mixrOutputMute = "mixr.output.mute"
        case mixrInputMute = "mixr.input.mute"
        case mixrInputTalk = "mixr.input.talk"
        case page = "page"
        case system = "system"
        case shell = "script.shell"
        case appleScript = "script.applescript"
        case claudeReply = "claude.reply"
        case claudeTarget = "claude.target"
        case claudeCompose = "claude.compose"
        case claudeNewSession = "claude.newSession"
        case obsScene = "obs.scene"
        case obsRecord = "obs.record"
        case obsRecordPause = "obs.recordPause"
        case obsStream = "obs.stream"
        case obsVirtualCam = "obs.virtualCam"
        case obsInputMute = "obs.input.mute"
        case midiNote = "midi.note"
        case midiCC = "midi.cc"
        case midiProgram = "midi.program"
        case oscSend = "osc.send"
    }

    /// A Mixr action (protocol.md 9): it needs the Mixr app.
    public var isMixr: Bool { kind.rawValue.hasPrefix("mixr.") }

    public var kind: Kind {
        switch self {
        case .openApp: return .openApp
        case .openURL: return .openURL
        case .keyboardShortcut: return .keyboardShortcut
        case .appleShortcut: return .appleShortcut
        case .mediaKey: return .mediaKey
        case .systemVolume: return .systemVolume
        case .systemMute: return .systemMute
        case .mixrAppVolume: return .mixrAppVolume
        case .mixrAppMute: return .mixrAppMute
        case .mixrAppOutput: return .mixrAppOutput
        case .mixrOutputVolume: return .mixrOutputVolume
        case .mixrOutputMute: return .mixrOutputMute
        case .mixrInputMute: return .mixrInputMute
        case .mixrInputTalk: return .mixrInputTalk
        case .page: return .page
        case .system: return .system
        case .shell: return .shell
        case .appleScript: return .appleScript
        case .claudeReply: return .claudeReply
        case .claudeTarget: return .claudeTarget
        case .claudeCompose: return .claudeCompose
        case .claudeNewSession: return .claudeNewSession
        case .obs(let a):
            switch a {
            case .scene: return .obsScene
            case .record: return .obsRecord
            case .recordPause: return .obsRecordPause
            case .stream: return .obsStream
            case .virtualCam: return .obsVirtualCam
            case .inputMute: return .obsInputMute
            }
        case .midi(.note): return .midiNote
        case .midi(.cc): return .midiCC
        case .midi(.program): return .midiProgram
        case .osc: return .oscSend
        }
    }

    /// `claude.reply`, `claude.target` and `claude.compose`: need `settings.claudeReplies`, a
    /// device marked on the Mac and the local network (security.md 5.16).
    public var isClaudeChannel: Bool { kind == .claudeReply || kind == .claudeTarget || kind == .claudeCompose }

    /// Actions that need the "Allow Replies to Claude" switch and a device marked "Can Reply to
    /// Claude", and never run over VPN: the channel keys and a new session that loads the channel
    /// (security.md 5.16, 5.18).
    public var needsClaudeReplyDevice: Bool { isClaudeChannel || kind == .claudeNewSession }

    /// Disabled in an imported configuration until turned on one by one on the Mac (K4): a reply
    /// is an instruction to Claude, a new session starts Claude Code in a folder (5.16, 5.18).
    public var isDisabledOnImport: Bool { isScript || kind == .claudeReply || kind == .claudeNewSession }

    /// Shell and AppleScript: off unless the user enables scripts (K4), off by default over
    /// VPN (security.md 9), and disabled when imported.
    public var isScript: Bool { kind == .shell || kind == .appleScript }

    /// Actions that take a number from the network (fader value or rotary delta). Only typed,
    /// built-in actions do; the number goes to an API, never into a command string (K3).
    public var acceptsValue: Bool {
        switch kind {
        case .systemVolume, .mixrAppVolume, .mixrOutputVolume, .midiCC, .oscSend: return true
        default: return false
        }
    }

    /// The action runs once on `down` and nothing happens on `up`, so the remote may wait to
    /// tell a tap from a swipe (protocol.md 6.1 "Tap", `ControlLayout.tap`). A held action
    /// (one that stops on `up`) must return false here.
    public var runsOnce: Bool {
        switch kind {
        case .openApp, .openURL, .keyboardShortcut, .appleShortcut, .mediaKey, .systemVolume,
             .systemMute, .mixrAppVolume, .mixrAppMute, .mixrAppOutput, .mixrOutputVolume,
             .mixrOutputMute, .mixrInputMute, .page, .system, .shell, .appleScript, .obsScene, .obsRecord, .obsRecordPause,
             .obsStream, .obsVirtualCam, .obsInputMute, .midiCC, .midiProgram, .oscSend,
             .claudeReply, .claudeTarget, .claudeCompose, .claudeNewSession:
            return true
        // Held: the note sounds, or the microphone is open, until `up`/`cancel`.
        case .midiNote, .mixrInputTalk:
            return false
        }
    }

    /// The address `url.open` opens (security.md 5.19): from the Mac's config only, up to 2048
    /// bytes, no spaces or control characters, a scheme of letters, digits, `+`, `-`, `.`, and
    /// not `file:` (a key never opens a local file or folder). nil when it is not allowed.
    public static func openableURL(_ text: String) -> URL? {
        guard !text.isEmpty, text.utf8.count <= 2048,
              !text.unicodeScalars.contains(where: isHidden),
              let colon = text.firstIndex(of: ":") else { return nil }
        let scheme = text[..<colon].lowercased()
        guard let first = scheme.unicodeScalars.first, ("a"..."z").contains(first),
              scheme.unicodeScalars.allSatisfy({ ("a"..."z").contains($0) || ("0"..."9").contains($0)
                  || $0 == "+" || $0 == "-" || $0 == "." }),
              scheme != "file", text.count > scheme.count + 1,
              let url = URL(string: text), url.scheme?.lowercased() == scheme else { return nil }
        return url
    }

    /// Spaces, control characters (C0, DEL, C1) and invisible format characters: zero-width,
    /// line/paragraph separators, bidirectional marks and isolates.
    private static func isHidden(_ s: Unicode.Scalar) -> Bool {
        switch s.value {
        case 0 ... 0x20, 0x7F ... 0xA0, 0x200B ... 0x200F, 0x2028 ... 0x202E, 0x2066 ... 0x2069, 0xFEFF:
            return true
        default:
            // Every other invisible format character: soft hyphen, U+061C, word joiner, ...
            return s.properties.generalCategory == .format
        }
    }

    /// `http:`, `https:` or `mailto:`: the addresses an imported file may open without asking
    /// (security.md 5.19).
    public static func isWebURL(_ text: String) -> Bool {
        guard let scheme = openableURL(text)?.scheme?.lowercased() else { return false }
        return ["http", "https", "mailto"].contains(scheme)
    }

    /// Control kinds this action can be bound to.
    public var supportedControlKinds: Set<ControlKind> {
        acceptsValue ? [.key, .fader, .rotary] : [.key]
    }

    /// "Confirm on Mac" default (K8): on only for irreversible system actions.
    public var confirmsOnMacByDefault: Bool {
        if case .system(let a) = self { return a.isIrreversible }
        return false
    }

    /// macOS permissions the host needs to run this action (security.md 10). Without them the
    /// control shows a "permission needed" badge and is disabled.
    public var requiredPermissions: Set<HostPermission> {
        switch self {
        case .keyboardShortcut, .mediaKey: return [.accessibility]
        // Moving a window to another display uses the Accessibility API (security.md 5.1).
        case .openApp(_, let display?) where !display.isEmpty: return [.accessibility]
        case .appleScript: return [.automation]
        case .system(let a): return a.requiredPermissions
        default: return []
        }
    }

    /// Content checks for fields that reach a macOS API or argv. The values come from the Mac's
    /// own config, never from the network (K2, K3); this only rejects malformed or option-like
    /// values so a bad file fails at load instead of at a key press.
    public var hasValidFields: Bool {
        switch self {
        case .openApp(let bundleID, let display):
            // Reverse-DNS characters only (CFBundleIdentifier). The display is only compared
            // with display names on the Mac (`DisplayMatch`), never passed to a command.
            return Self.isBundleID(bundleID)
                && (display.map { (1...64).contains($0.utf8.count)
                    && !$0.unicodeScalars.contains { CharacterSet.controlCharacters.contains($0) } } ?? true)
        case .appleShortcut(let name):
            // Passed as one argv element to `/usr/bin/shortcuts run` (security.md 5). A leading
            // "-" would read as an option; control characters have no place in a name.
            return (1...255).contains(name.utf8.count) && !name.hasPrefix("-")
                && !name.unicodeScalars.contains { CharacterSet.controlCharacters.contains($0) }
        case .keyboardShortcut(let s):
            // macOS virtual key codes (kVK_*) are 0...127. The target app, if any, is a
            // bundle ID like `app.open`'s.
            return (0...127).contains(s.keyCode) && (s.bundleID.map(Self.isBundleID) ?? true)
        case .mixrAppVolume(let appID, let step):
            return Self.isMixrID(appID) && Self.isValidStep(step)
        case .mixrAppMute(let appID):
            return Self.isMixrID(appID)
        case .mixrAppOutput(let appID, let outputUID):
            return Self.isMixrID(appID) && (outputUID.map(Self.isMixrID) ?? true)
        case .mixrOutputVolume(let step), .systemVolume(let step):
            return Self.isValidStep(step)
        case .claudeReply(let text):
            return ClaudeReplyText.isValid(text)
        case .claudeNewSession(let folder, _):
            return folder.map(ClaudeNewSession.isValidFolder) ?? true
        case .obs(.scene(let name)), .obs(.inputMute(let name)):
            // Sent to OBS as a JSON string, never into a command (security.md 5.12).
            return OBSProtocol.isValidName(name)
        case .midi(let m):
            return m.isValid
        case .osc(let o):
            // Local addresses only, fixed typed arguments (security.md 5.13).
            return o.isValid
        default:
            return true
        }
    }

    /// Mixr app IDs and device UIDs go to Mixr's API as JSON strings (protocol.md 9), never
    /// into a command; Mixr accepts at most 512 bytes.
    private static func isMixrID(_ id: String) -> Bool {
        (1...512).contains(id.utf8.count)
            && !id.unicodeScalars.contains { CharacterSet.controlCharacters.contains($0) }
    }

    /// A volume step: a finite, non-zero change of at most the whole range.
    private static func isValidStep(_ step: Double?) -> Bool {
        guard let step else { return true }
        return step.isFinite && step != 0 && abs(step) <= 1
    }

    /// A CFBundleIdentifier: reverse-DNS characters only, 1...255 bytes.
    private static func isBundleID(_ id: String) -> Bool {
        (1...255).contains(id.utf8.count)
            && id.unicodeScalars.allSatisfy { bundleIDCharacters.contains($0) }
    }

    private static let bundleIDCharacters = CharacterSet(
        charactersIn: "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789.-")
}

/// A macOS privacy permission (TCC) an action needs on the host (security.md 10).
public enum HostPermission: String, Codable, Sendable, CaseIterable {
    /// Posting keyboard and media key events.
    case accessibility
    /// Sending Apple Events (AppleScript, log out / restart / shut down via loginwindow).
    case automation
}

public struct KeyboardShortcut: Codable, Equatable, Sendable {
    /// macOS virtual key code (kVK_*).
    public var keyCode: Int
    public var modifiers: Set<Modifier>
    /// Optional target app (bundle ID, config.md "Keyboard shortcut"): DeckHost opens or
    /// activates it and sends the keys only once it is frontmost; nil sends them to the
    /// frontmost app. From the Mac's config only, never from the network (K2, K3).
    public var bundleID: String?

    public enum Modifier: String, Codable, Sendable, CaseIterable {
        case command, option, control, shift, function
    }

    public init(keyCode: Int, modifiers: Set<Modifier> = [], bundleID: String? = nil) {
        self.keyCode = keyCode
        self.modifiers = modifiers
        self.bundleID = bundleID
    }

    private enum CodingKeys: String, CodingKey { case keyCode, modifiers, bundleID }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        keyCode = try c.decode(Int.self, forKey: .keyCode)
        modifiers = Set(try c.decodeIfPresent([Modifier].self, forKey: .modifiers) ?? [])
        bundleID = try c.decodeIfPresent(String.self, forKey: .bundleID)
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(keyCode, forKey: .keyCode)
        // Sorted so the config file is stable across saves.
        try c.encode(modifiers.sorted { $0.rawValue < $1.rawValue }, forKey: .modifiers)
        // Left out when nil, so files without a target app stay as they were.
        try c.encodeIfPresent(bundleID, forKey: .bundleID)
    }
}

/// Media keys (security.md 5): posted as the Mac's own media key events, so they reach the app
/// that owns "Now Playing" and the system volume shows its usual overlay. Accessibility needed.
public enum MediaKey: String, Codable, Sendable, CaseIterable {
    case playPause, next, previous, volumeUp, volumeDown, mute
}

/// Where a page key goes (protocol.md 7.3). Only changes the view of the connection that
/// pressed it (security.md 5).
public enum PageTarget: Equatable, Sendable {
    case go(pageID: String)
    /// The page shown before the last page change on this connection; the first page if none.
    case back
    /// The next or previous page in config order, wrapping around.
    case next
    case previous
}

public enum SystemAction: String, Codable, Sendable, CaseIterable {
    case shutDown, restart, logOut, quitAllApps, sleep, lockScreen

    /// These confirm on the Mac by default (K8, decision 2026-12-10).
    public var isIrreversible: Bool {
        switch self {
        case .shutDown, .restart, .logOut, .quitAllApps: return true
        case .sleep, .lockScreen: return false
        }
    }

    /// Lock screen posts Control-Command-Q; log out, restart and shut down are Apple Events to
    /// loginwindow; sleep runs `pmset sleepnow` and quit-all uses NSRunningApplication.
    public var requiredPermissions: Set<HostPermission> {
        switch self {
        case .lockScreen: return [.accessibility]
        case .shutDown, .restart, .logOut: return [.automation]
        case .sleep, .quitAllApps: return []
        }
    }
}

extension Action: Codable {
    private enum CodingKeys: String, CodingKey {
        case type, bundleID, display, url, shortcut, name, key, step, appID, outputUID, pageID, back,
             direction, action, command, source, scene, input, channel, note, velocity, controller, value,
             toggle, program, host, port, address, args, min, max, text, folder, terminal
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        switch try c.decode(Kind.self, forKey: .type) {
        case .openApp:
            self = .openApp(bundleID: try c.decode(String.self, forKey: .bundleID),
                            display: try c.decodeIfPresent(String.self, forKey: .display))
        case .openURL: self = .openURL(try c.decode(String.self, forKey: .url))
        case .keyboardShortcut:
            self = .keyboardShortcut(try c.decode(KeyboardShortcut.self, forKey: .shortcut))
        case .appleShortcut: self = .appleShortcut(name: try c.decode(String.self, forKey: .name))
        case .mediaKey: self = .mediaKey(try c.decode(MediaKey.self, forKey: .key))
        case .systemVolume: self = .systemVolume(step: try c.decodeIfPresent(Double.self, forKey: .step))
        case .systemMute: self = .systemMute
        case .mixrAppVolume:
            self = .mixrAppVolume(appID: try c.decode(String.self, forKey: .appID),
                                  step: try c.decodeIfPresent(Double.self, forKey: .step))
        case .mixrAppMute: self = .mixrAppMute(appID: try c.decode(String.self, forKey: .appID))
        case .mixrAppOutput:
            self = .mixrAppOutput(appID: try c.decode(String.self, forKey: .appID),
                                  outputUID: try c.decodeIfPresent(String.self, forKey: .outputUID))
        case .mixrOutputVolume:
            self = .mixrOutputVolume(step: try c.decodeIfPresent(Double.self, forKey: .step))
        case .mixrOutputMute: self = .mixrOutputMute
        case .mixrInputMute: self = .mixrInputMute
        case .mixrInputTalk: self = .mixrInputTalk
        case .page:
            if try c.decodeIfPresent(Bool.self, forKey: .back) == true {
                self = .page(.back)
            } else if let direction = try c.decodeIfPresent(String.self, forKey: .direction) {
                switch direction {
                case "next": self = .page(.next)
                case "previous": self = .page(.previous)
                default:
                    throw DecodingError.dataCorruptedError(forKey: .direction, in: c,
                                                           debugDescription: "next or previous")
                }
            } else {
                self = .page(.go(pageID: try c.decode(String.self, forKey: .pageID)))
            }
        case .system: self = .system(try c.decode(SystemAction.self, forKey: .action))
        case .shell: self = .shell(command: try c.decode(String.self, forKey: .command))
        case .appleScript: self = .appleScript(source: try c.decode(String.self, forKey: .source))
        case .claudeReply: self = .claudeReply(text: try c.decode(String.self, forKey: .text))
        case .claudeTarget: self = .claudeTarget
        case .claudeCompose: self = .claudeCompose
        case .claudeNewSession:
            self = .claudeNewSession(folder: try c.decodeIfPresent(String.self, forKey: .folder),
                                     terminal: try c.decodeIfPresent(ClaudeTerminal.self, forKey: .terminal)
                                         ?? .terminal)
        case .obsScene: self = .obs(.scene(try c.decode(String.self, forKey: .scene)))
        case .obsRecord: self = .obs(.record)
        case .obsRecordPause: self = .obs(.recordPause)
        case .obsStream: self = .obs(.stream)
        case .obsVirtualCam: self = .obs(.virtualCam)
        case .obsInputMute: self = .obs(.inputMute(try c.decode(String.self, forKey: .input)))
        case .midiNote:
            self = .midi(.note(channel: try c.decode(Int.self, forKey: .channel),
                               note: try c.decode(Int.self, forKey: .note),
                               velocity: try c.decodeIfPresent(Int.self, forKey: .velocity)
                                   ?? MIDIAction.defaultVelocity))
        case .midiCC:
            self = .midi(.cc(channel: try c.decode(Int.self, forKey: .channel),
                             controller: try c.decode(Int.self, forKey: .controller),
                             value: try c.decodeIfPresent(Int.self, forKey: .value),
                             toggle: try c.decodeIfPresent(Bool.self, forKey: .toggle) ?? false,
                             step: try c.decodeIfPresent(Double.self, forKey: .step)))
        case .midiProgram:
            self = .midi(.program(channel: try c.decode(Int.self, forKey: .channel),
                                  program: try c.decode(Int.self, forKey: .program)))
        case .oscSend:
            self = .osc(OSCAction(host: try c.decode(String.self, forKey: .host),
                                  port: try c.decode(Int.self, forKey: .port),
                                  address: try c.decode(String.self, forKey: .address),
                                  args: try c.decodeIfPresent([OSCArg].self, forKey: .args) ?? [],
                                  min: try c.decodeIfPresent(Double.self, forKey: .min) ?? 0,
                                  max: try c.decodeIfPresent(Double.self, forKey: .max) ?? 1,
                                  step: try c.decodeIfPresent(Double.self, forKey: .step),
                                  toggle: try c.decodeIfPresent(Bool.self, forKey: .toggle) ?? false))
        }
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(kind, forKey: .type)
        switch self {
        case .openApp(let bundleID, let display):
            try c.encode(bundleID, forKey: .bundleID)
            try c.encodeIfPresent(display, forKey: .display)
        case .openURL(let url): try c.encode(url, forKey: .url)
        case .keyboardShortcut(let s): try c.encode(s, forKey: .shortcut)
        case .appleShortcut(let name): try c.encode(name, forKey: .name)
        case .mediaKey(let key): try c.encode(key, forKey: .key)
        case .systemVolume(let step), .mixrOutputVolume(let step):
            try c.encodeIfPresent(step, forKey: .step)
        case .mixrAppVolume(let appID, let step):
            try c.encode(appID, forKey: .appID)
            try c.encodeIfPresent(step, forKey: .step)
        case .mixrAppMute(let appID): try c.encode(appID, forKey: .appID)
        case .mixrAppOutput(let appID, let outputUID):
            try c.encode(appID, forKey: .appID)
            try c.encodeIfPresent(outputUID, forKey: .outputUID)
        case .page(.go(let pageID)): try c.encode(pageID, forKey: .pageID)
        case .page(.back): try c.encode(true, forKey: .back)
        case .page(.next): try c.encode("next", forKey: .direction)
        case .page(.previous): try c.encode("previous", forKey: .direction)
        case .system(let a): try c.encode(a, forKey: .action)
        case .shell(let command): try c.encode(command, forKey: .command)
        case .appleScript(let source): try c.encode(source, forKey: .source)
        case .claudeReply(let text): try c.encode(text, forKey: .text)
        case .claudeNewSession(let folder, let terminal):
            try c.encodeIfPresent(folder, forKey: .folder)
            // Left out for the default, so a plain key stays `{ "type": "claude.newSession" }`.
            if terminal != .terminal { try c.encode(terminal, forKey: .terminal) }
        case .obs(.scene(let name)): try c.encode(name, forKey: .scene)
        case .obs(.inputMute(let name)): try c.encode(name, forKey: .input)
        case .midi(.note(let ch, let note, let velocity)):
            try c.encode(ch, forKey: .channel)
            try c.encode(note, forKey: .note)
            try c.encode(velocity, forKey: .velocity)
        case .midi(.cc(let ch, let controller, let value, let toggle, let step)):
            try c.encode(ch, forKey: .channel)
            try c.encode(controller, forKey: .controller)
            try c.encodeIfPresent(value, forKey: .value)
            if toggle { try c.encode(true, forKey: .toggle) }
            try c.encodeIfPresent(step, forKey: .step)
        case .midi(.program(let ch, let program)):
            try c.encode(ch, forKey: .channel)
            try c.encode(program, forKey: .program)
        case .osc(let o):
            try c.encode(o.host, forKey: .host)
            try c.encode(o.port, forKey: .port)
            try c.encode(o.address, forKey: .address)
            if !o.args.isEmpty { try c.encode(o.args, forKey: .args) }
            if o.min != 0 { try c.encode(o.min, forKey: .min) }
            if o.max != 1 { try c.encode(o.max, forKey: .max) }
            try c.encodeIfPresent(o.step, forKey: .step)
            if o.toggle { try c.encode(true, forKey: .toggle) }
        case .systemMute, .mixrOutputMute, .mixrInputMute, .mixrInputTalk, .obs, .claudeTarget, .claudeCompose: break
        }
    }
}
