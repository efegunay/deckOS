import Foundation

/// What one connection sees on dynamic pages (protocol.md 7.5): menu targets bound when the
/// menu was opened, and the "More ›" group shown. Per connection, like the page.
public struct DynamicView: Equatable, Sendable {
    public var appMenuTarget: RunningApp?
    /// Mixr app ID of the audio menu.
    public var audioMenuTarget: String?
    /// Display IDs and device UIDs as they were when the menu opened, so a key keeps pointing
    /// at the display or device it showed even if the lists reorder (protocol.md 7.5).
    public var appMenuDisplays: [UInt32] = []
    public var audioMenuDevices: [String] = []
    public var appsGroup = 0
    public var audioGroup = 0
    public var flStudioGroup = 0
    /// The bank of sixteen pads the FL Studio Pads area shows.
    public var flStudioPadBank = 0
    public var abletonGroup = 0
    /// First scene of the Ableton page's clips (a multiple of `AbletonClips.perPage`).
    public var abletonScene = 0
    /// The connection shows the FL Studio Mixer: only then are its levels sent.
    var showsLevels = false
    /// The same for the Ableton Live Mixer.
    var showsAbletonLevels = false
    /// The same for the Logic Pro Mixer.
    var showsLogicLevels = false

    public init() {}
}

/// An app on the audio page: playing now (Mixr), or stopped but still open on the Mac.
public struct AudioEntry: Equatable, Sendable {
    public var appID: String
    public var name: String
    public var playing: Bool
    public var playback: PlaybackApp?
}

/// What pressing or dragging a dynamic control does.
public enum DynamicBehavior: Equatable, Sendable {
    case none
    case openAppMenu(RunningApp)
    case openAudioMenu(appID: String)
    case nextGroup(DynamicPageKind)
    case back
    /// Run on the Mac; then go back to the dynamic page if `thenBack`.
    case app(HostAppAction, thenBack: Bool)
    /// A Mixr action (key, fader or rotary). `binding` names what a drag is bound to.
    case mixr(Action, binding: String)
    /// A mixer track of FL Studio (0 = Master).
    case flStudioVolume(Int)
    case flStudioSwitch(FLStudioSwitch, Int)
    case flStudioTransport(FLStudioTransport)
    case flStudioSelect(Int)
    /// A value of the detail window, and its track.
    case flStudioParameter(FLStudioParameter, Int)
    case flStudioGroup(Int)
    /// A knob of the Plugin area (8: the last moved parameter), bound to its plug-in and parameter.
    case flStudioPluginKnob(Int, FLPluginTarget, param: Int)
    /// Puts the last moved parameter on a knob of this plug-in.
    case flStudioPluginLearn(Int, FLPluginTarget)
    /// Shows another plug-in of the selected channel or mixer track.
    case flStudioPluginTarget(FLPluginTarget)
    case flStudioPluginPreset(FLPluginTarget, next: Bool)
    /// A pad of the Pads area, bound to the channel and note it showed: held from `down` to `up` (FLStudioPads.swift).
    case flStudioPad(FLPad)
    case flStudioPadBank(Int)
    /// A field of an EQ band (FLStudioEQ.swift), bound to its plug-in: a fader, or the on/off key.
    case flStudioEQ(Int, FLEQField, FLPluginTarget)
    /// A setting of the whole EQ plug-in, bound to it: gain scale and output faders, bypass and auto gain keys.
    case flStudioEQGlobal(FLEQGlobal, FLPluginTarget)
    /// Held while the EQ page shows the spectrum (protocol.md 7.5, 9.2 `spectrum.*`).
    case flStudioEQSpectrum
    /// A meeting key (security.md 5.20).
    case meeting(MeetingKey)
    /// A mixer track of Ableton Live (0 = Master).
    case abletonVolume(Int)
    case abletonSwitch(FLStudioSwitch, Int)
    case abletonTransport(AbletonTransport)
    case abletonSelect(Int)
    case abletonGroup(Int)
    /// A clip slot (track 1-64, scene 0-63): fires the clip, or records or stops in an empty one.
    case abletonClip(track: Int, scene: Int)
    case abletonScene(Int)
    case abletonStopTrack(Int)
    case abletonStopAll
    /// The previous or next five scenes.
    case abletonScenes(up: Bool)
    /// A clip or scene of a window Live does not report now (another remote asked for another): asks for this
    /// connection's window again; nothing is launched.
    case abletonRefresh
    /// Pan, a send or a device of the track the detail window showed (AbletonDetail.swift).
    case abletonParameter(AbletonParameter, Int)
    /// A channel strip of Logic Pro's Mackie Control (0-7 in the shown bank, 8 Stereo Out).
    case logicVolume(Int)
    case logicPan(Int)
    case logicSwitch(FLStudioSwitch, Int)
    case logicSelect(Int)
    case logicTransport(LogicTransport)
    case logicGroup(Int)
    case finalCut(FinalCutKey)
}

public struct DynamicControl: Equatable, Sendable {
    public var state: ControlState
    public var behavior: DynamicBehavior

    /// Shown and pressable.
    public var isRunnable: Bool { state.enabled == true && state.hidden != true }

    /// An empty cell: not drawn, runs nothing.
    static let hidden = DynamicControl(state: ControlState(enabled: false, hidden: true), behavior: .none)
}

/// Text on generated controls.
public enum DynamicText {
    public static let back = "‹ Back"
    public static let more = "More ›"
    public static let front = "Bring to Front"
    public static let quit = "Quit"
    public static let gone = "Closed"
    public static let systemOutput = "System Output"
    public static let output = "Output"
    public static let mute = "Mute"
    public static let unmute = "Unmute"
    public static let playPause = "Play/Pause"
    public static let playing = "Playing"
    public static let selected = "Selected"
    public static let solo = "Solo"
    public static let arm = "Record Arm"
    public static let select = "Select"
    /// The Plugin area of the FL Studio page.
    public static let learn = "Learn"
    public static let channelRack = "Channel"
    public static let slot = "Slot"
    public static let nextPreset = "Next Preset"
    public static let previousPreset = "Previous Preset"
    public static let pan = "Pan"
    public static let stereoWidth = "Stereo Width"
    public static let flStudioSilent = "No signal from FL Studio"
    public static let abletonSilent = "No signal from Ableton Live"
    public static let logicSilent = "No signal from Logic Pro"
}

extension HostCore {
    static let finderBundleID = "com.apple.finder"

    /// Recomputes the app and audio slots after `desktop` or `mixr` changed.
    func refreshDynamicLists() {
        appSlots.update(desktop.apps.map(\.pid))
        let runningBundles = Set(desktop.apps.compactMap(\.bundleID))
        let runningPIDs = Set(desktop.apps.map(\.pid))
        for app in mixr.apps { audioKnown[app.appID] = (app.name, app.bundleID) }
        // Play/pause apps are listed while open, even before they play (config.md).
        for p in PlaybackApp.allCases where runningBundles.contains(p.bundleID) && audioKnown[p.bundleID] == nil {
            let name = desktop.apps.first { $0.bundleID == p.bundleID }?.name ?? p.bundleID
            audioKnown[p.bundleID] = (name, p.bundleID)
        }
        // A stopped app stays while it is open on the Mac.
        audioKnown = audioKnown.filter { id, known in
            if mixr.app(id) != nil { return true }
            if let bundle = known.bundleID { return runningBundles.contains(bundle) }
            if id.hasPrefix("pid:"), let pid = Int32(id.dropFirst(4)) { return runningPIDs.contains(pid) }
            return runningBundles.contains(id)
        }
        let playing = mixr.apps.map(\.appID)
        let stopped = audioKnown.keys.filter { mixr.app($0) == nil }.sorted()
        audioSlots.update(playing + stopped)
    }

    public func audioEntry(_ appID: String) -> AudioEntry? {
        guard let known = audioKnown[appID] else { return nil }
        let playback = PlaybackApp(rawValue: known.bundleID ?? appID)
        return AudioEntry(appID: appID, name: mixr.app(appID)?.name ?? known.name,
                          playing: mixr.app(appID) != nil, playback: playback)
    }

    /// Every generated control of the configured dynamic pages and their menus.
    var dynamicSlotList: [DynamicSlot] {
        DynamicPageKind.allCases.filter { kind in config.pages.contains { $0.dynamic == kind } }
            .flatMap { kind in
                DynamicLayout.slots(kind, menu: false, grid: grid).map(\.0)
                    + DynamicLayout.slots(kind, menu: true, grid: grid).map(\.0)
            }
    }

    public func dynamicSlot(_ controlID: String) -> DynamicSlot? { dynamicSlotsByID[controlID] }

    /// State and behavior of one generated control for one connection's view.
    public func dynamicControl(_ slot: DynamicSlot, view: DynamicView) -> DynamicControl {
        let hidden = DynamicControl.hidden
        func key(_ title: String?, badge: String? = nil, icon bundleID: String? = nil,
                 symbol: KeySymbol? = nil, enabled: Bool, _ behavior: DynamicBehavior) -> DynamicControl {
            // Icons by hash only (protocol.md 7.4): the app's icon, else the key's symbol.
            let hash = icons.iconHash(bundleID: bundleID) ?? icons.iconHash(symbol: symbol)
            return DynamicControl(state: ControlState(title: title, iconHash: hash, badge: badge,
                                                      enabled: enabled), behavior: behavior)
        }
        func group(_ kind: DynamicPageKind, count: Int) -> DynamicControl {
            guard count > 1 else { return hidden }
            let g = (kind == .apps ? view.appsGroup : view.audioGroup) % count
            return key(DynamicText.more, badge: "\(g + 1)/\(count)", symbol: KeySymbols.more, enabled: true,
                       .nextGroup(kind))
        }
        let appMenuTarget = view.appMenuTarget.flatMap(desktop.current)
        let accessibility = grantedPermissions.contains(.accessibility)

        switch slot {
        case .app(let i):
            let per = DynamicLayout.appSlots(grid)
            guard let pid = appSlots.item(group: view.appsGroup, index: i, perGroup: per),
                  let app = desktop.apps.first(where: { $0.pid == pid }) else { return hidden }
            return key(app.name, icon: app.bundleID, enabled: true, .openAppMenu(app))
        case .appsMore:
            return group(.apps, count: appSlots.groupCount(perGroup: DynamicLayout.appSlots(grid)))
        case .appMenuBack, .audioMenuBack:
            return key(DynamicText.back, symbol: KeySymbols.back, enabled: true, .back)

        case .appMenuTitle:
            let gone = view.appMenuTarget != nil && appMenuTarget == nil
            return key(view.appMenuTarget?.name ?? "—", badge: gone ? DynamicText.gone : nil,
                       icon: view.appMenuTarget?.bundleID, enabled: false, .none)
        case .appMenuFront:
            guard let app = appMenuTarget else {
                return key(DynamicText.front, symbol: KeySymbols.front, enabled: false, .none)
            }
            return key(DynamicText.front, symbol: KeySymbols.front, enabled: true,
                       .app(.activate(app), thenBack: false))
        case .appMenuQuit:
            // Finder cannot be quit the normal way (security.md 5.1). Quit is the one menu action
            // that goes back: the target is gone, the menu has nothing left to do (protocol.md 7.5).
            guard let app = appMenuTarget, app.bundleID != Self.finderBundleID else {
                return key(DynamicText.quit, symbol: KeySymbols.quit, enabled: false, .none)
            }
            return key(DynamicText.quit, symbol: KeySymbols.quit, enabled: true,
                       .app(.quit(app), thenBack: true))
        case .appMenuDisplay(let i):
            guard view.appMenuDisplays.indices.contains(i),
                  let display = desktop.displays.first(where: { $0.id == view.appMenuDisplays[i] }) else {
                return hidden
            }
            let title = "→ " + display.title
            let symbol = KeySymbols.display
            guard accessibility else {
                return key(title, badge: Self.permissionBadge, symbol: symbol, enabled: false, .none)
            }
            guard let app = appMenuTarget else { return key(title, symbol: symbol, enabled: false, .none) }
            return key(title, symbol: symbol, enabled: true,
                       .app(.moveWindows(app, to: display), thenBack: false))

        case .audioVolume(let c), .audioMute(let c), .audioMenu(let c):
            guard let appID = audioSlots.item(group: view.audioGroup, index: c,
                                              perGroup: DynamicLayout.audioColumns(grid)),
                  let entry = audioEntry(appID) else { return hidden }
            switch slot {
            case .audioVolume:
                var fader = mixrControl(.mixrAppVolume(appID: appID, step: nil), title: entry.name,
                                        binding: appID)
                if let app = icons.iconHash(bundleID: audioKnown[appID]?.bundleID) {
                    fader.state.iconHash = app
                }
                return fader
            case .audioMute:
                return mixrControl(.mixrAppMute(appID: appID), title: muteTitle(appID), binding: appID)
            default:
                let uid = mixr.app(appID)?.outputUID
                // An unknown device shows a generic title, never its UID (security.md 5.1).
                let device = uid.map { u in mixr.devices.first { $0.uid == u }?.name ?? DynamicText.output }
                return key(device ?? DynamicText.systemOutput, symbol: KeySymbols.output, enabled: true,
                           .openAudioMenu(appID: appID))
            }
        case .audioMaster:
            return mixrControl(.mixrOutputVolume(step: nil), title: mixr.output?.name ?? DynamicText.output,
                               binding: "output")
        case .audioMore:
            return group(.audio, count: audioSlots.groupCount(perGroup: DynamicLayout.audioColumns(grid)))

        case .audioMenuTitle:
            guard let id = view.audioMenuTarget, let entry = audioEntry(id) else {
                return key("—", badge: view.audioMenuTarget == nil ? nil : DynamicText.gone, enabled: false, .none)
            }
            return key(entry.name, badge: entry.playing ? nil : MixrAPI.notPlayingBadge,
                       icon: audioKnown[id]?.bundleID, enabled: false, .none)
        case .audioMenuPlayPause:
            guard let id = view.audioMenuTarget, let entry = audioEntry(id), let playback = entry.playback else {
                return hidden
            }
            let open = desktop.apps.contains { $0.bundleID == playback.bundleID }
            guard grantedPermissions.contains(.automation) else {
                return key(DynamicText.playPause, badge: Self.permissionBadge, symbol: KeySymbols.playPause,
                           enabled: false, .none)
            }
            return key(DynamicText.playPause, badge: entry.playing ? DynamicText.playing : nil,
                       symbol: KeySymbols.playPause, enabled: open,
                       .app(.playPause(playback), thenBack: false))
        case .audioMenuMute:
            guard let id = view.audioMenuTarget, audioEntry(id) != nil else {
                return key(DynamicText.mute, symbol: KeySymbols.speaker, enabled: false, .none)
            }
            return mixrControl(.mixrAppMute(appID: id), title: muteTitle(id), binding: id)
        case .audioMenuDevice(let i):
            guard let id = view.audioMenuTarget, audioEntry(id) != nil else { return hidden }
            let uid: String?
            let title: String
            if i == 0 {
                uid = nil
                title = DynamicText.systemOutput
            } else {
                guard view.audioMenuDevices.indices.contains(i - 1),
                      let device = mixr.devices.first(where: { $0.uid == view.audioMenuDevices[i - 1] }) else {
                    return hidden
                }
                uid = device.uid
                title = device.name
            }
            // The menu stays open; the "Selected" badge moves when Mixr reports the new output.
            var control = mixrControl(.mixrAppOutput(appID: id, outputUID: uid), title: title, binding: id)
            if let app = mixr.app(id), app.outputUID == uid { control.state.badge = DynamicText.selected }
            return control
        case .flStudioMaster, .flStudioMasterSwitch, .flStudioVolume, .flStudioSwitch, .flStudioGroup,
             .flStudioTransport, .flStudioMasterSelect, .flStudioSelect, .flStudioSelected, .flStudioDetail:
            return flStudioControl(slot, view: view)
        case .flStudioPlugin(let part):
            return flStudioPluginControl(part, view: view)
        case .flStudioPad(let part):
            return flStudioPadControl(part, view: view)
        case .meeting(let k):
            return meetingControl(k)
        case .abletonMaster, .abletonMasterSelect, .abletonVolume, .abletonSwitch, .abletonSelect,
             .abletonSelected, .abletonTransport, .abletonGroup, .abletonClip, .abletonScene, .abletonStopTrack,
             .abletonStopAll, .abletonScenes, .abletonDetail:
            return abletonControl(slot, view: view)
        case .logicMaster, .logicVolume, .logicPan, .logicSwitch, .logicSelect, .logicSelected, .logicTransport,
             .logicGroup:
            return logicControl(slot, view: view)
        case .finalCut(let k):
            return finalCutControl(k)
        }
    }

    private func muteTitle(_ appID: String) -> String {
        mixr.app(appID)?.muted == true ? DynamicText.unmute : DynamicText.mute
    }

    /// A control backed by a Mixr action: Mixr's value, badge and availability (protocol.md 9.3).
    private func mixrControl(_ action: Action, title: String, binding: String) -> DynamicControl {
        let display = mixr.display(for: action)
        let supported = supportedActions.contains(action.kind)
        var muted = false
        if case .mixrAppMute(let appID) = action { muted = mixr.app(appID)?.muted == true }
        let symbol = KeySymbols.symbol(for: action, muted: muted)
        return DynamicControl(
            state: ControlState(title: title, iconHash: icons.iconHash(symbol: symbol),
                                value: display?.value, badge: display?.badge,
                                enabled: supported && (display?.available ?? false)),
            behavior: .mixr(action, binding: binding))
    }

    /// States of the FL Studio Mixer alone, for its frequent updates.
    func flStudioStates(view: DynamicView) -> [String: ControlState] {
        guard config.hasFLStudioPage else { return [:] }
        return Dictionary(uniqueKeysWithValues: DynamicLayout.slots(.flStudio, menu: false, grid: grid).map {
            ($0.0.controlID, flStudioControl($0.0, view: view).state)
        })
    }

    /// States of every generated control for one connection.
    func dynamicStates(view: DynamicView) -> [String: ControlState] {
        var states: [String: ControlState] = [:]
        for slot in dynamicSlotList { states[slot.controlID] = dynamicControl(slot, view: view).state }
        return states
    }
}
