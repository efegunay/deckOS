import DeckCore
import SwiftUI

/// A dashboard tile (protocol.md 7.6): a key whose state has a `subtitle`, drawn as an iPadOS
/// widget. The data picks the widget: `bars` a Screen Time "Most used" list (`TopAppsList`),
/// `rows` a list (like Reminders), `series` a Stocks-style
/// chart, `value` a ring (like the Batteries widget) with `mark` as a pace notch, otherwise the
/// subtitle's first line large. A tile without an action is display-only and sends nothing; a
/// tile with one behaves like a key: down, up and cancel (K7). A list row with `info` opens the
/// session detail on the iPad; nothing goes to the Mac (protocol.md 7.6 `TileRow.info`).
struct TileView: View {
    let title: String
    let subtitle: String
    let value: Double?
    /// History, oldest first, 0...1 (protocol.md 7.6).
    let series: [Double]?
    /// Elapsed share of a limit window (protocol.md 7.6).
    let mark: Double?
    /// One short line, red when usage is ahead of `mark` (protocol.md 7.6).
    let note: String?
    /// A short list, e.g. Claude Code sessions (protocol.md 7.6).
    let rows: [TileRow]?
    /// Chart colour, or the meter's without a chart (protocol.md 7.6); orange when absent.
    var tint: TileTint? = nil
    /// Apps by CPU share (protocol.md 7.6 `bars`, `mac.topApps`).
    var bars: [TileBar]? = nil
    /// Nested activity rings, outermost first (protocol.md 7.6 `rings`, `claude.rings`).
    var rings: [TileRing]? = nil
    /// Icons by hash, for `bars` (protocol.md 7.4).
    var icons: [String: UIImage] = [:]
    let badge: String?
    /// The host says the tile has an action it can run now.
    let enabled: Bool
    /// The iPad is connected; a disconnected deck dims everything.
    let connected: Bool
    /// The host's `ControlLayout.tap` (protocol.md 6.1 "Tap").
    var tap = false
    /// `down`, with the touch's start time when it was sent late.
    let onDown: (Double?) -> Void
    let onUp: () -> Void
    let onCancel: () -> Void
    /// A tap on a row with `info` (protocol.md 7.6). Rows without `info` are not tappable.
    var onRowInfo: ((TileRow) -> Void)? = nil
    @State private var isDown = false
    /// A list row's height, about 50 pt at the default text size.
    @ScaledMetric(relativeTo: .subheadline) private var rowHeight: CGFloat = 50
    /// The Claude or Codex page theme (protocol.md 7.6 "Page themes").
    @Environment(\.pageTheme) private var theme
    @Environment(\.colorScheme) private var scheme

    /// Some row can be tapped for its session detail.
    private var hasInfoRows: Bool {
        onRowInfo != nil && (rows?.contains { $0.info != nil } ?? false)
    }

    /// The chart's colour: the page theme's on the Claude and Codex pages (7.6 "Page themes").
    private var chartColor: Color {
        theme.map { Color(rgb: $0.palette(scheme).chart) } ?? tintColor
    }

    /// The host's `tint`, for a meter without a chart (a pushed value keeps its own colour).
    private var tintColor: Color { tint?.color ?? DeckStyle.warn }

    private var lines: (main: String, detail: String?) {
        let parts = subtitle.split(separator: "\n", maxSplits: 1, omittingEmptySubsequences: false)
        return (parts.first.map(String.init) ?? "", parts.count > 1 ? String(parts[1]) : nil)
    }

    /// Usage is past the elapsed share of its window, or the limit is full.
    private var ahead: Bool {
        guard let value else { return false }
        return value >= 1 || value > (mark ?? 1)
    }

    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .topLeading) {
                KeySlab(pressed: isDown)
                Group {
                    if let rings, !rings.isEmpty {
                        activityRings(Array(rings.prefix(TileRing.maxRings)), size: geo.size)
                    } else if let bars {
                        TopAppsList(title: title, subtitle: subtitle, bars: bars, icons: icons, badge: badge,
                                    height: geo.size.height)
                    } else if let rows, !rows.isEmpty, geo.size.height >= 132 {
                        list(rows, height: geo.size.height)
                    } else if let series, series.count > 1 {
                        chart(series, short: geo.size.height < 110)
                    } else if let value {
                        ring(value, size: geo.size)
                    } else {
                        plain(height: geo.size.height)
                    }
                }
                .padding(Self.padding)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                .opacity(connected ? 1 : 0.5)
            }
            // Content never spills over the next card, whatever the cell's size: the card is the
            // cell, even when its content asks for more (seen on the iPhone in landscape).
            .frame(width: geo.size.width, height: geo.size.height, alignment: .topLeading)
            .clipShape(RoundedRectangle(cornerRadius: DeckStyle.keyRadius, style: .continuous))
        }
        // Tappable rows stay separate accessibility elements.
        .accessibilityElement(children: hasInfoRows ? .contain : .combine)
        .accessibilityAddTraits(enabled ? .isButton : [])
        // VoiceOver double-tap: a full press, like KeyView (the drag gesture is not reachable).
        .accessibilityAction {
            guard enabled else { return }
            onDown(nil)
            onUp()
        }
        .pressEffect(isDown)
        .sensoryFeedback(.impact(weight: .medium), trigger: isDown) { _, new in new }
        .contentShape(Rectangle())
        // The tile's own press only when it may run; rows with `info` take their own taps.
        .modifier(KeyPress(tap: tap, enabled: enabled, isDown: $isDown, onDown: onDown, onUp: onUp,
                           onCancel: onCancel, mask: enabled || isDown ? .all : .subviews))
        .allowsHitTesting(enabled || isDown || hasInfoRows)
    }

    /// Inner margin: tighter on the iPhone's smaller cards.
    private static let padding: CGFloat = DeckStyle.isPhone ? 14 : 18

    private var header: some View {
        HStack(alignment: .firstTextBaseline) {
            Text(title)
                .font(.headline)
                .foregroundStyle(DeckStyle.text)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
            Spacer(minLength: 4)
            if let badge { BadgePill(text: badge) }
        }
    }

    /// The host's "no data yet" lines (DeckCore Dashboard, SystemStats, TopApps, ClaudePlanUsage):
    /// a state, not a value, so drawn like ContentUnavailableView, small and grey under the
    /// title, never as large text (HIG: Empty states). Other text values stay as they are.
    private static let stateTexts: Set<String> = ["Waiting for data", "No active sessions", "No sessions",
                                                  "No data"]

    private var isStateText: Bool {
        value == nil && Self.stateTexts.contains(lines.main)
    }

    /// Title, then the state text centred and grey with a symbol (smaller on a short card).
    private func unavailable(short: Bool) -> some View {
        VStack(spacing: short ? 3 : 6) {
            header
            Spacer(minLength: 0)
            Image(systemName: "circle.dashed")
                .font(short ? .body : .title2)
                .foregroundStyle(DeckStyle.secondaryText)
                .accessibilityHidden(true)
            Text(lines.main)
                .font(short ? .subheadline.weight(.semibold) : .headline)
                .foregroundStyle(DeckStyle.secondaryText)
            if let detail = lines.detail {
                Text(detail)
                    .font(.footnote)
                    .foregroundStyle(DeckStyle.secondaryText)
            }
            Spacer(minLength: 0)
        }
        .lineLimit(2)
        .minimumScaleFactor(0.7)
        .multilineTextAlignment(.center)
        .frame(maxWidth: .infinity)
    }

    /// Title, the first line large, the second small.
    @ViewBuilder
    private func plain(height: CGFloat) -> some View {
        if isStateText {
            unavailable(short: height < 150)
        } else {
            plainValue(short: height < 120)
        }
    }

    /// `short`: a one-row cell (an iPhone in landscape), where the detail keeps one line.
    private func plainValue(short: Bool) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            header
            Spacer(minLength: 0)
            // A number reads large; on the iPhone a status sentence ("Waiting for data") stays a heading.
            Text(lines.main)
                .font(!DeckStyle.isPhone || lines.main.rangeOfCharacter(from: .decimalDigits) != nil
                      ? .system(.largeTitle, design: valueDesign).weight(.semibold)
                      : .title3.weight(.semibold))
                .monospacedDigit()
                .foregroundStyle(DeckStyle.text)
                .lineLimit(1)
                .minimumScaleFactor(0.5)
            if let detail = lines.detail {
                Text(detail)
                    .font(.footnote)
                    .foregroundStyle(DeckStyle.secondaryText)
                    .lineLimit(short ? 1 : 2)
                    .minimumScaleFactor(0.8)
            }
        }
    }

    /// Ring colours, outermost first: like the Fitness app's three rings, in system colours.
    private static let activityColors: [Color] = [Color(uiColor: .systemPink), Color(uiColor: .systemGreen),
                                                  Color(uiColor: .systemCyan)]

    /// Ring `i` and its legend label: the page theme's colours on the Claude and Codex pages
    /// (7.6 "Page themes"), otherwise the Fitness colours for both.
    private func activityColor(_ i: Int, text: Bool = false) -> Color {
        guard let p = theme?.palette(scheme) else { return Self.activityColors[i % Self.activityColors.count] }
        let list = text ? p.ringText : p.rings
        return Color(rgb: list[i % list.count])
    }

    /// A tile's large value: serif or monospaced on a themed page.
    private var valueDesign: Font.Design { theme?.fontDesign ?? .default }

    /// Like the Fitness app's Activity rings: the rings nested on one side, a legend with each
    /// ring's value and detail beside them (or under them on a tall, narrow card).
    private func activityRings(_ rings: [TileRing], size: CGSize) -> some View {
        let inner = CGSize(width: size.width - 2 * Self.padding, height: size.height - 2 * Self.padding)
        let side = inner.width >= inner.height * 1.3
        let diameter = side
            ? max(40, min(inner.height - 28 - 12, inner.width * 0.45))  // header + its gaps
            : max(40, min(inner.width, inner.height - 28 - 22 * CGFloat(rings.count)))
        let line = max(6, diameter / CGFloat(2 * rings.count + 2) * 0.9)
        let nested = ZStack {
            ForEach(Array(rings.enumerated()), id: \.offset) { i, ring in
                let d = diameter - CGFloat(i) * 2 * (line + 2)
                UsageRing(value: ring.value, mark: ring.mark,
                          color: activityColor(i), lineWidth: line)
                    .frame(width: max(d, line * 2), height: max(d, line * 2))
            }
        }
        .frame(width: diameter, height: diameter)
        let legend = VStack(alignment: .leading, spacing: side ? 4 : 2) {
            ForEach(Array(rings.enumerated()), id: \.offset) { i, ring in
                VStack(alignment: .leading, spacing: 0) {
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        Text(ring.label)
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(activityColor(i, text: true))
                        Text(ring.text)
                            .font(.subheadline.weight(.bold))
                            .fontDesign(valueDesign)
                            .monospacedDigit()
                            .foregroundStyle(ring.ahead == true ? DeckStyle.danger : DeckStyle.text)
                    }
                    if side, let detail = ring.detail {
                        Text(detail)
                            .font(.caption)
                            .foregroundStyle(DeckStyle.secondaryText)
                    }
                }
                .accessibilityElement(children: .combine)
            }
        }
        .lineLimit(1)
        .minimumScaleFactor(0.75)
        return VStack(alignment: .leading, spacing: 6) {
            header
            Spacer(minLength: 0)
            if side {
                HStack(spacing: 14) {
                    nested
                    legend
                    Spacer(minLength: 0)
                }
            } else {
                nested.frame(maxWidth: .infinity)
                Spacer(minLength: 4)
                legend
            }
            Spacer(minLength: 0)
        }
    }

    /// A tint without a chart colours the meter (protocol.md 7.6 `push`).
    private func ringColor(_ value: Double) -> Color {
        ahead ? DeckStyle.danger
            : tint != nil && mark == nil ? tintColor
            : (mark == nil && value >= 0.8 ? DeckStyle.warn : DeckStyle.ok)
    }

    /// Like the Batteries widget: a ring with the value in it, the note under it. A short card
    /// (one row on the iPhone in landscape) puts the text beside the ring instead.
    @ViewBuilder
    private func ring(_ value: Double, size: CGSize) -> some View {
        if size.height < 150 && size.width >= size.height {
            sideRing(value, size: size)
        } else {
            tallRing(value, size: size)
        }
    }

    /// Title on top; under it the ring on the left, the value, note and detail on the right.
    private func sideRing(_ value: Double, size: CGSize) -> some View {
        let inner = size.width - 2 * Self.padding
        let diameter = max(24, min(size.height - 2 * Self.padding - 28, inner * 0.42))
        return VStack(alignment: .leading, spacing: 6) {
            header
            Spacer(minLength: 0)
            HStack(spacing: 10) {
                UsageRing(value: value, mark: mark, color: ringColor(value),
                          lineWidth: max(5, diameter * 0.14))
                    .frame(width: diameter, height: diameter)
                VStack(alignment: .leading, spacing: 1) {
                    Text(lines.main)
                        .font(.title3.weight(.semibold))
                        .monospacedDigit()
                        .foregroundStyle(DeckStyle.text)
                        .lineLimit(1)
                        .minimumScaleFactor(0.6)
                    if let note {
                        Text(note)
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(ahead ? DeckStyle.danger : DeckStyle.secondaryText)
                            .lineLimit(2)
                            .minimumScaleFactor(0.8)
                    }
                    if let detail = lines.detail {
                        Text(detail)
                            .font(.caption)
                            .foregroundStyle(DeckStyle.secondaryText)
                            .lineLimit(1)
                            .minimumScaleFactor(0.8)
                    }
                }
                Spacer(minLength: 0)
            }
        }
    }

    private func tallRing(_ value: Double, size: CGSize) -> some View {
        let color = ringColor(value)
        // A short first line ("%34") goes in the ring; a longer one goes under it, and the ring
        // shows the value as a percentage.
        let inside = lines.main.count <= 6
        // On the iPhone the ring takes what the header and the text lines under it leave.
        let textLines = (inside ? 0 : 1) + (note == nil ? 0 : 1) + (lines.detail == nil ? 0 : 1)
        let reserved = 2 * Self.padding + 24 + 12 + 18 * CGFloat(textLines)
        // The iPad keeps its earlier ring size.
        let diameter = DeckStyle.isPhone
            ? max(28, min(size.width - 2 * Self.padding, size.height - reserved))
            : max(40, min(size.width - 36, size.height - 130))
        return VStack(spacing: 6) {
            header
            Spacer(minLength: 0)
            ZStack {
                UsageRing(value: value, mark: mark, color: color, lineWidth: max(8, diameter * 0.11))
                Text(inside ? lines.main : min(max(value, 0), 1).percentText)
                    .font(.title2.weight(.semibold))
                    .monospacedDigit()
                    .foregroundStyle(DeckStyle.text)
                    .lineLimit(1)
                    .minimumScaleFactor(0.5)
                    .padding(diameter * 0.18)
            }
            .frame(width: diameter, height: diameter)
            Spacer(minLength: 0)
            VStack(spacing: 1) {
                if !inside {
                    Text(lines.main)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(DeckStyle.text)
                }
                if let note {
                    Text(note)
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(ahead ? DeckStyle.danger : DeckStyle.secondaryText)
                }
                if let detail = lines.detail {
                    Text(detail)
                        .font(.footnote)
                        .foregroundStyle(DeckStyle.secondaryText)
                }
            }
            .lineLimit(1)
            .minimumScaleFactor(0.75)
            .multilineTextAlignment(.center)
        }
    }

    /// Like the Stocks widget: title and detail left, the value right, a line chart under them.
    /// `short`: a one-row cell (an iPhone in landscape) has no room for the chart; value and note stay.
    private func chart(_ series: [Double], short: Bool) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 1) {
                    Text(title)
                        .font(.headline)
                        .foregroundStyle(DeckStyle.text)
                    if let detail = lines.detail {
                        Text(detail)
                            .font(.footnote)
                            .foregroundStyle(DeckStyle.secondaryText)
                    }
                }
                .lineLimit(1)
                .minimumScaleFactor(0.8)
                Spacer(minLength: 4)
                VStack(alignment: .trailing, spacing: 4) {
                    Text(lines.main)
                        .font(.title2.weight(.semibold))
                        .fontDesign(valueDesign)
                        .monospacedDigit()
                        .foregroundStyle(DeckStyle.text)
                        .lineLimit(1)
                        .minimumScaleFactor(0.6)
                    if let badge { BadgePill(text: badge) }
                }
            }
            Spacer(minLength: 0)
            if !short {
                Sparkline(values: series, color: chartColor)
                    .frame(maxHeight: 110)
            }
            if let note {
                Text(note)
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(ahead ? DeckStyle.danger : DeckStyle.secondaryText)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
        }
    }

    /// Like a Reminders list widget: a header, then rows with a status dot, label and detail.
    private func list(_ rows: [TileRow], height: CGFloat) -> some View {
        // The header takes about 44 pt, each row `rowHeight`.
        let extra: CGFloat = (lines.detail == nil ? 0 : 20) + (note == nil ? 0 : 20)
        let fit = max(1, Int((height - 80 - extra) / rowHeight))
        return VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .firstTextBaseline) {
                Text(title)
                    .font(.title3.bold())
                    .foregroundStyle(DeckStyle.text)
                    .lineLimit(1)
                Spacer(minLength: 4)
                if let badge { BadgePill(text: badge) }
                Text(lines.main)
                    .font(.subheadline)
                    .foregroundStyle(DeckStyle.secondaryText)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
            }
            if let detail = lines.detail {
                Text(detail)
                    .font(.footnote)
                    .foregroundStyle(DeckStyle.secondaryText)
                    .lineLimit(1)
            }
            if let note {
                Text(note)
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(ahead ? DeckStyle.danger : DeckStyle.secondaryText)
                    .lineLimit(1)
            }
            Spacer().frame(height: 6)
            ForEach(Array(rows.prefix(fit).enumerated()), id: \.offset) { i, row in
                if i > 0 { Divider().padding(.leading, 44) }
                if row.info != nil, let onRowInfo {
                    InfoRowButton(row: row) { onRowInfo(row) }
                        // A smart stack routes its classified taps by these frames (7.6 "Stack").
                        .anchorPreference(key: InfoRowFramesKey.self, value: .bounds) {
                            [i: InfoRowAnchor(bounds: $0, row: row)]
                        }
                } else {
                    TileRowView(row: row)
                }
            }
            Spacer(minLength: 0)
        }
    }
}

/// One list row: a status dot in a tinted circle, the label and a short detail on the right.
/// Waiting is red.
private struct TileRowView: View {
    let row: TileRow
    /// Drawn with a chevron, like a navigation row: it opens the session detail.
    var tappable = false
    @Environment(\.pageTheme) private var theme
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let color: Color = switch row.status {
        case "waiting": DeckStyle.danger
        // The theme's colour on the Claude and Codex pages (7.6 "Page themes").
        case "running": theme.map { Color(rgb: $0.palette(scheme).running) } ?? DeckStyle.warn
        default: DeckStyle.neutral
        }
        HStack(spacing: 12) {
            if let mark = ToolMark(tool: row.tool) {
                // Home "Needs You": which AI the row is about, in its own colour (protocol.md 7.6).
                let tint = Color(rgb: mark.theme.palette(scheme).chart)
                Circle()
                    .fill(tint.opacity(0.2))
                    .frame(width: 32, height: 32)
                    .overlay(Image(systemName: mark.symbol)
                        .font(.system(size: 14, weight: .bold))
                        .foregroundStyle(tint))
                    .overlay(alignment: .topTrailing) {
                        // Waiting keeps its red dot; a finished turn gets none.
                        if row.status == "waiting" {
                            Circle().fill(DeckStyle.danger).frame(width: 10, height: 10)
                        }
                    }
                    .accessibilityLabel(mark.name)
            } else {
                Circle()
                    .fill(color.opacity(0.2))
                    .frame(width: 32, height: 32)
                    .overlay(Circle().fill(color).frame(width: 11, height: 11))
                    .accessibilityHidden(true)
            }
            Text(row.label)
                .font(.headline)
                .foregroundStyle(row.status == "waiting" ? DeckStyle.danger : DeckStyle.text)
                .lineLimit(1)
            Spacer(minLength: 4)
            if let detail = row.detail {
                Text(detail)
                    .font(.subheadline)
                    .monospacedDigit()
                    .foregroundStyle(DeckStyle.secondaryText)
                    .lineLimit(1)
            }
            if tappable {
                Image(systemName: "chevron.right")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(Color(uiColor: .tertiaryLabel))
                    .accessibilityHidden(true)
            }
        }
        .padding(.vertical, 8)
        .contentShape(Rectangle())
    }
}

/// The AI a "Needs You" row is about (`TileRow.tool`, protocol.md 7.6): its theme colour, a
/// symbol and a name for VoiceOver. Nil for any other row or an unknown value.
private struct ToolMark {
    let theme: PageTheme
    let symbol: String
    let name: String

    init?(tool: String?) {
        switch tool {
        case NeedsYou.claudeTool: (theme, symbol, name) = (.claude, "asterisk", "Claude")
        case NeedsYou.codexTool: (theme, symbol, name) = (.codex, "chevron.left.forwardslash.chevron.right", "Codex")
        case NeedsYou.antigravityTool: (theme, symbol, name) = (.antigravity, "atom", "Antigravity")
        default: return nil
        }
    }
}

/// A row with `info` (protocol.md 7.6): a tap opens the session detail. Classified like a touch
/// on a stacked tile (`StackTouch`): a finger that moved more than the slop was a swipe (maybe a
/// page swipe) and opens nothing.
private struct InfoRowButton: View {
    let row: TileRow
    let action: () -> Void
    @GestureState private var pressed = false
    /// The finger went past the slop at some point: a swipe, even if it came back.
    @State private var moved = false

    var body: some View {
        TileRowView(row: row, tappable: true)
            .background(RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(DeckStyle.pressedOverlay)
                .padding(.horizontal, -6)
                .opacity(pressed ? 1 : 0))
            .gesture(
                DragGesture(minimumDistance: 0)
                    .updating($pressed) { g, state, _ in state = Self.isTap(g.translation) }
                    .onChanged { g in if !Self.isTap(g.translation) { moved = true } }
                    .onEnded { g in
                        if !moved, Self.isTap(g.translation) { action() }
                        moved = false
                    }
            )
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(.isButton)
            .accessibilityHint("Shows session details")
            .accessibilityAction { action() }
    }

    /// Moved no more than `StackTouch.slop` (10 pt) from where it began.
    private static func isTap(_ t: CGSize) -> Bool {
        Double((t.width * t.width + t.height * t.height).squareRoot()) <= StackTouch.slop
    }
}

/// A ring from the top, clockwise, over a track of the same colour. A `mark` (time passed in a
/// limit window) is drawn as a short notch across the ring.
private struct UsageRing: View {
    let value: Double
    let mark: Double?
    let color: Color
    let lineWidth: CGFloat

    var body: some View {
        ZStack {
            Circle().stroke(color.opacity(0.25), lineWidth: lineWidth)
            Circle()
                .trim(from: 0, to: min(max(value, 0), 1))
                .stroke(color, style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))
                .rotationEffect(.degrees(-90))
            if let mark {
                GeometryReader { geo in
                    let r = min(geo.size.width, geo.size.height) / 2
                    Capsule()
                        .fill(DeckStyle.text)
                        .frame(width: 3, height: lineWidth + 6)
                        .offset(y: -(r))
                        .rotationEffect(.degrees(360 * min(max(mark, 0), 1)))
                        .frame(width: geo.size.width, height: geo.size.height)
                }
            }
        }
        .padding(lineWidth / 2)
        .accessibilityHidden(true)
    }
}

/// A line chart with a soft fill and a dotted line at the first value, oldest on the left.
private struct Sparkline: View {
    let values: [Double]
    let color: Color

    var body: some View {
        GeometryReader { geo in
            let w = geo.size.width, h = geo.size.height
            let y = { (v: Double) in h - 2 - (h - 4) * CGFloat(min(max(v, 0), 1)) }
            let pts = values.enumerated().map { i, v in
                CGPoint(x: w * CGFloat(i) / CGFloat(values.count - 1), y: y(v))
            }
            ZStack {
                Path { p in
                    p.move(to: CGPoint(x: 0, y: y(values[0])))
                    p.addLine(to: CGPoint(x: w, y: y(values[0])))
                }
                .stroke(DeckStyle.secondaryText.opacity(0.6), style: StrokeStyle(lineWidth: 1, dash: [1.5, 3]))
                Path { p in
                    p.addLines(pts)
                    p.addLine(to: CGPoint(x: w, y: h))
                    p.addLine(to: CGPoint(x: 0, y: h))
                    p.closeSubpath()
                }
                .fill(LinearGradient(colors: [color.opacity(0.35), color.opacity(0)], startPoint: .top,
                                     endPoint: .bottom))
                Path { p in p.addLines(pts) }
                    .stroke(color, style: StrokeStyle(lineWidth: 2, lineJoin: .round))
            }
        }
        .accessibilityHidden(true)
    }
}
