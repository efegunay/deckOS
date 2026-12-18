import Foundation

// Dynamic pages (protocol.md 7.5, security.md 5.1): the host fills fixed slots from the Mac's
// own lists. The remote only ever sends the slot's control ID (K1).

public enum DynamicPageKind: String, Codable, Sendable, CaseIterable {
    /// Open apps: bring to front, move to a display, quit.
    case apps
    /// Apps playing audio (Mixr): volume, mute, output device, play/pause where supported.
    case audio
    /// FL Studio's mixer (FLStudioMixer.swift): Master and eight tracks at a time.
    case flStudio
    /// Meeting keys for a call in Zoom, Teams or Meet (Meeting.swift, security.md 5.20).
    case meeting
    /// Ableton Live's mixer (AbletonLive.swift): Master and eight tracks at a time.
    case ableton
    /// Logic Pro's mixer through Mackie Control (LogicPro.swift): Stereo Out and eight strips at a time.
    case logic
    /// Final Cut Pro's jog and editing keys.
    case finalCut

    /// Pressing a slot opens a menu page.
    public var hasMenu: Bool { self == .apps || self == .audio }

    /// A page shown in the "App" tab (protocol.md 7.3), not as its own.
    public var isAppPage: Bool { self == .flStudio || self == .meeting || self == .ableton || self == .logic || self == .finalCut }

    /// The Mac app the page is for: shown in the "App" tab (protocol.md 7.3), not as its own.
    public var appBundleID: String? {
        switch self {
        case .flStudio: return FLStudioMixer.bundleID
        case .ableton: return AbletonLive.bundleID
        case .logic: return LogicPro.bundleID
        case .finalCut: return FinalCut.bundleIDs[0]
        default: return nil
        }
    }

    /// Every bundle ID of that app (an app sold in two versions has two); the first is `appBundleID`.
    public var appBundleIDs: [String] {
        if self == .logic { return LogicPro.bundleIDs }
        if self == .finalCut { return FinalCut.bundleIDs }
        return appBundleID.map { [$0] } ?? []
    }

    /// That app's name: VoiceOver reads it on the tab, which shows only the icon.
    public var appName: String? {
        switch self {
        case .flStudio: return "FL Studio"
        case .ableton: return AbletonLive.appName
        case .logic: return LogicPro.appName
        case .finalCut: return FinalCut.appName
        default: return nil
        }
    }
}

// MARK: - Mac state DeckHost reports

/// A regular (Dock) app running on the Mac.
public struct RunningApp: Hashable, Sendable {
    public var pid: Int32
    public var bundleID: String?
    public var name: String

    public init(pid: Int32, bundleID: String?, name: String) {
        self.pid = pid
        self.bundleID = bundleID
        self.name = name
    }
}

/// A rectangle in Accessibility coordinates: origin at the top-left of the primary display,
/// y grows downwards.
public struct Rect: Equatable, Sendable {
    public var x: Double
    public var y: Double
    public var width: Double
    public var height: Double

    public init(x: Double, y: Double, width: Double, height: Double) {
        self.x = x
        self.y = y
        self.width = width
        self.height = height
    }
}

/// A connected display.
public struct DisplayInfo: Equatable, Sendable {
    /// `CGDirectDisplayID`.
    public var id: UInt32
    public var name: String
    public var isBuiltin: Bool
    /// The usable area (no menu bar, no Dock), Accessibility coordinates.
    public var frame: Rect

    public init(id: UInt32, name: String, isBuiltin: Bool, frame: Rect) {
        self.id = id
        self.name = name
        self.isBuiltin = isBuiltin
        self.frame = frame
    }

    /// What a key shows: the built-in screen is "Mac Display", others their own name.
    public var title: String { isBuiltin ? "Mac Display" : name }
}

/// What DeckHost knows about the Mac's apps and displays, kept in `HostCore.desktop`.
public struct DesktopState: Equatable, Sendable {
    public var apps: [RunningApp]
    /// Left to right.
    public var displays: [DisplayInfo]

    public init(apps: [RunningApp] = [], displays: [DisplayInfo] = []) {
        self.apps = apps
        self.displays = displays
    }

    /// The app if it still runs with the same pid and bundle ID (a pid can be reused).
    public func current(_ app: RunningApp) -> RunningApp? {
        apps.first { $0.pid == app.pid && $0.bundleID == app.bundleID }
    }
}

// MARK: - What the host runs

/// Apps whose play/pause the host can send directly (security.md 5.1). The AppleScript text is
/// fixed here; nothing from the network goes into it (K3).
public enum PlaybackApp: String, Sendable, CaseIterable {
    case music = "com.apple.Music"
    case spotify = "com.spotify.client"

    public var bundleID: String { rawValue }

    public var appleScriptSource: String { "tell application id \"\(rawValue)\" to playpause" }
}

/// A Mac-side action of a dynamic control. Targets come from the host's own lists.
public enum HostAppAction: Equatable, Sendable {
    case activate(RunningApp)
    case moveWindows(RunningApp, to: DisplayInfo)
    /// A normal quit: the app may ask to save (security.md 5.1).
    case quit(RunningApp)
    case playPause(PlaybackApp)
    /// A Now Playing card button (security.md 5.6): fixed text, app chosen by the host.
    case media(PlaybackApp, MediaPart)
}

/// What DeckHost runs for a dynamic control (`HostOutput.runDynamic`).
public enum DynamicRun: Equatable, Sendable {
    case app(HostAppAction)
    /// A Mixr action with Mixr's own app ID or device UID, and the validated input.
    case mixr(Action, InputEvent)
    /// MIDI for FL Studio's or Ableton Live's script (security.md 5.13); may be empty when the value did
    /// not change.
    case output([OutputMessage])
    /// A meeting key for the call DeckHost found (security.md 5.20).
    case meeting(MeetingKey)
    case finalCut(FinalCutKey)
}

// MARK: - Slots

/// Keeps items in the slot they first got: an item that stays keeps its place, a new one fills the
/// first free slot, then the end. With `compacting` (the dynamic pages, protocol.md 7.5) a gone item
/// leaves no hole: the items after it move up in the same order and new ones go to the end.
public struct StickySlots<ID: Hashable & Sendable>: Equatable, Sendable {
    public private(set) var slots: [ID?] = []
    public let compacting: Bool

    public init(compacting: Bool = false) {
        self.compacting = compacting
    }

    public mutating func update(_ ids: [ID]) {
        let present = Set(ids)
        slots = slots.map { $0.flatMap { present.contains($0) ? $0 : nil } }
        if compacting { slots = slots.filter { $0 != nil } }
        var placed = Set(slots.compactMap { $0 })
        var waiting: [ID] = []
        for id in ids where placed.insert(id).inserted { waiting.append(id) }
        var next = waiting.makeIterator()
        for i in slots.indices where slots[i] == nil {
            guard let id = next.next() else { break }
            slots[i] = id
        }
        while let id = next.next() { slots.append(id) }
        while let last = slots.last, last == nil { slots.removeLast() }
    }

    /// Number of groups of `perGroup` slots ("More ›"), at least 1.
    public func groupCount(perGroup: Int) -> Int {
        guard perGroup > 0 else { return 1 }
        return max(1, (slots.count + perGroup - 1) / perGroup)
    }

    public func item(group: Int, index: Int, perGroup: Int) -> ID? {
        let g = group % groupCount(perGroup: perGroup)
        let i = g * perGroup + index
        return slots.indices.contains(i) ? slots[i] : nil
    }
}

// MARK: - Layout (protocol.md 7.5)

/// One generated control. `controlID` is the slot, never a pid or name (K1).
public enum DynamicSlot: Hashable, Sendable {
    case app(Int), appsMore
    case appMenuTitle, appMenuFront, appMenuQuit, appMenuDisplay(Int), appMenuBack
    case audioVolume(Int), audioMute(Int), audioMenu(Int), audioMaster, audioMore
    case audioMenuTitle, audioMenuPlayPause, audioMenuMute, audioMenuDevice(Int), audioMenuBack
    case flStudioMaster, flStudioMasterSwitch(FLStudioSwitch), flStudioVolume(Int)
    case flStudioSwitch(FLStudioSwitch, Int), flStudioGroup(Int), flStudioTransport(FLStudioTransport)
    case flStudioMasterSelect, flStudioSelect(Int), flStudioSelected, flStudioDetail(FLStudioDetailSlot)
    /// The Plugin area of the FL Studio page (FLStudioPlugin.swift).
    case flStudioPlugin(FLPluginSlot)
    /// The Pads area of the FL Studio page (FLStudioPads.swift).
    case flStudioPad(FLPadSlot)
    case meeting(MeetingKey)
    case abletonMaster, abletonMasterSelect, abletonVolume(Int), abletonSwitch(FLStudioSwitch, Int)
    case abletonSelect(Int), abletonSelected, abletonTransport(AbletonTransport), abletonGroup(Int)
    /// Clips area: strip 0-7 by row 0-4 of the scenes shown, the scene keys, stop keys, scene paging.
    case abletonClip(Int, Int), abletonScene(Int), abletonStopTrack(Int), abletonStopAll, abletonScenes(up: Bool)
    case abletonDetail(AbletonDetailSlot)
    case logicMaster, logicVolume(Int), logicPan(Int), logicSwitch(FLStudioSwitch, Int), logicSelect(Int)
    case logicSelected, logicTransport(LogicTransport), logicGroup(Int)
    case finalCut(FinalCutKey)

    public var controlID: String {
        let p = DynamicLayout.reservedPrefix
        switch self {
        case .app(let i): return "\(p)apps.\(i)"
        case .appsMore: return "\(p)apps.more"
        case .appMenuTitle: return "\(p)appMenu.title"
        case .appMenuFront: return "\(p)appMenu.front"
        case .appMenuQuit: return "\(p)appMenu.quit"
        case .appMenuDisplay(let i): return "\(p)appMenu.display.\(i)"
        case .appMenuBack: return "\(p)appMenu.back"
        case .audioVolume(let i): return "\(p)audio.\(i).volume"
        case .audioMute(let i): return "\(p)audio.\(i).mute"
        case .audioMenu(let i): return "\(p)audio.\(i).menu"
        case .audioMaster: return "\(p)audio.master"
        case .audioMore: return "\(p)audio.more"
        case .audioMenuTitle: return "\(p)audioMenu.title"
        case .audioMenuPlayPause: return "\(p)audioMenu.playPause"
        case .audioMenuMute: return "\(p)audioMenu.mute"
        case .audioMenuDevice(let i): return "\(p)audioMenu.device.\(i)"
        case .audioMenuBack: return "\(p)audioMenu.back"
        case .flStudioMaster: return "\(p)flStudio.master"
        case .flStudioMasterSwitch(let f): return "\(p)flStudio.master.\(f)"
        case .flStudioMasterSelect: return "\(p)flStudio.master.select"
        case .flStudioSelect(let i): return "\(p)flStudio.\(i).select"
        case .flStudioSelected: return "\(p)flStudio.selected"
        case .flStudioDetail(let d): return "\(p)flStudio.detail.\(d.id)"
        case .flStudioPlugin(let d): return "\(p)flStudio.plugin.\(d.id)"
        case .flStudioPad(let d): return "\(p)flStudio.\(d.id)"
        case .flStudioVolume(let i): return "\(p)flStudio.\(i).volume"
        case .flStudioSwitch(let f, let i): return "\(p)flStudio.\(i).\(f)"
        case .flStudioTransport(let k): return "\(p)flStudio.transport.\(k)"
        case .flStudioGroup(let i): return "\(p)flStudio.group.\(i)"
        case .meeting(let k): return "\(p)meeting.\(k.rawValue)"
        case .abletonMaster: return "\(p)ableton.master"
        case .abletonMasterSelect: return "\(p)ableton.master.select"
        case .abletonVolume(let i): return "\(p)ableton.\(i).volume"
        case .abletonSwitch(let f, let i): return "\(p)ableton.\(i).\(f)"
        case .abletonSelect(let i): return "\(p)ableton.\(i).select"
        case .abletonSelected: return "\(p)ableton.selected"
        case .abletonTransport(let k): return "\(p)ableton.transport.\(k)"
        case .abletonGroup(let i): return "\(p)ableton.group.\(i)"
        case .abletonClip(let i, let r): return "\(p)ableton.clip.\(i).\(r)"
        case .abletonScene(let r): return "\(p)ableton.scene.\(r)"
        case .abletonStopTrack(let i): return "\(p)ableton.\(i).stop"
        case .abletonStopAll: return "\(p)ableton.stopAll"
        case .abletonScenes(let up): return "\(p)ableton.scenes.\(up ? "up" : "down")"
        case .abletonDetail(let d): return "\(p)ableton.detail.\(d.id)"
        case .logicMaster: return "\(p)logic.master"
        case .logicVolume(let i): return "\(p)logic.\(i).volume"
        case .logicPan(let i): return "\(p)logic.\(i).pan"
        case .logicSwitch(let f, let i): return "\(p)logic.\(i).\(f)"
        case .logicSelect(let i): return "\(p)logic.\(i).select"
        case .logicSelected: return "\(p)logic.selected"
        case .logicTransport(let k): return "\(p)logic.transport.\(k)"
        case .logicGroup(let i): return "\(p)logic.group.\(i)"
        case .finalCut(let k): return "\(p)finalCut.\(k.rawValue)"
        }
    }
}

public enum DynamicLayout {
    /// Host-generated IDs start with this; config IDs may not (`ConfigError.reservedID`).
    public static let reservedPrefix = "deckos."
    public static let appMenuPageID = "deckos.appMenu"
    public static let audioMenuPageID = "deckos.audioMenu"

    public static func supports(_ grid: Grid) -> Bool { grid.columns >= 3 && grid.rows >= 3 }

    public static func menuPageID(_ kind: DynamicPageKind) -> String {
        kind == .apps ? appMenuPageID : audioMenuPageID
    }

    /// Apps page: every cell but the last holds an app. No "‹ Back": page dots, swipe and the
    /// overview leave a dynamic page (protocol.md 7.3, 7.5); only the hidden menus need one.
    public static func appSlots(_ grid: Grid) -> Int { grid.columns * grid.rows - 1 }
    /// App menu: one display per column of row 1.
    public static func displaySlots(_ grid: Grid) -> Int { grid.columns }
    /// Audio page: every column but the last is an app.
    public static func audioColumns(_ grid: Grid) -> Int { grid.columns - 1 }
    /// Audio menu: rows 1... hold "system output" and the devices, minus the back key.
    public static func deviceSlots(_ grid: Grid) -> Int { grid.columns * (grid.rows - 1) - 1 }

    /// The slot and its place on the grid, for every control of a dynamic page or its menu.
    public static func slots(_ kind: DynamicPageKind, menu: Bool, grid: Grid) -> [(DynamicSlot, ControlLayout)] {
        let cols = grid.columns
        let last = grid.columns * grid.rows - 1
        func key(_ slot: DynamicSlot, cell: Int) -> (DynamicSlot, ControlLayout) {
            // Every generated key with an action runs once (open a menu, quit, move, mute): `tap`
            // (protocol.md 6.1). Menu titles have no action.
            let title = slot == .appMenuTitle || slot == .audioMenuTitle
            return (slot, ControlLayout(controlID: slot.controlID, kind: .key, col: cell % cols,
                                        row: cell / cols, tap: title ? nil : true))
        }
        func fader(_ slot: DynamicSlot, col: Int, rows: Int = 1) -> (DynamicSlot, ControlLayout) {
            (slot, ControlLayout(controlID: slot.controlID, kind: .fader, col: col, row: 0, rowSpan: rows))
        }
        switch (kind, menu) {
        case (.apps, false):
            return (0..<appSlots(grid)).map { key(.app($0), cell: $0) }
                + [key(.appsMore, cell: last)]
        case (.apps, true):
            return [key(.appMenuTitle, cell: 0), key(.appMenuFront, cell: 1), key(.appMenuQuit, cell: cols - 1)]
                + (0..<displaySlots(grid)).map { key(.appMenuDisplay($0), cell: cols + $0) }
                + [key(.appMenuBack, cell: last)]
        case (.audio, false):
            return (0..<audioColumns(grid)).flatMap { c in
                [fader(.audioVolume(c), col: c), key(.audioMute(c), cell: cols + c),
                 key(.audioMenu(c), cell: 2 * cols + c)]
            } + [fader(.audioMaster, col: cols - 1, rows: grid.rows - 1), key(.audioMore, cell: last)]
        case (.audio, true):
            return [key(.audioMenuTitle, cell: 0), key(.audioMenuPlayPause, cell: 1), key(.audioMenuMute, cell: 2)]
                + (0..<deviceSlots(grid)).map { key(.audioMenuDevice($0), cell: cols + $0) }
                + [key(.audioMenuBack, cell: last)]
        case (.flStudio, false):
            // Remotes draw this page as a mixer, not from these cells: more strips than columns.
            let strips = cols - 1
            let bottom = last - strips
            // Master has no solo: there is nothing else to silence.
            var slots = [fader(.flStudioMaster, col: cols - 1, rows: grid.rows - 1),
                         key(.flStudioMasterSwitch(.mute), cell: last), key(.flStudioMasterSwitch(.arm), cell: last),
                         key(.flStudioMasterSelect, cell: last), key(.flStudioSelected, cell: last)]
            // One by one: as a single expression older compilers give up on it.
            for i in 0..<FLStudioMixer.perGroup {
                slots.append(fader(.flStudioVolume(i), col: i % strips, rows: grid.rows - 1))
                for s in FLStudioSwitch.allCases {
                    slots.append(key(.flStudioSwitch(s, i), cell: bottom + i % strips))
                }
                slots.append(key(.flStudioSelect(i), cell: bottom + i % strips))
            }
            for t in FLStudioTransport.allCases { slots.append(key(.flStudioTransport(t), cell: t.rawValue % cols)) }
            for g in 0..<FLStudioMixer.groups { slots.append(key(.flStudioGroup(g), cell: g % cols)) }
            for d in FLStudioDetailSlot.all {
                slots.append(d.isKey ? key(.flStudioDetail(d), cell: last)
                    : fader(.flStudioDetail(d), col: cols - 1, rows: grid.rows - 1))
            }
            for d in FLPluginSlot.all {
                slots.append(d.isFader ? fader(.flStudioPlugin(d), col: cols - 1, rows: grid.rows - 1)
                    : key(.flStudioPlugin(d), cell: last))
            }
            // Pads play on `down` and end on `up`: never `tap` (protocol.md 6.1), so not `key(...)`.
            for d in FLPadSlot.all {
                let slot = DynamicSlot.flStudioPad(d)
                if case .pad = d {
                    slots.append((slot, ControlLayout(controlID: slot.controlID, kind: .key, col: last % cols, row: last / cols)))
                } else {
                    slots.append(key(slot, cell: last))
                }
            }
            return slots
        case (.ableton, false):
            // Drawn as a mixer like FL Studio's; Master has no mute, solo or arm in Live.
            let strips = cols - 1
            let bottom = last - strips
            var slots = [fader(.abletonMaster, col: cols - 1, rows: grid.rows - 1),
                         key(.abletonMasterSelect, cell: last), key(.abletonSelected, cell: last)]
            for i in 0..<AbletonLive.perGroup {
                slots.append(fader(.abletonVolume(i), col: i % strips, rows: grid.rows - 1))
                for s in FLStudioSwitch.allCases {
                    slots.append(key(.abletonSwitch(s, i), cell: bottom + i % strips))
                }
                slots.append(key(.abletonSelect(i), cell: bottom + i % strips))
            }
            for t in AbletonTransport.allCases { slots.append(key(.abletonTransport(t), cell: t.rawValue % cols)) }
            for g in 0..<AbletonLive.groups { slots.append(key(.abletonGroup(g), cell: g % cols)) }
            for i in 0..<AbletonLive.perGroup {
                for r in 0..<AbletonClips.perPage { slots.append(key(.abletonClip(i, r), cell: i % cols)) }
                slots.append(key(.abletonStopTrack(i), cell: i % cols))
            }
            for r in 0..<AbletonClips.perPage { slots.append(key(.abletonScene(r), cell: last)) }
            slots += [key(.abletonStopAll, cell: last), key(.abletonScenes(up: true), cell: last),
                      key(.abletonScenes(up: false), cell: last)]
            for d in AbletonDetailSlot.all {
                slots.append(d.isKey ? key(.abletonDetail(d), cell: last)
                    : fader(.abletonDetail(d), col: cols - 1, rows: grid.rows - 1))
            }
            return slots
        case (.logic, false):
            // Drawn as a mixer in layout B; Stereo Out has a fader only (MCU has no master keys).
            let strips = cols - 1
            let bottom = last - strips
            var slots = [fader(.logicMaster, col: cols - 1, rows: grid.rows - 1), key(.logicSelected, cell: last)]
            for i in 0..<LogicPro.perGroup {
                slots.append(fader(.logicVolume(i), col: i % strips, rows: grid.rows - 1))
                slots.append(fader(.logicPan(i), col: i % strips))
                for s in FLStudioSwitch.allCases {
                    slots.append(key(.logicSwitch(s, i), cell: bottom + i % strips))
                }
                slots.append(key(.logicSelect(i), cell: bottom + i % strips))
            }
            for t in LogicTransport.allCases { slots.append(key(.logicTransport(t), cell: t.rawValue % cols)) }
            for g in 0..<LogicPro.groups { slots.append(key(.logicGroup(g), cell: g % cols)) }
            return slots
        case (.flStudio, true), (.meeting, true), (.ableton, true), (.logic, true), (.finalCut, true):
            return []
        case (.finalCut, false):
            return FinalCutKey.allCases.enumerated().map { i, k in key(.finalCut(k), cell: i % (last + 1)) }
        case (.meeting, false):
            // Remotes draw this page as five large keys (direction B); the cells are a plain fallback.
            return MeetingKey.allCases.enumerated().map { i, k in key(.meeting(k), cell: i) }
        }
    }

    public static func controls(_ kind: DynamicPageKind, grid: Grid) -> [ControlLayout] {
        slots(kind, menu: false, grid: grid).map(\.1)
    }

    public static func menuPage(_ kind: DynamicPageKind, grid: Grid) -> PageLayout {
        PageLayout(pageID: menuPageID(kind), title: kind == .apps ? "Apps" : "Audio",
                   controls: slots(kind, menu: true, grid: grid).map(\.1), hidden: true)
    }
}

// MARK: - Displays and windows

/// Finds the display an `app.open` `display` field names (config.md): `builtin` (or `mac`) is the
/// Mac's own screen; anything else is a case- and accent-insensitive part of the display's name.
public enum DisplayMatch {
    public static func find(_ query: String, in displays: [DisplayInfo]) -> DisplayInfo? {
        let q = query.trimmingCharacters(in: .whitespaces)
        guard !q.isEmpty else { return nil }
        let lower = q.lowercased()
        if lower == "builtin" || lower == "mac" { return displays.first(where: \.isBuiltin) }
        return displays.first { $0.name.range(of: q, options: [.caseInsensitive, .diacriticInsensitive]) != nil }
    }
}

/// Window geometry for "move to display" (security.md 5.1). Pure math so Linux CI tests it.
public enum WindowPlacement {
    /// NSScreen rectangle (origin bottom-left of the primary display, y up) to Accessibility
    /// coordinates (origin top-left of the primary display, y down).
    public static func axRect(fromScreen r: Rect, primaryHeight: Double) -> Rect {
        Rect(x: r.x, y: primaryHeight - (r.y + r.height), width: r.width, height: r.height)
    }

    /// The display that holds most of the window, if any.
    public static func displayIndex(of window: Rect, in frames: [Rect]) -> Int? {
        var best: (index: Int, area: Double)?
        for (i, f) in frames.enumerated() {
            let w = min(window.x + window.width, f.x + f.width) - max(window.x, f.x)
            let h = min(window.y + window.height, f.y + f.height) - max(window.y, f.y)
            guard w > 0, h > 0 else { continue }
            if best == nil || w * h > best!.area { best = (i, w * h) }
        }
        return best?.index
    }

    /// The window's frame on `target`: same offset from the display's top-left as on `source`
    /// (centered when the source is unknown), shrunk to fit and kept fully inside.
    public static func moved(_ window: Rect, from source: Rect?, to target: Rect) -> Rect {
        let width = min(window.width, target.width)
        let height = min(window.height, target.height)
        var x: Double, y: Double
        if let source {
            x = target.x + (window.x - source.x)
            y = target.y + (window.y - source.y)
        } else {
            x = target.x + (target.width - width) / 2
            y = target.y + (target.height - height) / 2
        }
        x = min(max(x, target.x), target.x + target.width - width)
        y = min(max(y, target.y), target.y + target.height - height)
        return Rect(x: x, y: y, width: width, height: height)
    }
}
