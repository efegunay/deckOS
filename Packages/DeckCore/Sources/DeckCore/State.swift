import Foundation

// MARK: - Layout (protocol.md 7.1)

public struct Grid: Codable, Equatable, Sendable {
    public var columns: Int
    public var rows: Int

    public init(columns: Int, rows: Int) {
        self.columns = columns
        self.rows = rows
    }
}

/// Where a control sits on a page. Carries no action: actions never leave the host (K1, K2).
public struct ControlLayout: Codable, Equatable, Sendable {
    public var controlID: String
    public var kind: ControlKind
    public var col: Int
    public var row: Int
    public var colSpan: Int
    public var rowSpan: Int
    /// Smart stack name, valid within the page (protocol.md 7.6 "Stack"). Absent: not stacked.
    public var stack: String?
    /// A key whose action runs once (protocol.md 6.1 "Tap"): the remote may wait until the
    /// touch is a tap or a hold before it sends `down`, and sends nothing for a swipe. Absent:
    /// `down` as soon as the finger lands (held actions, older hosts).
    public var tap: Bool?
    /// The control's place in the page's own iPad portrait / iPhone layouts, keyed by
    /// `LayoutVariant` name (protocol.md 7.1 "Layout variants"). A variant not listed is drawn
    /// automatically; names a remote does not know are ignored. Absent: all automatic.
    public var variants: [String: VariantSlot]?

    public init(controlID: String, kind: ControlKind, col: Int, row: Int,
                colSpan: Int = 1, rowSpan: Int = 1, stack: String? = nil, tap: Bool? = nil,
                variants: [String: VariantSlot]? = nil) {
        self.controlID = controlID
        self.kind = kind
        self.col = col
        self.row = row
        self.colSpan = colSpan
        self.rowSpan = rowSpan
        self.stack = stack
        self.tap = tap
        self.variants = variants
    }
}

public struct PageLayout: Codable, Equatable, Sendable {
    public var pageID: String
    public var title: String
    public var controls: [ControlLayout]
    /// A host menu page (protocol.md 7.5): no dot in the page indicator. Absent = false.
    public var hidden: Bool?
    /// A page for one Mac app (protocol.md 7.3 "App tab"): no tab of its own. Absent = false.
    public var app: Bool?

    public init(pageID: String, title: String, controls: [ControlLayout], hidden: Bool? = nil,
                app: Bool? = nil) {
        self.pageID = pageID
        self.title = title
        self.controls = controls
        self.hidden = hidden
        self.app = app
    }
}

public struct Layout: Codable, Equatable, Sendable {
    public var grid: Grid
    public var pages: [PageLayout]
    public var currentPageID: String

    public init(grid: Grid, pages: [PageLayout], currentPageID: String) {
        self.grid = grid
        self.pages = pages
        self.currentPageID = currentPageID
    }

    /// Kind of every control on every page, for `InputBody.validate`.
    public var controlKinds: [String: ControlKind] {
        var kinds: [String: ControlKind] = [:]
        for page in pages {
            for control in page.controls { kinds[control.controlID] = control.kind }
        }
        return kinds
    }
}

// MARK: - Control state

/// What a control shows. Never contains an action, command, script or path (protocol.md 7.1).
public struct ControlState: Codable, Equatable, Sendable {
    public var title: String?
    public var iconHash: String?
    public var value: Double?
    public var badge: String?
    public var enabled: Bool?
    /// An empty slot of a dynamic page (protocol.md 7.5): not drawn, not pressable.
    public var hidden: Bool?
    /// Dashboard tile text under the title, at most 2 lines (protocol.md 7.6). A key with a
    /// subtitle is drawn as a tile: `value` is its meter.
    public var subtitle: String?
    /// Dashboard tile history, oldest first, each 0...1, at most `maxSeries` values
    /// (protocol.md 7.6). Drawn as a small line chart in place of the meter.
    public var series: [Double]?
    /// Dashboard tile: a notch on the meter at 0...1, the share of the limit window that has
    /// passed (protocol.md 7.6). `value` past `mark` means usage is ahead of pace.
    public var mark: Double?
    /// Dashboard tile: one short line under the meter, e.g. a pace forecast (protocol.md 7.6).
    public var note: String?
    /// Dashboard tile: a short list under the subtitle, at most `maxRows` (protocol.md 7.6).
    public var rows: [TileRow]?
    /// Now Playing card (protocol.md 7.6, `media.nowPlaying` tiles only).
    public var media: NowPlaying?
    /// Weather card (protocol.md 7.6, `weather` tiles only).
    public var weather: WeatherCard?
    /// Chart colour of a Mac stats tile (protocol.md 7.6).
    public var tint: TileTint?
    /// Calendar card (protocol.md 7.6, `calendar.next` tiles only).
    public var calendar: CalendarCard?
    /// Clock summary (protocol.md 7.6, `clock` tiles only).
    public var clock: ClockCard?
    /// A stacked tile asks to come to the front (protocol.md 7.6 "Stack"); only `true` or absent.
    public var raise: Bool?
    /// Bar list, at most `TopAppsTracker.maxApps` rows (protocol.md 7.6, `mac.topApps` tiles only).
    public var bars: [TileBar]?
    /// Nested activity rings, outermost first, at most `TileRing.maxRings` (protocol.md 7.6,
    /// `claude.rings` tiles only).
    public var rings: [TileRing]?
    /// The thing the key controls is on now (OBS scene live, recording; protocol.md 7.6 `active`).
    /// Only `true` or absent.
    public var active: Bool?
    /// Set only on a `claude.compose` key: tapping it opens the "Write…" sheet. The list holds
    /// the controlIDs of fixed `claude.reply` keys offered as chips, at most
    /// `ClaudeCompose.maxChips` (protocol.md 7.8, security.md 5.16).
    public var compose: [String]?
    /// Left and right level of a mixer strip, or the EQ page's 48 spectrum bands, 0...1 (protocol.md 7.5,
    /// FL Studio only).
    public var levels: [Double]?
    /// The strip's colour in FL Studio, `0xRRGGBB` (protocol.md 7.5).
    public var color: UInt32?
    /// The AI whose colours the tile is drawn in, a `PageTheme` raw value ("claude", "codex",
    /// "antigravity"), on any page (protocol.md 7.6 "Page themes"). Set by the host on
    /// `claude.rings`, `codex.rings` and `antigravity.rings`; a remote ignores a value it does
    /// not know. Display only.
    public var theme: String?

    public static let maxRows = 6
    public static let maxSeries = 60

    public init(title: String? = nil, iconHash: String? = nil, value: Double? = nil,
                badge: String? = nil, enabled: Bool? = nil, hidden: Bool? = nil,
                subtitle: String? = nil, series: [Double]? = nil, mark: Double? = nil,
                note: String? = nil, rows: [TileRow]? = nil, media: NowPlaying? = nil,
                weather: WeatherCard? = nil, tint: TileTint? = nil,
                calendar: CalendarCard? = nil, clock: ClockCard? = nil, raise: Bool? = nil,
                bars: [TileBar]? = nil, active: Bool? = nil, rings: [TileRing]? = nil,
                compose: [String]? = nil, levels: [Double]? = nil, color: UInt32? = nil,
                theme: String? = nil) {
        self.title = title
        self.iconHash = iconHash
        self.value = value
        self.badge = badge
        self.enabled = enabled
        self.hidden = hidden
        self.subtitle = subtitle
        self.series = series
        self.mark = mark
        self.note = note
        self.rows = rows
        self.media = media
        self.weather = weather
        self.tint = tint
        self.calendar = calendar
        self.clock = clock
        self.raise = raise
        self.bars = bars
        self.active = active
        self.rings = rings
        self.compose = compose
        self.levels = levels
        self.color = color
        self.theme = theme
    }

    /// Field-by-field merge (protocol.md 7.2): absent keeps, `null` deletes, a value sets.
    public func applying(_ patch: ControlStatePatch) -> ControlState {
        var s = self
        patch.title.apply(to: &s.title)
        patch.iconHash.apply(to: &s.iconHash)
        patch.value.apply(to: &s.value)
        patch.badge.apply(to: &s.badge)
        patch.enabled.apply(to: &s.enabled)
        patch.hidden.apply(to: &s.hidden)
        patch.subtitle.apply(to: &s.subtitle)
        patch.series.apply(to: &s.series)
        patch.mark.apply(to: &s.mark)
        patch.note.apply(to: &s.note)
        patch.rows.apply(to: &s.rows)
        patch.media.apply(to: &s.media)
        patch.weather.apply(to: &s.weather)
        patch.tint.apply(to: &s.tint)
        patch.calendar.apply(to: &s.calendar)
        patch.clock.apply(to: &s.clock)
        patch.raise.apply(to: &s.raise)
        patch.bars.apply(to: &s.bars)
        patch.active.apply(to: &s.active)
        patch.rings.apply(to: &s.rings)
        patch.compose.apply(to: &s.compose)
        patch.levels.apply(to: &s.levels)
        patch.color.apply(to: &s.color)
        patch.theme.apply(to: &s.theme)
        return s
    }
}

/// One field of a `state.patch`: absent, explicit `null`, or a new value.
public enum PatchField<Value: Codable & Equatable & Sendable>: Equatable, Sendable {
    case unchanged
    case delete
    case set(Value)

    func apply(to field: inout Value?) {
        switch self {
        case .unchanged: break
        case .delete: field = nil
        case .set(let v): field = v
        }
    }
}

/// One line of a list tile (protocol.md 7.6), e.g. a Claude Code session.
public struct TileRow: Codable, Equatable, Sendable {
    public var label: String
    /// `running`, `waiting` or `idle`; a remote draws an unknown value like `idle`.
    public var status: String
    /// Short text on the right, e.g. how long it has been in this status.
    public var detail: String?
    /// Session detail the remote shows in a sheet when the row is tapped; nothing goes to the
    /// Mac (protocol.md 7.6 `TileRow.info`, K1). Only on a session list tile (Claude, Codex) without an
    /// action; a row without it is not tappable.
    public var info: TileRowInfo?
    /// Which AI the row is about, `claude` or `codex`: only on a `home.needsYou` row, where the
    /// remote draws that AI's mark (protocol.md 7.6). A remote draws an unknown value without one.
    public var tool: String?

    public init(label: String, status: String, detail: String? = nil, info: TileRowInfo? = nil,
                tool: String? = nil) {
        self.label = label
        self.status = status
        self.detail = detail
        self.info = info
        self.tool = tool
    }
}

/// Detail of one Claude Code session (protocol.md 7.6 `TileRow.info`, security.md 5.4). Every
/// field is optional. Never carries the session id, a path or a tool name (security.md 5.2).
public struct TileRowInfo: Codable, Equatable, Sendable {
    /// When DeckHost got this session's first hook (Mac clock, Unix seconds).
    public var started: Double?
    /// When DeckHost got this session's last hook (Mac clock, Unix seconds).
    public var active: Double?
    /// Model display name, at most `maxModelLength` characters.
    public var model: String?
    /// Context window use, 0...1.
    public var context: Double?
    /// Estimated cost in USD, 0...`maxCost`.
    public var cost: Double?
    /// Tokens since DeckHost first saw the session: input + cache creation, cache reads, output;
    /// each 0...`maxTokens` (security.md 5.3).
    public var tokensIn: Double?
    public var tokensCached: Double?
    public var tokensOut: Double?
    /// The host's id of this session's channel helper when it can be the reply target: the
    /// remote may offer "Write" and send it in `claude.select` (protocol.md 7.8). The host checks
    /// it again; it names no process or folder.
    public var channel: Int?

    public static let maxModelLength = 32
    public static let maxCost = 1_000_000.0
    public static let maxTokens = 1e12

    /// Values out of range are clamped, non-finite ones dropped, the model cut to
    /// `maxModelLength` (protocol.md 7.6 limits).
    public init(started: Double? = nil, active: Double? = nil, model: String? = nil,
                context: Double? = nil, cost: Double? = nil, tokensIn: Double? = nil,
                tokensCached: Double? = nil, tokensOut: Double? = nil, channel: Int? = nil) {
        func clamp(_ v: Double?, _ hi: Double) -> Double? {
            guard let v, v.isFinite else { return nil }
            return min(max(v, 0), hi)
        }
        self.started = clamp(started, .greatestFiniteMagnitude)
        self.active = clamp(active, .greatestFiniteMagnitude)
        self.model = model.map { String($0.prefix(Self.maxModelLength)) }.flatMap { $0.isEmpty ? nil : $0 }
        self.context = clamp(context, 1)
        self.cost = clamp(cost, Self.maxCost)
        self.tokensIn = clamp(tokensIn, Self.maxTokens)
        self.tokensCached = clamp(tokensCached, Self.maxTokens)
        self.tokensOut = clamp(tokensOut, Self.maxTokens)
        self.channel = channel.flatMap { $0 > 0 ? $0 : nil }
    }

    /// The same value with the limits applied again, for data read off the wire.
    public var checked: TileRowInfo {
        TileRowInfo(started: started, active: active, model: model, context: context, cost: cost,
                    tokensIn: tokensIn, tokensCached: tokensCached, tokensOut: tokensOut, channel: channel)
    }
}

public struct ControlStatePatch: Equatable, Sendable {
    public var title: PatchField<String>
    public var iconHash: PatchField<String>
    public var value: PatchField<Double>
    public var badge: PatchField<String>
    public var enabled: PatchField<Bool>
    public var hidden: PatchField<Bool>
    public var subtitle: PatchField<String>
    public var series: PatchField<[Double]>
    public var mark: PatchField<Double>
    public var note: PatchField<String>
    public var rows: PatchField<[TileRow]>
    public var media: PatchField<NowPlaying>
    public var weather: PatchField<WeatherCard>
    public var tint: PatchField<TileTint>
    public var calendar: PatchField<CalendarCard>
    public var clock: PatchField<ClockCard>
    public var raise: PatchField<Bool>
    public var bars: PatchField<[TileBar]>
    public var active: PatchField<Bool>
    public var rings: PatchField<[TileRing]>
    public var compose: PatchField<[String]>
    public var levels: PatchField<[Double]>
    public var color: PatchField<UInt32>
    public var theme: PatchField<String>

    public init(title: PatchField<String> = .unchanged, iconHash: PatchField<String> = .unchanged,
                value: PatchField<Double> = .unchanged, badge: PatchField<String> = .unchanged,
                enabled: PatchField<Bool> = .unchanged, hidden: PatchField<Bool> = .unchanged,
                subtitle: PatchField<String> = .unchanged, series: PatchField<[Double]> = .unchanged,
                mark: PatchField<Double> = .unchanged, note: PatchField<String> = .unchanged,
                rows: PatchField<[TileRow]> = .unchanged, media: PatchField<NowPlaying> = .unchanged,
                weather: PatchField<WeatherCard> = .unchanged, tint: PatchField<TileTint> = .unchanged,
                calendar: PatchField<CalendarCard> = .unchanged,
                clock: PatchField<ClockCard> = .unchanged, raise: PatchField<Bool> = .unchanged,
                bars: PatchField<[TileBar]> = .unchanged, active: PatchField<Bool> = .unchanged,
                rings: PatchField<[TileRing]> = .unchanged, compose: PatchField<[String]> = .unchanged,
                levels: PatchField<[Double]> = .unchanged, color: PatchField<UInt32> = .unchanged,
                theme: PatchField<String> = .unchanged) {
        self.title = title
        self.iconHash = iconHash
        self.value = value
        self.badge = badge
        self.enabled = enabled
        self.hidden = hidden
        self.subtitle = subtitle
        self.series = series
        self.mark = mark
        self.note = note
        self.rows = rows
        self.media = media
        self.weather = weather
        self.tint = tint
        self.calendar = calendar
        self.clock = clock
        self.raise = raise
        self.bars = bars
        self.active = active
        self.rings = rings
        self.compose = compose
        self.levels = levels
        self.color = color
        self.theme = theme
    }
}

extension ControlStatePatch {
    /// The patch that turns `old` into `new`: changed fields only, removed ones as `null`.
    public init(diff old: ControlState, _ new: ControlState) {
        func field<T: Codable & Equatable & Sendable>(_ a: T?, _ b: T?) -> PatchField<T> {
            if a == b { return .unchanged }
            return b.map { .set($0) } ?? .delete
        }
        self.init(title: field(old.title, new.title), iconHash: field(old.iconHash, new.iconHash),
                  value: field(old.value, new.value), badge: field(old.badge, new.badge),
                  enabled: field(old.enabled, new.enabled), hidden: field(old.hidden, new.hidden),
                  subtitle: field(old.subtitle, new.subtitle), series: field(old.series, new.series),
                  mark: field(old.mark, new.mark), note: field(old.note, new.note),
                  rows: field(old.rows, new.rows), media: field(old.media, new.media),
                  weather: field(old.weather, new.weather), tint: field(old.tint, new.tint),
                  calendar: field(old.calendar, new.calendar), clock: field(old.clock, new.clock),
                  raise: field(old.raise, new.raise), bars: field(old.bars, new.bars),
                  active: field(old.active, new.active), rings: field(old.rings, new.rings),
                  compose: field(old.compose, new.compose), levels: field(old.levels, new.levels),
                  color: field(old.color, new.color), theme: field(old.theme, new.theme))
    }
}

extension ControlStatePatch: Codable {
    private enum CodingKeys: String, CodingKey { case title, iconHash, value, badge, enabled, hidden, subtitle, series, mark, note, rows, media, weather, tint, calendar, clock, raise, bars, active, rings, compose, levels, color, theme }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        func field<T>(_ key: CodingKeys) throws -> PatchField<T> {
            guard c.contains(key) else { return .unchanged }
            if try c.decodeNil(forKey: key) { return .delete }
            return .set(try c.decode(T.self, forKey: key))
        }
        title = try field(.title)
        iconHash = try field(.iconHash)
        value = try field(.value)
        badge = try field(.badge)
        enabled = try field(.enabled)
        hidden = try field(.hidden)
        subtitle = try field(.subtitle)
        series = try field(.series)
        mark = try field(.mark)
        note = try field(.note)
        rows = try field(.rows)
        media = try field(.media)
        weather = try field(.weather)
        tint = try field(.tint)
        calendar = try field(.calendar)
        clock = try field(.clock)
        raise = try field(.raise)
        bars = try field(.bars)
        active = try field(.active)
        rings = try field(.rings)
        compose = try field(.compose)
        levels = try field(.levels)
        color = try field(.color)
        theme = try field(.theme)
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        func put<T>(_ f: PatchField<T>, _ key: CodingKeys) throws {
            switch f {
            case .unchanged: break
            case .delete: try c.encodeNil(forKey: key)
            case .set(let v): try c.encode(v, forKey: key)
            }
        }
        try put(title, .title)
        try put(iconHash, .iconHash)
        try put(value, .value)
        try put(badge, .badge)
        try put(enabled, .enabled)
        try put(hidden, .hidden)
        try put(subtitle, .subtitle)
        try put(series, .series)
        try put(mark, .mark)
        try put(note, .note)
        try put(rows, .rows)
        try put(media, .media)
        try put(weather, .weather)
        try put(tint, .tint)
        try put(calendar, .calendar)
        try put(clock, .clock)
        try put(raise, .raise)
        try put(bars, .bars)
        try put(active, .active)
        try put(rings, .rings)
        try put(compose, .compose)
        try put(levels, .levels)
        try put(color, .color)
        try put(theme, .theme)
    }
}

// MARK: - snapshot / state.patch bodies

public struct SnapshotBody: Codable, Equatable, Sendable {
    /// New random value each time the host starts.
    public var epoch: String
    /// Per-connection stream counter; every snapshot resets it to 1.
    public var revision: Int
    /// Host-wide counter; changes only when the layout changes.
    public var layoutRevision: Int
    public var layout: Layout
    public var states: [String: ControlState]

    public init(epoch: String, revision: Int = 1, layoutRevision: Int, layout: Layout,
                states: [String: ControlState]) {
        self.epoch = epoch
        self.revision = revision
        self.layoutRevision = layoutRevision
        self.layout = layout
        self.states = states
    }
}

public struct StatePatchBody: Codable, Equatable, Sendable {
    public var epoch: String
    public var revision: Int
    public var changes: [String: ControlStatePatch]

    public init(epoch: String, revision: Int, changes: [String: ControlStatePatch]) {
        self.epoch = epoch
        self.revision = revision
        self.changes = changes
    }
}

// MARK: - Remote-side view state

/// The remote's copy of host state. Applies snapshots, patches and page changes in order and
/// tells the caller when it must send `resync` (protocol.md 7.2, 7.3).
public struct RemoteViewState: Equatable, Sendable {
    public private(set) var epoch: String
    public private(set) var revision: Int
    public private(set) var layoutRevision: Int
    public private(set) var layout: Layout
    public private(set) var states: [String: ControlState]

    public init(snapshot: SnapshotBody) {
        epoch = snapshot.epoch
        revision = snapshot.revision
        layoutRevision = snapshot.layoutRevision
        layout = snapshot.layout
        states = snapshot.states
    }

    public mutating func apply(snapshot: SnapshotBody) {
        self = RemoteViewState(snapshot: snapshot)
    }

    public enum Outcome: Equatable, Sendable {
        case applied
        /// Not applied. Send `resync { lastRevision }` and wait for a snapshot.
        case needsResync(lastRevision: Int)
    }

    public mutating func apply(patch: StatePatchBody) -> Outcome {
        guard patch.epoch == epoch, patch.revision == revision + 1 else {
            return .needsResync(lastRevision: revision)
        }
        for (controlID, change) in patch.changes {
            states[controlID] = (states[controlID] ?? ControlState()).applying(change)
        }
        revision = patch.revision
        return .applied
    }

    public mutating func apply(pageShow: PageShowBody) -> Outcome {
        guard pageShow.revision == revision + 1,
              layout.pages.contains(where: { $0.pageID == pageShow.pageID }) else {
            return .needsResync(lastRevision: revision)
        }
        layout.currentPageID = pageShow.pageID
        revision = pageShow.revision
        return .applied
    }
}
