import DeckCore
import SwiftUI

/// The curve of the EQ page (FLStudioEQ.swift): drawn here from the bands' values, a point per band. Dragging a
/// point moves its frequency and gain, two fingers on the curve change the selected band's Q, and two points can
/// be dragged at once. Display only: moves go out as the page's own controls (security.md K1).
struct FLEQCurveView: View {
    let template: FLEQTemplate
    let bands: [FLEQBandInfo]
    let gainScale: Double
    let outputDB: Double
    /// FL Studio's output spectrum from the Mac (0...1 per band), drawn behind the bands; nil when off.
    let spectrum: [Double]?
    let selected: Int?
    let enabled: Bool
    let select: (Int) -> Void
    let move: (Int, FLEQField, FaderPhase, Double) -> Void

    /// Where each dragged point started, by band: frequency in Hz and gain in dB.
    @State private var drags: [Int: CGPoint] = [:]
    @State private var pinchStart: Double?
    /// The dB range while points are dragged: a drag past ±12 dB must not rescale the gain under the finger.
    @State private var dragRange: Double?

    private static let low = 10.0, high = 30000.0
    private static let gridHz: [Double] = [20, 50, 100, 200, 500, 1000, 2000, 5000, 10000, 20000]

    /// As tall as the bands need: ±6, ±12 or ±30 dB, like Pro-Q's own display ranges. FL Studio does not pass on
    /// Pro-Q's chosen range (tried 2026-12-16), so the bands decide.
    private var range: Double {
        if let dragRange { return dragRange }
        let most = bands.compactMap { $0.filter(template) }.filter(\.shape.hasGain)
            .map { abs($0.gain * gainScale) }.max() ?? 0
        return [6.0, 12, 30].first { $0 >= most + 0.5 } ?? 30
    }

    var body: some View {
        GeometryReader { geo in
            let size = geo.size
            ZStack {
                Canvas { context, size in draw(&context, size) }
                ForEach(bands) { band in
                    if let filter = band.filter(template) {
                        point(band, filter, size)
                    }
                }
            }
            .coordinateSpace(.named(Self.space))
            .contentShape(Rectangle())
            .simultaneousGesture(pinch)
        }
        .background(RoundedRectangle(cornerRadius: DeckStyle.keyRadius).fill(DeckStyle.surface))
        .clipShape(RoundedRectangle(cornerRadius: DeckStyle.keyRadius))
    }

    private static let space = "eqCurve"

    // MARK: Mapping

    private func x(_ hz: Double, _ w: CGFloat) -> CGFloat {
        CGFloat(log(hz / Self.low) / log(Self.high / Self.low)) * w
    }

    private func hz(_ x: CGFloat, _ w: CGFloat) -> Double {
        Self.low * pow(Self.high / Self.low, Double(min(max(x / max(w, 1), 0), 1)))
    }

    private func y(_ db: Double, _ h: CGFloat) -> CGFloat {
        h / 2 - CGFloat(db / range) * (h / 2 - 16)
    }

    private func db(_ y: CGFloat, _ h: CGFloat) -> Double {
        Double((h / 2 - y) / max(h / 2 - 16, 1)) * range
    }

    /// Where a band's point sits: on its gain, on the curve for a cut, on 0 dB otherwise.
    private func pointDB(_ f: FLEQFilter) -> Double {
        switch f.shape {
        case .bell, .tiltShelf, .flatTilt: return f.gain * gainScale
        case .lowShelf, .highShelf: return f.gain * gainScale / 2
        case .lowCut, .highCut: return FLEQCurve.gain(f, at: f.frequency)
        case .notch, .bandPass, .allPass: return 0
        }
    }

    // MARK: Drawing

    private func draw(_ context: inout GraphicsContext, _ size: CGSize) {
        let w = size.width, h = size.height
        for f in Self.gridHz {
            let px = x(f, w)
            context.stroke(Path { $0.move(to: CGPoint(x: px, y: 0)); $0.addLine(to: CGPoint(x: px, y: h)) },
                           with: .color(DeckStyle.separator.opacity(0.5)), lineWidth: 1)
            let label = f >= 1000 ? "\(Int(f / 1000))k" : "\(Int(f))"
            context.draw(Text(label).font(.caption2).foregroundStyle(DeckStyle.secondaryText),
                         at: CGPoint(x: px + 3, y: h - 6), anchor: .bottomLeading)
        }
        let step = range > 12 ? 10.0 : range / 2
        for db in stride(from: -range, through: range, by: step) {
            let py = y(db, h)
            context.stroke(Path { $0.move(to: CGPoint(x: 0, y: py)); $0.addLine(to: CGPoint(x: w, y: py)) },
                           with: .color(DeckStyle.separator.opacity(db == 0 ? 1 : 0.35)), lineWidth: 1)
            if abs(db) < range {
                context.draw(Text(db > 0 ? "+\(Int(db))" : "\(Int(db))").font(.caption2).foregroundStyle(.yellow),
                             at: CGPoint(x: w - 6, y: py - 2), anchor: .bottomTrailing)
            }
        }
        if let spectrum, spectrum.count > 1 { drawSpectrum(&context, size, spectrum) }
        let count = max(Int(w / 3), 2)
        let hzs = FLEQCurve.frequencies(count)
        let on = bands.filter(\.enabled)
        // Each band on its own, faint; the selected one stronger.
        for band in on {
            guard let filter = band.filter(template) else { continue }
            let gains = FLEQCurve.response([filter], gainScale: gainScale, at: hzs)
            var fill = Path()
            fill.move(to: CGPoint(x: 0, y: y(0, h)))
            for (f, g) in zip(hzs, gains) { fill.addLine(to: CGPoint(x: x(f, w), y: clamp(y(g, h), h))) }
            fill.addLine(to: CGPoint(x: w, y: y(0, h)))
            fill.closeSubpath()
            context.fill(fill, with: .color(band.color.opacity(band.id == selected ? 0.3 : 0.12)))
        }
        let main = on.filter { $0.inMainCurve(template) }.compactMap { $0.filter(template) }
        let total = FLEQCurve.response(main, gainScale: gainScale, outputDB: outputDB, at: hzs)
        var line = Path()
        for (i, (f, g)) in zip(hzs, total).enumerated() {
            let p = CGPoint(x: x(f, w), y: clamp(y(g, h), h))
            if i == 0 { line.move(to: p) } else { line.addLine(to: p) }
        }
        context.stroke(line, with: .color(.yellow), lineWidth: 2.5)
    }

    /// The spectrum on its own scale, like Pro-Q's analyzer: 0 dBFS at the top, -90 at the bottom.
    private func drawSpectrum(_ context: inout GraphicsContext, _ size: CGSize, _ levels: [Double]) {
        let w = size.width, h = size.height
        let points = FLEQSpectrum.points(levels).map { p in
            CGPoint(x: x(p.hz, w), y: min(max(CGFloat(p.db / FLEQSpectrum.floorDB) * h, 0), h))
        }
        guard let first = points.first, let last = points.last else { return }
        var area = Path()
        area.move(to: CGPoint(x: first.x, y: h))
        for p in points { area.addLine(to: p) }
        area.addLine(to: CGPoint(x: last.x, y: h))
        area.closeSubpath()
        let shade = Gradient(colors: [DeckStyle.text.opacity(0.22), DeckStyle.text.opacity(0.04)])
        context.fill(area, with: .linearGradient(shade, startPoint: .zero, endPoint: CGPoint(x: 0, y: h)))
    }

    private func clamp(_ y: CGFloat, _ h: CGFloat) -> CGFloat { min(max(y, -40), h + 40) }

    // MARK: Points

    private func point(_ band: FLEQBandInfo, _ filter: FLEQFilter, _ size: CGSize) -> some View {
        let isSelected = band.id == selected
        let diameter: CGFloat = isSelected ? 34 : 28
        return Text("\(band.id + 1)")
            .font(.system(size: isSelected ? 15 : 13, weight: .bold))
            .foregroundStyle(band.enabled ? Color.black : DeckStyle.secondaryText)
            .frame(width: diameter, height: diameter)
            .background(Circle().fill(band.enabled ? band.color : DeckStyle.offFill))
            .overlay(Circle().stroke(isSelected ? Color.white : Color.black, lineWidth: isSelected ? 3 : 2))
            .frame(width: 48, height: 48)
            .contentShape(Circle())
            .gesture(drag(band, filter, size))
            .onTapGesture { select(band.id) }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Band \(band.id + 1), \(filter.shape.title)")
            .accessibilityValue(FLStudioEQ.text(template, .frequency, band.values[.frequency]) + ", "
                                + FLStudioEQ.text(template, .gain, band.values[.gain]))
            .accessibilityAddTraits(isSelected ? .isSelected : [])
            .accessibilityAdjustableAction { direction in
                guard enabled, filter.shape.hasGain, band.values[.gain] != nil,
                      let scale = template.fields[.gain]?.scale else { return }
                let next = scale.value(ofReal: filter.gain + (direction == .increment ? 0.5 : -0.5))
                move(band.id, .gain, .begin, next)
                move(band.id, .gain, .end, next)
            }
            .position(x: x(filter.frequency, size.width), y: min(max(y(pointDB(filter), size.height), 0), size.height))
    }

    private func drag(_ band: FLEQBandInfo, _ filter: FLEQFilter, _ size: CGSize) -> some Gesture {
        DragGesture(minimumDistance: 2, coordinateSpace: .named(Self.space))
            .onChanged { g in
                guard enabled else { return }
                let first = drags[band.id] == nil
                if first {
                    if drags.isEmpty { dragRange = range }
                    select(band.id)
                    drags[band.id] = CGPoint(x: x(filter.frequency, size.width), y: y(pointDB(filter), size.height))
                }
                guard let start = drags[band.id] else { return }
                send(band, filter, start, g.translation, size, first ? .begin : .change)
            }
            .onEnded { g in
                guard let start = drags.removeValue(forKey: band.id) else { return }
                send(band, filter, start, g.translation, size, .end)
                if drags.isEmpty { dragRange = nil }
            }
    }

    private func send(_ band: FLEQBandInfo, _ filter: FLEQFilter, _ start: CGPoint, _ t: CGSize, _ size: CGSize,
                      _ phase: FaderPhase) {
        guard let fScale = template.fields[.frequency]?.scale, let gScale = template.fields[.gain]?.scale else { return }
        move(band.id, .frequency, phase, fScale.value(ofReal: hz(start.x + t.width, size.width)))
        guard filter.shape.hasGain else { return }
        // The point of a shelf sits at half its gain.
        let factor = [.lowShelf, .highShelf].contains(filter.shape) ? 2.0 : 1.0
        let gain = db(start.y + t.height, size.height) * factor / max(gainScale, 0.01)
        move(band.id, .gain, phase, gScale.value(ofReal: gain))
    }

    /// Two fingers: the selected band's Q, wider apart is narrower.
    private var pinch: some Gesture {
        MagnifyGesture()
            .onChanged { g in
                // Two fingers on two points drag them; only a pinch elsewhere is Q.
                guard enabled, drags.isEmpty, let b = selected, let band = bands.first(where: { $0.id == b }),
                      let scale = template.fields[.q]?.scale else { return }
                let first = pinchStart == nil
                if first { pinchStart = band.values[.q].flatMap(scale.real) ?? 1 }
                guard let start = pinchStart else { return }
                move(b, .q, first ? .begin : .change, scale.value(ofReal: start * Double(g.magnification)))
            }
            .onEnded { g in
                // A pinch that began always ends, even if a point is dragged by now.
                let began = pinchStart
                pinchStart = nil
                guard let start = began, let b = selected, let scale = template.fields[.q]?.scale else { return }
                move(b, .q, .end, scale.value(ofReal: start * Double(g.magnification)))
            }
    }
}
