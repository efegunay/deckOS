import Foundation

/// An SF Symbol on a round plate, the icon of a key that does not open an app
/// (protocol.md 7.4). The host picks it from the action kind and sends it as a PNG like an app
/// icon; the remote only ever sees the image, never the symbol name or the action (K1).
public struct KeySymbol: Codable, Hashable, Sendable {
    /// A system color: the host fills the round plate with it (DeckHost `AppIcons`).
    public enum Tint: String, Codable, Sendable, CaseIterable {
        case blue, gray, green, indigo, orange, pink, purple, red, teal
    }

    /// SF Symbol name; only names from `KeySymbols.all` are ever rendered.
    public let name: String
    public let tint: Tint

    public init(_ name: String, _ tint: Tint) {
        self.name = name
        self.tint = tint
    }
}

/// Which symbol a key shows, by what it does. A fixed table: no config field (decision
/// 2026-12-10), so a config cannot name arbitrary symbols.
public enum KeySymbols {
    static let back = KeySymbol("chevron.backward", .gray)
    static let forward = KeySymbol("chevron.forward", .gray)
    static let more = KeySymbol("ellipsis", .gray)
    static let page = KeySymbol("square.grid.2x2.fill", .blue)
    static let link = KeySymbol("link", .blue)
    static let command = KeySymbol("command", .gray)
    static let shortcut = KeySymbol("wand.and.stars", .pink)
    static let speaker = KeySymbol("speaker.wave.2.fill", .blue)
    static let speakerMuted = KeySymbol("speaker.slash.fill", .gray)
    static let output = KeySymbol("hifispeaker.fill", .teal)
    static let playPause = KeySymbol("playpause.fill", .pink)
    static let next = KeySymbol("forward.fill", .pink)
    static let previous = KeySymbol("backward.fill", .pink)
    static let volumeUp = KeySymbol("speaker.wave.3.fill", .pink)
    static let volumeDown = KeySymbol("speaker.wave.1.fill", .pink)
    static let mediaMute = KeySymbol("speaker.slash.fill", .pink)
    static let shutDown = KeySymbol("power", .red)
    static let restart = KeySymbol("arrow.clockwise", .orange)
    static let logOut = KeySymbol("rectangle.portrait.and.arrow.right", .orange)
    static let quitAll = KeySymbol("xmark.square.fill", .red)
    static let sleep = KeySymbol("moon.fill", .indigo)
    static let lock = KeySymbol("lock.fill", .gray)
    static let shell = KeySymbol("terminal.fill", .gray)
    static let appleScript = KeySymbol("applescript.fill", .gray)
    static let front = KeySymbol("macwindow", .blue)
    static let quit = KeySymbol("xmark", .red)
    static let display = KeySymbol("display", .teal)
    static let claudeReply = KeySymbol("text.bubble.fill", .orange)
    static let claudeTarget = KeySymbol("arrow.triangle.2.circlepath", .orange)
    static let claudeNewSession = KeySymbol("plus.bubble.fill", .orange)
    static let obsScene = KeySymbol("rectangle.on.rectangle", .purple)
    static let record = KeySymbol("record.circle", .red)
    static let recordPause = KeySymbol("pause.circle.fill", .orange)
    static let stream = KeySymbol("dot.radiowaves.left.and.right", .red)
    static let camera = KeySymbol("web.camera.fill", .teal)
    static let mic = KeySymbol("mic.fill", .blue)
    static let micMuted = KeySymbol("mic.slash.fill", .gray)
    static let midi = KeySymbol("pianokeys", .indigo)
    static let osc = KeySymbol("antenna.radiowaves.left.and.right", .teal)

    /// Every symbol a key can show; DeckHost renders these once at launch.
    public static let all: [KeySymbol] = [
        back, forward, more, page, link, command, shortcut, speaker, speakerMuted, output, playPause,
        next, previous, volumeUp, volumeDown, mediaMute, shutDown, restart, logOut, quitAll, sleep, lock,
        shell, appleScript, front, quit, display, obsScene, record, recordPause, stream, camera, mic, micMuted,
        midi, osc, claudeReply, claudeTarget, claudeNewSession,
    ]

    /// The symbol of a config key. Nil for `app.open`: that key shows the app's own icon.
    /// - Parameter muted: for mute actions, whether the target is muted now.
    public static func symbol(for action: Action, muted: Bool = false) -> KeySymbol? {
        switch action {
        case .openApp: return nil
        case .openURL: return link
        case .keyboardShortcut: return command
        case .appleShortcut: return shortcut
        case .mediaKey(let key):
            switch key {
            case .playPause: return playPause
            case .next: return next
            case .previous: return previous
            case .volumeUp: return volumeUp
            case .volumeDown: return volumeDown
            case .mute: return mediaMute
            }
        case .systemVolume, .mixrAppVolume, .mixrOutputVolume: return speaker
        // The host does not follow the Mac's own mute state: a fixed "mute" symbol.
        case .systemMute: return speakerMuted
        case .mixrAppMute, .mixrOutputMute: return muted ? speakerMuted : speaker
        case .mixrAppOutput: return output
        case .mixrInputMute: return muted ? micMuted : mic
        case .mixrInputTalk: return mic
        case .page(let target):
            switch target {
            case .go: return page
            case .back, .previous: return back
            case .next: return forward
            }
        case .system(let a):
            switch a {
            case .shutDown: return shutDown
            case .restart: return restart
            case .logOut: return logOut
            case .quitAllApps: return quitAll
            case .sleep: return sleep
            case .lockScreen: return lock
            }
        case .shell: return shell
        case .appleScript: return appleScript
        case .claudeReply: return claudeReply
        case .claudeTarget: return claudeTarget
        case .claudeCompose: return claudeReply
        case .claudeNewSession: return claudeNewSession
        case .obs(let a):
            switch a {
            case .scene: return obsScene
            case .record: return record
            case .recordPause: return recordPause
            case .stream: return stream
            case .virtualCam: return camera
            case .inputMute: return muted ? micMuted : mic
            }
        case .midi: return midi
        case .osc: return osc
        }
    }
}
