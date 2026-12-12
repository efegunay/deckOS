import Foundation

// Meeting keys for Zoom, Microsoft Teams and Google Meet (security.md 5.20, config.md "Meetings").
// DeckHost reads the meeting app's own Accessibility labels (menu items, buttons) and the browser
// window title. Both are untrusted: they are bounded, matched against fixed tables, and only
// booleans and the app id leave this file. No title, label or participant name reaches the remote.

/// A supported meeting app.
public enum MeetingApp: String, Codable, Sendable, CaseIterable {
    case zoom, teams, meet
}

/// A meeting key on the remote (direction B: five equal keys). There is deliberately no
/// "start sharing" key: choosing what to share happens on the Mac (security.md 5.20).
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

    public init(app: MeetingApp, mic: Bool? = nil, camera: Bool? = nil, hand: Bool? = nil,
                sharing: Bool? = nil) {
        self.app = app
        self.mic = mic
        self.camera = camera
        self.hand = hand
        self.sharing = sharing
    }
}

public enum Meeting {
    public static let zoomBundleID = "us.zoom.xos"
    /// New Teams first, then classic Teams.
    public static let teamsBundleIDs: [String] = ["com.microsoft.teams2", "com.microsoft.teams"]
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

    /// The meeting app a frontmost (or remembered) app is, if any. Zoom and Teams by bundle ID;
    /// Meet only for a known browser whose window title is a Meet call title. Whether a call is
    /// running is decided later from the labels (`state`).
    public static func app(bundleID: String, windowTitle: String?) -> MeetingApp? {
        if bundleID == zoomBundleID { return .zoom }
        if teamsBundleIDs.contains(bundleID) { return .teams }
        if browserBundleIDs.contains(bundleID), let windowTitle, isMeetTitle(windowTitle) { return .meet }
        return nil
    }

    /// "Meet - abc-defg-hij", optionally followed by the browser's own suffix
    /// (" - Google Chrome"). The meeting code is three lowercase letter groups (3-4-3).
    public static func isMeetTitle(_ title: String) -> Bool {
        guard title.utf8.count <= maxTitleBytes,
              !title.unicodeScalars.contains(where: { CharacterSet.controlCharacters.contains($0) })
        else { return false }
        return title.range(of: #"\AMeet [-–] [a-z]{3}-[a-z]{4}-[a-z]{3}( [-–—] .*)?\z"#,
                           options: .regularExpression) != nil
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
    ]

    // MARK: State from labels

    /// The call state from the app's Accessibility labels (Zoom: the "Meeting" menu items; Teams and
    /// Meet: the call window's button titles and descriptions). Nil when no in-call label is found,
    /// so a lobby or a closed meeting shows no meeting page. English labels only for now; any other
    /// label is ignored and the value stays nil (unknown).
    public static func state(app: MeetingApp, labels: [String]) -> MeetingState? {
        var seen: [Field: Set<Bool>] = [:]
        var inCall = false
        let table = labelTable[app] ?? [:]
        let markers = inCallMarkers[app] ?? []
        for raw in labels.prefix(maxLabels) {
            guard let label = normalized(raw) else { continue }
            if markers.contains(label) { inCall = true }
            if let (field, value) = table[label] { seen[field, default: []].insert(value) }
        }
        guard inCall else { return nil }
        func value(_ f: Field) -> Bool? {
            guard let s = seen[f], s.count == 1 else { return nil }
            return s.first
        }
        // A share is running only while a "stop" label is shown; no stop label in a call = not sharing.
        let sharing: Bool? = seen[.sharing].map { $0.count == 1 ? $0.first : nil } ?? false
        return MeetingState(app: app, mic: value(.mic), camera: value(.camera), hand: value(.hand),
                            sharing: sharing)
    }

    private enum Field { case mic, camera, hand, sharing }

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
    ]

    /// A label that only exists during a call. Zoom's "Meeting" menu has the audio item only in a call.
    private static let inCallMarkers: [MeetingApp: Set<String>] = [
        .zoom: ["mute audio", "unmute audio"],
        .teams: ["leave", "hang up"],
        .meet: ["leave call"],
    ]
}
