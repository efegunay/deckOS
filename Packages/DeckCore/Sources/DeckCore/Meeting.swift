import Foundation

// Meeting keys for Zoom, Microsoft Teams, Google Meet and Discord voice channels (security.md 5.20,
// config.md "Meetings").
// DeckHost reads the meeting app's own Accessibility labels (menu items, buttons) and the browser
// window title. Both are untrusted: they are bounded, matched against fixed tables, and only
// booleans and the app id leave this file. No title, label or participant name reaches the remote.

/// A supported meeting app.
public enum MeetingApp: String, Codable, Sendable, CaseIterable {
    case zoom, teams, meet, discord
}

/// A meeting key on the remote (direction B: five equal keys). There is deliberately no
/// "start sharing" key: choosing what to share happens on the Mac (security.md 5.20). Discord has no
/// raised hand: there the `hand` key deafens (the page keeps its five controls, protocol.md 7.5).
public enum MeetingKey: String, Codable, Sendable, CaseIterable {
    case mic, camera, hand, share, leave
}

/// What the remote shows for a call. `true` means on: mic open, camera on, hand up, sharing.
/// Nil means the label was not found or was ambiguous; the remote shows the key as unknown.
public struct MeetingState: Codable, Equatable, Sendable {
    public var app: MeetingApp
    public var mic: Bool?
    public var camera: Bool?
    public var hand: Bool?
    public var sharing: Bool?
    /// Discord only: sound off (deafened). Nil in the other apps.
    public var deafened: Bool?

    public init(app: MeetingApp, mic: Bool? = nil, camera: Bool? = nil, hand: Bool? = nil,
                sharing: Bool? = nil, deafened: Bool? = nil) {
        self.app = app
        self.mic = mic
        self.camera = camera
        self.hand = hand
        self.sharing = sharing
        self.deafened = deafened
    }
}

/// A call DeckHost found: the app's own process (Zoom, Teams, or the browser with Meet) and its state.
public struct MeetingCall: Equatable, Sendable {
    public var bundleID: String
    public var state: MeetingState

    public init(bundleID: String, state: MeetingState) {
        self.bundleID = bundleID
        self.state = state
    }
}

/// What one Accessibility label means: a key's current state, or the button that leaves the call.
public enum MeetingLabel: Equatable, Sendable {
    case state(MeetingKey, Bool)
    case leave
}

public enum Meeting {
    /// Names on the App tab (protocol.md 7.3); VoiceOver reads them.
    public static func name(_ app: MeetingApp) -> String {
        switch app {
        case .zoom: return "Zoom"
        case .teams: return "Teams"
        case .meet: return "Meet"
        case .discord: return "Discord"
        }
    }

    public static let zoomBundleID = "us.zoom.xos"
    /// New Teams first, then classic Teams.
    public static let teamsBundleIDs: [String] = ["com.microsoft.teams2", "com.microsoft.teams"]
    /// Discord, then its test builds (PTB, Canary).
    public static let discordBundleIDs: [String] = ["com.hnc.Discord", "com.hnc.DiscordPTB",
                                                    "com.hnc.DiscordCanary"]
    /// Browsers in which a Meet tab is recognised by its window title.
    public static let browserBundleIDs: Set<String> = [
        "com.google.Chrome", "com.apple.Safari", "com.microsoft.edgemac", "com.brave.Browser",
        "company.thebrowser.Browser", "org.mozilla.firefox",
    ]

    /// Input bounds (security.md 5.20): a longer title or label is ignored, extra labels are dropped.
    public static let maxTitleBytes = 512
    public static let maxLabelBytes = 200
    public static let maxLabels = 400

    // MARK: Detection

    /// The meeting app a frontmost (or remembered) app is, if any. Zoom and Teams apps by bundle ID;
    /// in a known browser, Meet, the Zoom web client and Teams on the web by the window title (the
    /// shown tab's title). Whether a call is running is decided later from the labels (`state`).
    public static func app(bundleID: String, windowTitle: String?) -> MeetingApp? {
        if bundleID == zoomBundleID { return .zoom }
        if teamsBundleIDs.contains(bundleID) { return .teams }
        if discordBundleIDs.contains(bundleID) { return .discord }
        guard browserBundleIDs.contains(bundleID), let windowTitle, isPlainTitle(windowTitle) else { return nil }
        if isMeetTitle(windowTitle) { return .meet }
        if matches(windowTitle, #"\A(.+['’]s )?Zoom Meeting( [-–—] .*)?\z"#) { return .zoom }
        if matches(windowTitle, #"\A.*\| Microsoft Teams( \(free\))?( [-–—] .*)?\z"#) { return .teams }
        if isDiscordTitle(windowTitle) { return .discord }
        return nil
    }

    /// A Zoom, Teams or Discord call in a browser tab rather than in the app: no app shortcuts are sent there
    /// (the browser would get them, e.g. Safari's ⌘⇧H opens the home page), only AX presses.
    public static func isWeb(_ app: MeetingApp, bundleID: String) -> Bool {
        app != .meet && browserBundleIDs.contains(bundleID)
    }

    /// "Meet - abc-defg-hij", optionally followed by the browser's own suffix
    /// (" - Google Chrome"). The meeting code is three lowercase letter groups (3-4-3).
    public static func isMeetTitle(_ title: String) -> Bool {
        isPlainTitle(title) && matches(title, #"\AMeet [-–] [a-z]{3}-[a-z]{4}-[a-z]{3}( [-–—] .*)?\z"#)
    }

    /// discord.com in a browser: "Discord | #general | Server" or "Friends - Discord" ("(2) " for unread
    /// messages first), optionally followed by the browser's own suffix (" - Google Chrome").
    public static func isDiscordTitle(_ title: String) -> Bool {
        isPlainTitle(title)
            && matches(title, #"\A(\(\d{1,4}\) )?(• )?(Discord \| .+|.+ [-–] Discord|Discord)( [-–—] [^-–—|]+)?\z"#)
    }

    /// Bounded and without control characters (security.md 5.20: titles are untrusted).
    private static func isPlainTitle(_ title: String) -> Bool {
        title.utf8.count <= maxTitleBytes
            && !title.unicodeScalars.contains(where: { CharacterSet.controlCharacters.contains($0) })
    }

    private static func matches(_ title: String, _ pattern: String) -> Bool {
        title.range(of: pattern, options: .regularExpression) != nil
    }

    // MARK: Keys

    /// The fixed keys a meeting key sends, aimed at `bundleID` (the meeting app or, for Meet, the
    /// browser). Nil: no shortcut; DeckHost presses the app's own button through Accessibility
    /// instead, or the key does nothing. `share` only ever stops a running share: with `sharing`
    /// not `true` it returns nil, because the same shortcut would start one (security.md 5.20).
    /// The caller must pass a state read right before the press, never a cached one.
    public static func shortcut(_ key: MeetingKey, app: MeetingApp, bundleID: String,
                                sharing: Bool?) -> KeyboardShortcut? {
        if key == .share && sharing != true { return nil }
        if isWeb(app, bundleID: bundleID) { return nil }
        guard let (code, mods) = keys[app]?[key] else { return nil }
        return KeyboardShortcut(keyCode: code, modifiers: mods, bundleID: bundleID)
    }

    // kVK codes: A 0, S 1, D 2, H 4, V 9, E 14, Y 16, O 31, K 40, M 46.
    private static let keys: [MeetingApp: [MeetingKey: (Int, Set<KeyboardShortcut.Modifier>)]] = [
        .zoom: [.mic: (0, [.command, .shift]), .camera: (9, [.command, .shift]), .hand: (16, [.option]),
                .share: (1, [.command, .shift])],
        .teams: [.mic: (46, [.command, .shift]), .camera: (31, [.command, .shift]),
                 .hand: (40, [.command, .shift]), .leave: (4, [.command, .shift])],
        .meet: [.mic: (2, [.command]), .camera: (14, [.command]), .hand: (4, [.control, .command])],
        // Discord's own shortcuts work only while it is in front; the fallback brings it forward.
        // `hand` is Deafen there. No camera, stream or disconnect shortcut: those are AX presses.
        .discord: [.mic: (46, [.command, .shift]), .hand: (2, [.command, .shift])],
    ]

    // MARK: State from labels

    /// The call state from the app's Accessibility labels (Zoom: the "Meeting" menu items; Teams and
    /// Meet: the call window's button titles and descriptions). Nil when no in-call label is found,
    /// so a lobby or a closed meeting shows no meeting page. English labels only for now; any other
    /// label is ignored and the value stays nil (unknown). Discord also has Turkish labels.
    ///
    /// `checked` (same order as `labels`, may be shorter) is the element's on/off value when it is a
    /// switch (`AXValue` of a checkbox): Discord's Mute and Deafen may keep one label and flip only that
    /// value. A label in `switchTable` with a value is read from the value; otherwise from the label.
    public static func state(app: MeetingApp, labels: [String], checked: [Bool?] = []) -> MeetingState? {
        var seen: [Field: Set<Bool>] = [:]
        var inCall = false
        let markers = inCallMarkers[app] ?? []
        for (i, raw) in labels.prefix(maxLabels).enumerated() {
            guard let label = normalized(raw) else { continue }
            if markers.contains(label) { inCall = true }
            if let (field, value) = meaning(label, app: app, checked: i < checked.count ? checked[i] : nil) {
                seen[field, default: []].insert(value)
            }
        }
        guard inCall else { return nil }
        func value(_ f: Field) -> Bool? {
            guard let s = seen[f], s.count == 1 else { return nil }
            return s.first
        }
        // A share is running only while a "stop" label is shown; no stop label in a call = not sharing.
        let sharing: Bool? = seen[.sharing].map { $0.count == 1 ? $0.first : nil } ?? false
        return MeetingState(app: app, mic: value(.mic), camera: value(.camera), hand: value(.hand),
                            sharing: sharing, deafened: app == .discord ? value(.deafen) : nil)
    }

    private enum Field { case mic, camera, hand, sharing, deafen }

    /// A normalized label's field and value: from the switch value when there is one, else the label.
    private static func meaning(_ label: String, app: MeetingApp, checked: Bool?) -> (Field, Bool)? {
        if let checked, let (field, whenChecked) = switchTable[app]?[label] {
            return (field, checked ? whenChecked : !whenChecked)
        }
        return labelTable[app]?[label]
    }

    /// The call state of one window, only if it is the call window. Teams shows "Leave" in chat
    /// and team windows too, so a Teams window counts only with its mic button in the same
    /// window; otherwise a Leave press could leave a group chat (security.md 5.20). Discord counts
    /// only with both its Mute and Deafen buttons, so a "Disconnect" elsewhere (a linked account in
    /// Settings) is never taken for a voice channel.
    public static func callWindowState(app: MeetingApp, labels: [String],
                                       checked: [Bool?] = []) -> MeetingState? {
        guard let state = state(app: app, labels: labels, checked: checked) else { return nil }
        if app == .teams {
            let hasMic = labels.prefix(maxLabels).contains { label in
                if case .state(.mic, _)? = classify(label, app: .teams) { return true }
                return false
            }
            guard hasMic else { return nil }
        }
        if app == .discord {
            var mic = false, deafen = false
            for label in labels.prefix(maxLabels) {
                switch classify(label, app: .discord) {
                case .state(.mic, _)?: mic = true
                case .state(.hand, _)?: deafen = true
                default: break
                }
            }
            guard mic && deafen else { return nil }
        }
        return state
    }

    /// The meaning of one label, from the same fixed tables as `state`. Discord's Deafen is the `hand` key.
    public static func classify(_ raw: String, app: MeetingApp, checked: Bool? = nil) -> MeetingLabel? {
        guard let label = normalized(raw) else { return nil }
        if leaveLabels[app]?.contains(label) == true { return .leave }
        guard let (field, value) = meaning(label, app: app, checked: checked) else { return nil }
        switch field {
        case .mic: return .state(.mic, value)
        case .camera: return .state(.camera, value)
        case .hand, .deafen: return .state(.hand, value)
        case .sharing: return .state(.share, value)
        }
    }

    /// Which of `labels` (as read, in order) DeckHost presses for `key`: the app's own menu item or
    /// button, so nothing comes to the front. Share presses only a "stop" label, never a start one
    /// (security.md 5.20). Nil: no such label; DeckHost falls back to `shortcut`, or does nothing.
    public static func pressIndex(_ key: MeetingKey, app: MeetingApp, labels: [String],
                                  checked: [Bool?] = []) -> Int? {
        for (i, raw) in labels.prefix(maxLabels).enumerated() {
            switch (key, classify(raw, app: app, checked: i < checked.count ? checked[i] : nil)) {
            case (.leave, .leave?): return i
            case (.share, .state(.share, true)?): return i
            case (.mic, .state(.mic, _)?), (.camera, .state(.camera, _)?), (.hand, .state(.hand, _)?): return i
            default: continue
            }
        }
        return nil
    }

    /// Lowercased, trimmed, without a trailing shortcut hint such as " (⌘ + d)". Nil when too long.
    static func normalized(_ raw: String) -> String? {
        guard raw.utf8.count <= maxLabelBytes else { return nil }
        var s = raw
        if let r = s.range(of: " (") { s = String(s[..<r.lowerBound]) }
        s = s.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return s.isEmpty ? nil : s
    }

    /// Label -> (field, value). The label names the action, so "mute audio" means the mic is open.
    private static let labelTable: [MeetingApp: [String: (Field, Bool)]] = [
        .zoom: [
            "mute audio": (.mic, true), "unmute audio": (.mic, false),
            "stop video": (.camera, true), "start video": (.camera, false),
            "lower hand": (.hand, true), "raise hand": (.hand, false),
            "stop share": (.sharing, true), "start share": (.sharing, false),
            // Zoom web client (aria labels; not yet checked on a device, unknown labels stay nil).
            "mute my microphone": (.mic, true), "unmute my microphone": (.mic, false),
            "stop my video": (.camera, true), "start my video": (.camera, false),
            "stop sharing": (.sharing, true),
        ],
        .teams: [
            "mute mic": (.mic, true), "unmute mic": (.mic, false),
            "turn camera off": (.camera, true), "turn camera on": (.camera, false),
            "lower hand": (.hand, true), "raise hand": (.hand, false),
            "lower your hand": (.hand, true), "raise your hand": (.hand, false),
            "stop sharing": (.sharing, true), "stop presenting": (.sharing, true),
        ],
        .meet: [
            "turn off microphone": (.mic, true), "turn on microphone": (.mic, false),
            "turn off camera": (.camera, true), "turn on camera": (.camera, false),
            "lower hand": (.hand, true), "raise hand": (.hand, false),
            "stop presenting": (.sharing, true),
        ],
        // Discord's voice panel (aria labels), English and Turkish. Checked on Discord 2026-12 (Turkish):
        // Mute "Sustur" and Deafen "Sağırlaştır" are switches with a fixed label (`switchTable`),  // tr-ok
        // Disconnect is "Bağlantıyı Kes"; the camera and stream toggles had no label, so they stay  // tr-ok
        // unknown until Discord labels them. The other entries are kept for other versions.
        .discord: [
            "mute": (.mic, true), "unmute": (.mic, false),
            "deafen": (.deafen, false), "undeafen": (.deafen, true),
            "turn off camera": (.camera, true), "turn on camera": (.camera, false),
            "stop streaming": (.sharing, true), "share your screen": (.sharing, false),
            "sustur": (.mic, true), "susturmayı kaldır": (.mic, false),  // tr-ok
            "sağırlaştır": (.deafen, false), "sağırlaştırmayı kaldır": (.deafen, true),  // tr-ok
            "kamerayı kapat": (.camera, true), "kamerayı aç": (.camera, false),  // tr-ok
            "yayını durdur": (.sharing, true), "ekranını paylaş": (.sharing, false),  // tr-ok
        ],
    ]

    /// Labels of switches whose on/off value, not the label, gives the state: label -> (field, value
    /// when the switch is on). Discord's Mute switch on = mic muted; its Deafen switch on = deafened.
    private static let switchTable: [MeetingApp: [String: (Field, Bool)]] = [
        .discord: [
            "mute": (.mic, false), "sustur": (.mic, false),
            "deafen": (.deafen, true), "sağırlaştır": (.deafen, true),  // tr-ok
        ],
    ]

    /// The button or menu item that leaves the call.
    private static let leaveLabels: [MeetingApp: Set<String>] = [
        .zoom: ["leave meeting", "leave"],
        .teams: ["leave", "hang up"],
        .meet: ["leave call"],
        .discord: ["disconnect", "bağlantıyı kes"],  // tr-ok
    ]

    /// A label that only exists during a call. Zoom's "Meeting" menu has the audio item only in a call.
    private static let inCallMarkers: [MeetingApp: Set<String>] = [
        .zoom: ["mute audio", "unmute audio", "mute my microphone", "unmute my microphone"],
        .teams: ["leave", "hang up"],
        .meet: ["leave call"],
        // Mute and Deafen are always shown in Discord; Disconnect only while in a voice channel.
        .discord: ["disconnect", "bağlantıyı kes"],  // tr-ok
    ]
}

// MARK: - Meeting page (protocol.md 7.5, security.md 5.20)

/// Text on the meeting keys.
public enum MeetingText {
    /// The page's title, and the App tab's name before a call.
    public static let page = "Meeting"
    public static let mic = "Mic"
    public static let camera = "Camera"
    public static let hand = "Raise Hand"
    public static let share = "Stop Sharing"
    public static let leave = "Leave"
    /// Discord: the `hand` key deafens and the leave key disconnects from the voice channel.
    public static let deafen = "Deafen"
    public static let disconnect = "Disconnect"
    public static let unknown = "Unknown"
    public static let noCall = "No call"
}

extension HostConfig {
    public var hasMeetingPage: Bool { pages.contains { $0.dynamic == .meeting } }
}

extension HostCore {
    /// One meeting key: `active` is the app's state (mic open, camera on, hand up, sharing), nil
    /// when unknown; the badge says "Unknown" then. Share is enabled only while a share runs.
    func meetingControl(_ key: MeetingKey) -> DynamicControl {
        let discord = meeting?.state.app == .discord
        let titles: [MeetingKey: String] = [.mic: MeetingText.mic, .camera: MeetingText.camera,
                                            .hand: discord ? MeetingText.deafen : MeetingText.hand,
                                            .share: MeetingText.share,
                                            .leave: discord ? MeetingText.disconnect : MeetingText.leave]
        let title = titles[key]
        guard let call = meeting else {
            return DynamicControl(state: ControlState(title: title, badge: MeetingText.noCall, enabled: false),
                                  behavior: .none)
        }
        guard grantedPermissions.contains(.accessibility) else {
            return DynamicControl(state: ControlState(title: title, badge: Self.permissionBadge, enabled: false),
                                  behavior: .none)
        }
        let on: Bool?
        switch key {
        case .mic: on = call.state.mic
        case .camera: on = call.state.camera
        case .hand: on = discord ? call.state.deafened : call.state.hand
        case .share: on = call.state.sharing
        case .leave: on = nil
        }
        // Discord's camera toggle has no label to find or press and no shortcut: off until one is read.
        let enabled = (key != .share || on == true) && !(discord && key == .camera && on == nil)
        let badge = key != .leave && on == nil ? MeetingText.unknown : nil
        return DynamicControl(state: ControlState(title: title, badge: badge, enabled: enabled, active: on),
                              behavior: .meeting(key))
    }
}
