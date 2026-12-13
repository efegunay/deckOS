import Foundation

// Ableton Live's Session clips on the Ableton Live page (config.md "Ableton Live Mixer", protocol.md 7.5,
// security.md 5.13): eight tracks (the mixer's group) by five scenes, a scene column and stop keys. A press
// fires a clip or scene that is already in Live; nothing is made, deleted or renamed. Live reports only
// the window deckOS last asked for, so a large set costs no more than eight by five.

public enum AbletonClips {
    /// Scenes shown together.
    public static let perPage = 5
    /// Scenes 1-64; scene s is 0-based on the wire.
    public static let scenes = 64
    /// On `AbletonTransport.channel`. A clip is two messages: its track, then its scene.
    static let trackCC = 112
    static let fireCC = 113
    /// Value: the scene to launch.
    static let sceneCC = 114
    /// Value: the track whose clips stop.
    static let stopTrackCC = 115
    /// Any value: stop every clip.
    static let stopAllCC = 116
    /// The window Live reports: first track group (value: group), then first scene (value: scene).
    static let windowGroupCC = 117
    static let windowSceneCC = 118
    static let lastCC = windowSceneCC
}

/// One clip slot as Live reported it.
public struct AbletonClip: Equatable, Sendable {
    public var name: String
    public var color: UInt32
    public var playing: Bool
    /// Waiting for the next launch quantum.
    public var queued: Bool
    public var recording: Bool
}

/// The part of the Session view Live reports, host-wide: the last one a connection asked for.
public struct AbletonWindow: Equatable, Sendable {
    public var group = 0
    public var scene = 0
}

/// Live's clips and scenes as deckOS knows them, keyed by track (1-64) and scene (0-63).
public struct AbletonSession: Equatable, Sendable {
    public struct Slot: Hashable, Sendable {
        public var track: Int
        public var scene: Int
    }

    var clips: [Slot: AbletonClip] = [:]
    var sceneNames: [Int: String] = [:]
    var sceneColors: [Int: UInt32] = [:]
    var sceneQueued: Set<Int> = []
    /// Scenes in Live; all of them until Live says.
    var sceneCount: Int?
    /// The window Live last said it reports; nil until it says.
    var liveWindow: AbletonWindow?

    /// Clips and scenes of a window no longer reported; the scene count stays.
    mutating func clearWindow() {
        clips = [:]
        sceneNames = [:]
        sceneColors = [:]
        sceneQueued = []
    }

    var scenes: Int { min(AbletonClips.scenes, sceneCount ?? AbletonClips.scenes) }

    func sceneTitle(_ scene: Int) -> String {
        if let name = sceneNames[scene], !name.isEmpty { return name }
        return "\(scene + 1)"
    }
}

extension AbletonFeedback {
    /// 5, track, scene, flags (has clip, playing, queued, recording), RGB and name as hex digits;
    /// 6, scene, flags (queued), RGB and name as hex digits; 7 and the number of scenes.
    static func sessionMessage(_ kind: UInt8, _ body: [UInt8]) -> Event? {
        switch kind {
        case 5:
            guard body.count >= 3, (1...AbletonLive.tracks).contains(Int(body[0])), Int(body[1]) < AbletonClips.scenes
            else { return nil }
            let slot = AbletonSession.Slot(track: Int(body[0]), scene: Int(body[1]))
            let flags = body[2]
            guard flags & 1 != 0 else { return .clip(slot, nil) }
            guard let bytes = hex(body.dropFirst(3)), bytes.count >= 3 else { return nil }
            return .clip(slot, AbletonClip(name: name(bytes.dropFirst(3)), color: color(bytes),
                                           playing: flags & 2 != 0, queued: flags & 4 != 0, recording: flags & 8 != 0))
        case 6:
            guard body.count >= 2, Int(body[0]) < AbletonClips.scenes, let bytes = hex(body.dropFirst(2)),
                  bytes.count >= 3 else { return nil }
            return .scene(Int(body[0]), name: name(bytes.dropFirst(3)), color: color(bytes), queued: body[1] & 1 != 0)
        case 7:
            // The count, then the window Live reports.
            guard body.count == 3, Int(body[1]) < AbletonLive.groups, Int(body[2]) < AbletonClips.scenes else {
                return nil
            }
            return .sceneCount(Int(body[0]), window: AbletonWindow(group: Int(body[1]), scene: Int(body[2])))
        default:
            return detailMessage(kind, body)
        }
    }

    static func color(_ bytes: [UInt8]) -> UInt32 { bytes.prefix(3).reduce(0) { $0 << 8 | UInt32($1) } }
}

extension HostCore {
    func applyAbleton(_ event: AbletonFeedback.Event, to session: inout AbletonSession) {
        // Only clips and scenes inside the window asked for, once Live reports that window (security.md 5.13):
        // a stale window, a restarted Live or a sender filling other slots changes nothing.
        let window = abletonWindow
        let first = window.group * AbletonLive.perGroup + 1
        let tracks = first..<(first + AbletonLive.perGroup)
        let scenes = window.scene..<(window.scene + AbletonClips.perPage)
        switch event {
        case .clip(let slot, _):
            guard session.liveWindow == window, tracks.contains(slot.track), scenes.contains(slot.scene) else {
                return
            }
        case .scene(let scene, _, _, _):
            guard session.liveWindow == window, scenes.contains(scene) else { return }
        default: break
        }
        switch event {
        case .clip(let slot, let clip): session.clips[slot] = clip
        case .scene(let scene, let name, let color, let queued):
            session.sceneNames[scene] = name
            session.sceneColors[scene] = color
            if queued { session.sceneQueued.insert(scene) } else { session.sceneQueued.remove(scene) }
        case .sceneCount(let count, let reported):
            session.sceneCount = count
            if session.liveWindow != reported { session.clearWindow() }
            session.liveWindow = reported
            // A smaller set: the scenes asked for may be gone. Ask for the last page there is instead.
            let last = max(0, session.scenes - 1) / AbletonClips.perPage * AbletonClips.perPage
            if abletonWindow.scene > last {
                abletonWindow.scene = last
                abletonWantsWindow = true
                session.clearWindow()
            }
        default: break
        }
    }

    /// The first scene a connection shows, kept inside Live's scenes.
    func abletonSceneOffset(_ view: DynamicView) -> Int {
        let last = max(0, abletonSession.scenes - 1)
        return min(max(0, view.abletonScene), last / AbletonClips.perPage * AbletonClips.perPage)
    }

    /// The window Live reports, as the messages that ask for it.
    public func abletonWindowMessages() -> [OutputMessage] {
        let channel = 0xB0 | UInt8(AbletonTransport.channel - 1)
        return [.midi([channel, UInt8(AbletonClips.windowGroupCC), UInt8(abletonWindow.group)]),
                .midi([channel, UInt8(AbletonClips.windowSceneCC), UInt8(abletonWindow.scene)])]
    }

    /// A connection now shows another part: Live reports that one from now on.
    func showAbletonWindow(_ view: DynamicView) -> [OutputMessage] {
        let window = AbletonWindow(group: view.abletonGroup % ableton.groupCount, scene: abletonSceneOffset(view))
        guard window != abletonWindow else { return [] }
        abletonWindow = window
        // What Live reported was for the old window: no stale clips until it reports this one.
        abletonSession.clearWindow()
        return abletonWindowMessages()
    }

    /// Clips, scenes and stop keys of the Ableton page (protocol.md 7.5).
    func abletonSessionControl(_ slot: DynamicSlot, view: DynamicView) -> DynamicControl {
        let hidden = DynamicControl(state: ControlState(enabled: false, hidden: true), behavior: .none)
        let enabled = supportedActions.contains(.midiCC)
        let first = abletonSceneOffset(view)
        let session = abletonSession
        func track(_ strip: Int) -> Int? {
            let t = (view.abletonGroup % ableton.groupCount) * AbletonLive.perGroup + strip + 1
            return t <= ableton.trackCount ? t : nil
        }
        // A window Live does not report now (another remote asked for another one): its slots are unknown, not
        // empty. A press asks for this window again and launches nothing.
        let shown = AbletonWindow(group: view.abletonGroup % ableton.groupCount, scene: first)
        let reported = abletonWindow == shown && session.liveWindow == shown
        let unknown = DynamicControl(state: ControlState(enabled: enabled, subtitle: "unknown"),
                                     behavior: .abletonRefresh)
        switch slot {
        case .abletonClip(let strip, let row):
            let scene = first + row
            guard let t = track(strip), scene < session.scenes else { return hidden }
            guard reported else { return unknown }
            guard let clip = session.clips[AbletonSession.Slot(track: t, scene: scene)] else {
                // An empty slot stops the track's clip, or records into it when the track is armed.
                let armed = ableton.isOn(.arm, t)
                return DynamicControl(state: ControlState(enabled: enabled, subtitle: armed ? "armed" : nil),
                                      behavior: .abletonClip(track: t, scene: scene))
            }
            let status = clip.recording ? "recording" : clip.queued ? "queued" : nil
            return DynamicControl(
                state: ControlState(title: clip.name, enabled: enabled, subtitle: status,
                                    active: clip.playing || clip.recording ? true : nil, color: clip.color),
                behavior: .abletonClip(track: t, scene: scene))
        case .abletonScene(let row):
            let scene = first + row
            guard scene < session.scenes else { return hidden }
            guard reported else {
                return DynamicControl(state: ControlState(title: "\(scene + 1)", enabled: enabled, subtitle: "unknown"),
                                      behavior: .abletonRefresh)
            }
            return DynamicControl(
                state: ControlState(title: session.sceneTitle(scene), enabled: enabled,
                                    subtitle: session.sceneQueued.contains(scene) ? "queued" : nil,
                                    color: session.sceneColors[scene]),
                behavior: .abletonScene(scene))
        case .abletonStopTrack(let strip):
            guard let t = track(strip) else { return hidden }
            let playing = session.clips.contains { $0.key.track == t && $0.value.playing }
            return DynamicControl(state: ControlState(title: "Stop", enabled: enabled, active: playing ? true : nil),
                                  behavior: .abletonStopTrack(t))
        case .abletonStopAll:
            return DynamicControl(state: ControlState(title: "Stop All", enabled: enabled), behavior: .abletonStopAll)
        case .abletonScenes(let up):
            // Its title is the range shown, on both keys.
            let last = min(first + AbletonClips.perPage, session.scenes)
            let can = up ? first > 0 : first + AbletonClips.perPage < session.scenes
            let title = last > first ? "\(first + 1)-\(last)" : "-"
            return DynamicControl(state: ControlState(title: title, enabled: can),
                                  behavior: .abletonScenes(up: up))
        default:
            return hidden
        }
    }

    func fireAbletonClip(track: Int, scene: Int) -> [OutputMessage] {
        let channel = 0xB0 | UInt8(AbletonTransport.channel - 1)
        return [.midi([channel, UInt8(AbletonClips.trackCC), UInt8(track)]),
                .midi([channel, UInt8(AbletonClips.fireCC), UInt8(scene)])]
    }

    func abletonSessionMessage(_ cc: Int, _ value: Int) -> [OutputMessage] {
        [.midi([0xB0 | UInt8(AbletonTransport.channel - 1), UInt8(cc), UInt8(value)])]
    }
}
