import DeckCore
import SwiftUI

/// A dashboard tile (protocol.md 7.6): a key whose state has a `subtitle`. Shows the host's
/// title, the subtitle (first line large, second line small) and `value` as a meter. A tile
/// without an action is display-only: it is not dimmed and sends nothing. A tile with one
/// behaves like a key: down, up and cancel (K7).
struct TileView: View {
    let title: String
    let subtitle: String
    let value: Double?
    /// History, oldest first, 0...1 (protocol.md 7.6); drawn instead of the meter.
    let series: [Double]?
    /// Elapsed share of a limit window, drawn as a notch on the meter (protocol.md 7.6).
    let mark: Double?
    /// One short line under the meter, red when usage is ahead of `mark` (protocol.md 7.6).
    let note: String?
    /// A short list, e.g. Claude Code sessions (protocol.md 7.6); as many rows as fit are drawn.
    let rows: [TileRow]?
    let badge: String?
    /// The host says the tile has an action it can run now.
    let enabled: Bool
    /// The iPad is connected; a disconnected deck dims everything.
    let connected: Bool
    let onDown: () -> Void
    let onUp: () -> Void
    let onCancel: () -> Void
    @State private var isDown = false

    var body: some View {
        let lines = subtitle.split(separator: "\n", maxSplits: 1, omittingEmptySubsequences: false)
        let main = lines.first.map(String.init) ?? ""
        let detail = lines.count > 1 ? String(lines[1]) : nil
        GeometryReader { geo in
            let big = geo.size.height > 150
            ZStack(alignment: .topLeading) {
                KeySlab(pressed: isDown, enabled: connected)
                VStack(alignment: .leading, spacing: 6) {
                    HStack(alignment: .top) {
                        Text(title)
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(DeckStyle.secondaryText)
                            .lineLimit(1)
                        Spacer(minLength: 4)
                        if let badge { BadgePill(text: badge) }
                    }
                    Spacer(minLength: 0)
                    Text(main)
                        .font(.system(size: big ? 40 : 28, weight: .semibold))
                        .foregroundStyle(isDown ? DeckStyle.accent : DeckStyle.text)
                        .lineLimit(1)
                        .minimumScaleFactor(0.5)
                    if let rows, !rows.isEmpty, geo.size.height >= 132 {
                        // Title, big line and detail take about 110 pt; each row about 22 pt.
                        // A one-cell tile shows only the counts.
                        let fit = Int((geo.size.height - 110) / 22)
                        VStack(alignment: .leading, spacing: 4) {
                            ForEach(Array(rows.prefix(fit).enumerated()), id: \.offset) { _, row in
                                TileRowView(row: row)
                            }
                        }
                    } else if let series, series.count > 1 {
                        Sparkline(values: series)
                            .frame(maxHeight: big ? 64 : 36)
                    } else if let value {
                        Meter(value: value, mark: mark)
                    }
                    if let note {
                        let ahead = (value ?? 0) >= 1 || (value ?? 0) > (mark ?? 1)
                        Text(note)
                            .font(.system(size: 13, weight: .medium))
                            .foregroundStyle(ahead ? DeckStyle.danger : DeckStyle.secondaryText)
                            .lineLimit(1)
                            .minimumScaleFactor(0.8)
                    }
                    if let detail {
                        Text(detail)
                            .font(.system(size: 13))
                            .foregroundStyle(DeckStyle.secondaryText)
                            .lineLimit(note == nil ? 2 : 1)
                            .minimumScaleFactor(0.8)
                    }
                }
                .padding(16)
                .opacity(connected ? 1 : 0.5)
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(enabled ? .isButton : [])
        .scaleEffect(isDown ? 0.97 : 1)
        .animation(.easeOut(duration: 0.08), value: isDown)
        .sensoryFeedback(.impact(weight: .medium), trigger: isDown) { _, new in new }
        .contentShape(Rectangle())
        .gesture(
            DragGesture(minimumDistance: 0)
                .onChanged { _ in
                    guard enabled, !isDown else { return }
                    isDown = true
                    onDown()
                }
                .onEnded { _ in
                    guard isDown else { return }
                    isDown = false
                    onUp()
                }
        )
        .allowsHitTesting(enabled || isDown)
        .onDisappear {
            guard isDown else { return }
            isDown = false
            onCancel()
        }
    }
}

/// One list row: a status dot, the label and a short detail on the right. Waiting is red.
private struct TileRowView: View {
    let row: TileRow

    var body: some View {
        let color: Color = switch row.status {
        case "waiting": DeckStyle.danger
        case "running": DeckStyle.ok
        default: DeckStyle.secondaryText
        }
        HStack(spacing: 8) {
            Circle().fill(color).frame(width: 8, height: 8)
            Text(row.label)
                .font(.system(size: 14, weight: row.status == "waiting" ? .semibold : .regular))
                .foregroundStyle(row.status == "waiting" ? DeckStyle.danger : DeckStyle.text)
                .lineLimit(1)
            Spacer(minLength: 4)
            if let detail = row.detail {
                Text(detail)
                    .font(.system(size: 13).monospacedDigit())
                    .foregroundStyle(DeckStyle.secondaryText)
                    .lineLimit(1)
            }
        }
    }
}

/// A small amber line chart with a soft fill, oldest value on the left.
private struct Sparkline: View {
    let values: [Double]

    var body: some View {
        GeometryReader { geo in
            let w = geo.size.width, h = geo.size.height
            let pts = values.enumerated().map { i, v in
                CGPoint(x: w * CGFloat(i) / CGFloat(values.count - 1),
                        y: h - 2 - (h - 4) * CGFloat(min(max(v, 0), 1)))
            }
            let line = Path { p in p.addLines(pts) }
            ZStack {
                Path { p in
                    p.addLines(pts)
                    p.addLine(to: CGPoint(x: w, y: h))
                    p.addLine(to: CGPoint(x: 0, y: h))
                    p.closeSubpath()
                }
                .fill(DeckStyle.accent.opacity(0.15))
                line.stroke(DeckStyle.accent, style: StrokeStyle(lineWidth: 2, lineJoin: .round))
            }
        }
        .accessibilityHidden(true)
    }
}

/// A 0...1 bar in a recessed well, amber like the deck's accent. With a `mark` (time passed in
/// the limit window) it draws a notch there, and turns red when usage is ahead of that pace.
private struct Meter: View {
    let value: Double
    var mark: Double?

    var body: some View {
        let v = min(max(value, 0), 1)
        let ahead = mark.map { v > $0 } ?? false
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                Capsule().fill(DeckStyle.well).frame(height: 8)
                Capsule().fill(ahead ? DeckStyle.danger : DeckStyle.accent)
                    .frame(width: geo.size.width * v, height: 8)
                if let mark {
                    RoundedRectangle(cornerRadius: 1)
                        .fill(DeckStyle.text)
                        .frame(width: 2, height: 14)
                        .offset(x: geo.size.width * min(max(mark, 0), 1) - 1)
                }
            }
            .frame(height: geo.size.height)
        }
        .frame(height: mark == nil ? 8 : 14)
        .accessibilityHidden(true)
    }
}
