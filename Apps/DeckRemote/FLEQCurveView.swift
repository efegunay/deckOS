import DeckCore
import SwiftUI

/// The curve of the EQ page (FLStudioEQ.swift): drawn here from the bands' values, a point per band. Dragging a
/// point moves its frequency and gain, two fingers on the curve change the selected band's Q, and two points can
/// be dragged at once. Holding a point still for a moment solos its band while the finger stays down ("listen"),
/// and the point can then be swept to find a frequency. With a focus window the curve shows only that range.
/// Display only: moves go out as the page's own controls (security.md K1).
struct FLEQCurveView: View {
    let template: FLEQTemplate
    let bands: [FLEQBandInfo]
    let gainScale: Double
    let outputDB: Double
    /// FL Studio's output spectrum from the Mac (0...1 per band), drawn behind the bands; nil when off.
    let spectrum: [Double]?
    let selected: Int?
    let enabled: Bool
    /// The frequencies shown (focus), or nil for the whole range.
    var window: ClosedRange<Double>?
    let select: (Int) -> Void
    let move: (Int, FLEQField, FaderPhase, Double) -> Void
    /// A point held still: its band's solo on (true) until the finger lifts (false).
    var listen: (Int, Bool) -> Void = { _, _ in }
    /// The band the page is soloing for a hold, for the headphones mark.
    var listening: Int?
    /// Fine precision (1/4x): scales drag and pinch deltas without moving the start point.
    var fine = false
    /// Draws its own card background and rounded corners; false when nested inside a curve card.
    var framed = true
    /// Space reserved at the top for floating range/readout pills so the plot and points never sit under them.
    var topInset: CGFloat = 0

    /// Where each dragged point started, by band: frequency in Hz and gain in dB.
    @State private var drags: [Int: CGPoint] = [:]
    /// Precision scale captured when each point drag began, so toggling mid-drag never jumps.
    @State private var dragScale: [Int: CGFloat] = [:]
    @State private var pinchStart: Double?
    @State private var pinchScale: Double?
    /// The dB range while points are dragged: a drag past ±12 dB must not rescale the gain under the finger.
    @State private var dragRange: Double?
    /// The window while points are dragged, for the same reason.
    @State private var dragWindow: ClosedRange<Double>?
    /// Touched points that have not moved yet: a tap selects, a still hold listens.
    @State private var still: Set<Int> = []
    /// The band whose hold asked for listen, until its finger lifts.
    @State private var held: Int?
    /// One per touch, so a timer from an earlier touch of the same point does nothing.
    @State private var touches: [Int: UUID] = [:]
    /// DYN handles being dragged: where each started, in points of the curve.
    @State private var dynDrags: [Int: CGFloat] = [:]
    @State private var dynScale: [Int: CGFloat] = [:]
    @Environment(\.scenePhase) private var scenePhase

    static let fullLow = 10.0, fullHigh = 30000.0
    private var shownWindow: ClosedRange<Double> { dragWindow ?? window ?? Self.fullLow...Self.fullHigh }
    private var low: Double { shownWindow.lowerBound }
    private var high: Double { shownWindow.upperBound }
    private static let gridHz: [Double] = [20, 50, 100, 200, 500, 1000, 2000, 5000, 10000, 20000]
    /// Extra lines when zoomed in.
    private static let fineHz: [Double] = [30, 40, 70, 150, 300, 400, 700, 1500, 3000, 4000, 7000, 15000]
    /// How long a point is held still before its band is heard alone.
    private static let listenDelay = Duration.milliseconds(350)

    /// As tall as the bands need: ±6, ±12 or ±30 dB, like Pro-Q's own display ranges. FL Studio does not pass on
    /// Pro-Q's chosen range (tried 2026-12-16), so the bands decide.
    private var range: Double {
        if let dragRange { return dragRange }
        let most = bands.flatMap { [$0.filter(template), $0.dynamicFilter(template)].compactMap { $0 } }
            .filter(\.shape.hasGain).map { abs($0.gain * gainScale) }.max() ?? 0
        return [6.0, 12, 30].first { $0 >= most + 0.5 } ?? 30
    }

    var body: some View {
        GeometryReader { geo in
            let size = geo.size
            ZStack {
                Canvas { context, size in draw(&context, size) }
                ForEach(bands) { band in
                    if let dynamic = band.dynamicFilter(template), band.enabled {
                        dynHandle(band, dynamic, size)
                    }
                }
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
        // A drag the system cancels (app to the background, a system gesture, the point gone) never ends.
        .onChange(of: scenePhase) { if scenePhase != .active { releaseAll() } }
        // A handle that goes away mid-drag (dynamics or the band turned off, a shape without gain) never ends.
        .onChange(of: handleIDs) {
            for b in dynDrags.keys where !handleIDs.contains(b) { endDynamic(b) }
        }
        .onChange(of: bands.map(\.id)) {
            let ids = Set(bands.map(\.id))
            let touched = Set(drags.keys).union(still).union(held.map { [$0] } ?? []).union(dynDrags.keys)
            if !touched.isSubset(of: ids) { releaseAll() }
        }
        .background(framed ? DeckStyle.surface : Color.clear,
                    in: RoundedRectangle(cornerRadius: framed ? DeckStyle.keyRadius : 0))
        .clipShape(RoundedRectangle(cornerRadius: framed ? DeckStyle.keyRadius : 0))
    }

    private static let space = "eqCurve"

    /// Bands that show a DYN handle.
    private var handleIDs: Set<Int> {
        Set(bands.filter { $0.enabled && $0.dynamicFilter(template) != nil }.map(\.id))
    }

    /// Ends a DYN drag where the band's range is now, and lets go of the frozen scale if nothing else holds it.
    private func endDynamic(_ b: Int) {
        dynScale.removeValue(forKey: b)
        guard dynDrags.removeValue(forKey: b) != nil else { return }
        if let v = bands.first(where: { $0.id == b })?.values[.dynamicRange] { move(b, .dynamicRange, .end, v) }
        releaseFrozen()
    }

    /// The scale and window stay put while any point or DYN handle is under a finger.
    private func releaseFrozen() {
        guard drags.isEmpty && dynDrags.isEmpty else { return }
        dragRange = nil
        if still.isEmpty { dragWindow = nil }
    }

    // MARK: Mapping

    private func x(_ hz: Double, _ w: CGFloat) -> CGFloat {
        CGFloat(log(hz / low) / log(high / low)) * w
    }

    private func hz(_ x: CGFloat, _ w: CGFloat) -> Double {
        low * pow(high / low, Double(min(max(x / max(w, 1), 0), 1)))
    }

    private func y(_ db: Double, _ h: CGFloat) -> CGFloat {
        let usable = max(h - topInset, 32)
        let mid = topInset + usable / 2
        return mid - CGFloat(db / range) * max(usable / 2 - 16, 1)
    }

    private func db(_ y: CGFloat, _ h: CGFloat) -> Double {
        let usable = max(h - topInset, 32)
        let mid = topInset + usable / 2
        return Double((mid - y) / max(usable / 2 - 16, 1)) * range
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
        let zoomed = high / low < 300
        for f in Self.gridHz + (zoomed ? Self.fineHz : []) where f > low && f < high {
            let px = x(f, w)
            context.stroke(Path { $0.move(to: CGPoint(x: px, y: 0)); $0.addLine(to: CGPoint(x: px, y: h)) },
                           with: .color(DeckStyle.separator.opacity(0.5)), lineWidth: 1)
            let label = f >= 1000 ? (f.truncatingRemainder(dividingBy: 1000) == 0 ? "\(Int(f / 1000))k"
                                                                                   : "\(f / 1000)k") : "\(Int(f))"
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
        drawSelectedRange(&context, size)
        let count = max(Int(w / 3), 2)
        let hzs = FLEQCurve.frequencies(count, low: low, high: high)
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
        drawDynamics(&context, size, hzs, on, total)
    }

    /// Dynamic EQ (design "A · Odak"): where the curve goes when the dynamic bands act fully, dashed, with the
    /// selected band's dynamic reach shaded.
    private func drawDynamics(_ context: inout GraphicsContext, _ size: CGSize, _ hzs: [Double],
                              _ on: [FLEQBandInfo], _ total: [Double]) {
        guard on.contains(where: { $0.dynamicDB(template) != nil }) else { return }
        let w = size.width, h = size.height
        let main = on.filter { $0.inMainCurve(template) }.compactMap { $0.dynamicFilter(template) ?? $0.filter(template) }
        let moved = FLEQCurve.response(main, gainScale: gainScale, outputDB: outputDB, at: hzs)
        if let band = on.first(where: { $0.id == selected }), let f = band.filter(template),
           let d = band.dynamicFilter(template) {
            let still = FLEQCurve.response([f], gainScale: gainScale, at: hzs)
            let reach = FLEQCurve.response([d], gainScale: gainScale, at: hzs)
            var shade = Path()
            for (i, (hz, g)) in zip(hzs, reach).enumerated() {
                let p = CGPoint(x: x(hz, w), y: clamp(y(g, h), h))
                if i == 0 { shade.move(to: p) } else { shade.addLine(to: p) }
            }
            for (hz, g) in zip(hzs, still).reversed() { shade.addLine(to: CGPoint(x: x(hz, w), y: clamp(y(g, h), h))) }
            shade.closeSubpath()
            context.fill(shade, with: .color(Color.cyan.opacity(0.18)))
        }
        guard moved != total else { return }
        var line = Path()
        for (i, (hz, g)) in zip(hzs, moved).enumerated() {
            let p = CGPoint(x: x(hz, w), y: clamp(y(g, h), h))
            if i == 0 { line.move(to: p) } else { line.addLine(to: p) }
        }
        context.stroke(line, with: .color(.cyan), style: StrokeStyle(lineWidth: 1.5, dash: [6, 5]))
    }

    /// The selected band's width as a shaded column with dashed edges, and a dashed line through its centre, as
    /// in the design: where the band acts, at a glance.
    private func drawSelectedRange(_ context: inout GraphicsContext, _ size: CGSize) {
        guard let band = bands.first(where: { $0.id == selected }), band.enabled,
              let f = band.filter(template), shownWindow.contains(f.frequency) else { return }
        let w = size.width, h = size.height
        // A bell's bandwidth in octaves from its Q; the cuts and shelves get the same width around their corner.
        let octaves = 2 * asinh(1 / (2 * max(f.q, 0.025))) / log(2)
        let half = pow(2, min(octaves, 8) / 2)
        let lo = x(f.frequency / half, w), hi = x(f.frequency * half, w), mid = x(f.frequency, w)
        context.fill(Path(CGRect(x: lo, y: 0, width: max(hi - lo, 1), height: h)),
                     with: .color(band.color.opacity(0.1)))
        let dashed = StrokeStyle(lineWidth: 1, dash: [5, 5])
        for px in [lo, hi] {
            context.stroke(Path { $0.move(to: CGPoint(x: px, y: 0)); $0.addLine(to: CGPoint(x: px, y: h)) },
                           with: .color(band.color.opacity(0.6)), style: dashed)
        }
        context.stroke(Path { $0.move(to: CGPoint(x: mid, y: 0)); $0.addLine(to: CGPoint(x: mid, y: h)) },
                       with: .color(band.color.opacity(0.45)), style: dashed)
    }

    /// The spectrum on its own scale, like Pro-Q's analyzer: 0 dBFS at the top, -90 at the bottom.
    private func drawSpectrum(_ context: inout GraphicsContext, _ size: CGSize, _ levels: [Double]) {
        let w = size.width, h = size.height
        let usable = max(h - topInset, 1)
        let points = FLEQSpectrum.points(levels).map { p in
            CGPoint(x: x(p.hz, w), y: topInset + min(max(CGFloat(p.db / FLEQSpectrum.floorDB) * usable, 0), usable))
        }
        guard let first = points.first, let last = points.last else { return }
        var area = Path()
        area.move(to: CGPoint(x: first.x, y: h))
        for p in points { area.addLine(to: p) }
        area.addLine(to: CGPoint(x: last.x, y: h))
        area.closeSubpath()
        let shade = Gradient(colors: [DeckStyle.text.opacity(0.22), DeckStyle.text.opacity(0.04)])
        context.fill(area, with: .linearGradient(shade, startPoint: CGPoint(x: 0, y: topInset), endPoint: CGPoint(x: 0, y: h)))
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
            .background {
                // The selected point's halo, as in the design.
                if isSelected && band.enabled {
                    Circle().fill(band.color.opacity(0.25)).frame(width: 80, height: 80)
                }
            }
            .contentShape(Circle())
            .gesture(drag(band, filter, size))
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
            .scaleEffect(listening == band.id ? 1.25 : 1)
            .overlay {
                if listening == band.id {
                    Image(systemName: "headphones").font(.caption.weight(.bold)).foregroundStyle(.white)
                        .offset(y: -36)
                }
            }
            .opacity(shownWindow.contains(filter.frequency) ? 1 : 0)
            .allowsHitTesting(shownWindow.contains(filter.frequency) || drags[band.id] != nil)
            .position(x: x(filter.frequency, size.width),
                      y: min(max(y(pointDB(filter), size.height), topInset + 18),
                             max(topInset + 18, size.height - 18)))
    }

    /// A dynamic band's DYN handle where its gain goes when the dynamics act fully; dragged up or down it sets the
    /// Dynamic Range (sent as the page's own fader, K1).
    private func dynHandle(_ band: FLEQBandInfo, _ dynamic: FLEQFilter, _ size: CGSize) -> some View {
        let shown = shownWindow.contains(dynamic.frequency)
        return Text("DYN")
            .font(.system(size: 10, weight: .heavy))
            .foregroundStyle(Color.cyan)
            .padding(.horizontal, 6)
            .padding(.vertical, 3)
            .background(Capsule().fill(Color.black.opacity(0.75)))
            .overlay(Capsule().stroke(Color.cyan, lineWidth: 1.5))
            .frame(width: 48, height: 44)
            .contentShape(Rectangle())
            .gesture(dynDrag(band, dynamic, size))
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Band \(band.id + 1) dynamic range")
            .accessibilityValue(FLStudioEQ.text(template, .dynamicRange, band.values[.dynamicRange]))
            .accessibilityAdjustableAction { direction in
                guard enabled, let v = band.values[.dynamicRange],
                      let next = FLEQCompare.nudged(template, .dynamicRange, v, steps: direction == .increment ? 1 : -1)
                else { return }
                move(band.id, .dynamicRange, .begin, next)
                move(band.id, .dynamicRange, .end, next)
            }
            .opacity(shown ? 1 : 0)
            .allowsHitTesting(shown || dynDrags[band.id] != nil)
            .position(x: x(dynamic.frequency, size.width), y: handleY(band, dynamic, size.height))
    }

    /// Where the DYN handle sits: at the dynamic gain, moved off the band's own point when the range is too small
    /// to tell them apart (the point is on top and would hide it).
    private func handleY(_ band: FLEQBandInfo, _ dynamic: FLEQFilter, _ h: CGFloat) -> CGFloat {
        let minY = topInset + 18
        let maxY = max(minY, h - 18)
        let at = y(pointDB(dynamic), h)
        guard let f = band.filter(template) else { return min(max(at, minY), maxY) }
        let point = y(pointDB(f), h)
        let gap: CGFloat = 38
        guard abs(at - point) < gap else { return min(max(at, minY), maxY) }
        let down = (band.dynamicDB(template) ?? 0) < 0
        var moved = point + (down ? gap : -gap)
        if moved < minY || moved > maxY { moved = point + (down ? -gap : gap) }
        return min(max(moved, minY), maxY)
    }

    private func dynDrag(_ band: FLEQBandInfo, _ dynamic: FLEQFilter, _ size: CGSize) -> some Gesture {
        DragGesture(minimumDistance: 2, coordinateSpace: .named(Self.space))
            .onChanged { g in
                guard enabled || dynDrags[band.id] != nil else { return }
                let first = dynDrags[band.id] == nil
                if first {
                    select(band.id)
                    if drags.isEmpty && dynDrags.isEmpty {
                        dragRange = range
                        if still.isEmpty { dragWindow = shownWindow }
                    }
                    dynDrags[band.id] = y(pointDB(dynamic), size.height)
                    dynScale[band.id] = fine ? 0.25 : 1
                }
                guard let start = dynDrags[band.id] else { return }
                let factor = dynScale[band.id] ?? 1
                sendDynamic(band, start + g.translation.height * factor, size, first ? .begin : .change)
            }
            .onEnded { g in
                let factor = dynScale.removeValue(forKey: band.id) ?? 1
                guard let start = dynDrags.removeValue(forKey: band.id) else { return }
                sendDynamic(band, start + g.translation.height * factor, size, .end)
                releaseFrozen()
            }
    }

    /// The Dynamic Range that puts the band's dynamic point at `y`: that gain less the band's own.
    private func sendDynamic(_ band: FLEQBandInfo, _ py: CGFloat, _ size: CGSize, _ phase: FaderPhase) {
        guard let f = band.filter(template), let scale = template.fields[.dynamicRange]?.scale else { return }
        let factor = [.lowShelf, .highShelf].contains(f.shape) ? 2.0 : 1.0
        let target = db(py, size.height) * factor / max(gainScale, 0.01)
        move(band.id, .dynamicRange, phase, min(max(scale.value(ofReal: target - f.gain), 0), 1))
    }

    /// Touch down selects; moving drags; held still for `listenDelay` solos the band until the finger lifts.
    private func drag(_ band: FLEQBandInfo, _ filter: FLEQFilter, _ size: CGSize) -> some Gesture {
        DragGesture(minimumDistance: 0, coordinateSpace: .named(Self.space))
            .onChanged { g in
                guard enabled || drags[band.id] != nil || still.contains(band.id) else { return }
                let moved = hypot(g.translation.width, g.translation.height) > 3
                if drags[band.id] == nil && !still.contains(band.id) {
                    // Touch down. The window stays put until every finger lifts: selecting recentres it.
                    if drags.isEmpty && still.isEmpty { dragWindow = shownWindow }
                    select(band.id)
                    still.insert(band.id)
                    let id = band.id, touch = UUID()
                    touches[id] = touch
                    Task { @MainActor in
                        try? await Task.sleep(for: Self.listenDelay)
                        guard touches[id] == touch, still.contains(id), held == nil else { return }
                        held = id
                        listen(id, true)
                    }
                }
                guard moved || drags[band.id] != nil else { return }
                let first = drags[band.id] == nil
                if first {
                    still.remove(band.id)
                    if drags.isEmpty { dragRange = range }
                    drags[band.id] = CGPoint(x: x(filter.frequency, size.width), y: y(pointDB(filter), size.height))
                    dragScale[band.id] = fine ? 0.25 : 1
                }
                guard let start = drags[band.id] else { return }
                let factor = dragScale[band.id] ?? 1
                send(band, filter, start,
                     CGSize(width: g.translation.width * factor, height: g.translation.height * factor),
                     size, first ? .begin : .change)
            }
            .onEnded { g in
                still.remove(band.id)
                touches[band.id] = nil
                if held == band.id {
                    held = nil
                    listen(band.id, false)
                }
                let factor = dragScale.removeValue(forKey: band.id) ?? 1
                if let start = drags.removeValue(forKey: band.id) {
                    send(band, filter, start,
                         CGSize(width: g.translation.width * factor, height: g.translation.height * factor),
                         size, .end)
                }
                releaseFrozen()
            }
    }

    /// Lets go of every touch the system cancelled: listen off, drags finished where they were.
    private func releaseAll() {
        if let h = held { listen(h, false) }
        held = nil
        still = []
        touches = [:]
        for b in drags.keys {
            // An end without a begin (gain of a shape without gain) is ignored by the host.
            // A band gone from the page gets no end: the host keeps no value for it.
            for field in [FLEQField.frequency, .gain] {
                if let v = bands.first(where: { $0.id == b })?.values[field] { move(b, field, .end, v) }
            }
        }
        for b in dynDrags.keys {
            if let v = bands.first(where: { $0.id == b })?.values[.dynamicRange] { move(b, .dynamicRange, .end, v) }
        }
        drags = [:]
        dragScale = [:]
        dynDrags = [:]
        dynScale = [:]
        dragRange = nil
        dragWindow = nil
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
                guard enabled, drags.isEmpty, dynDrags.isEmpty, let b = selected, let band = bands.first(where: { $0.id == b }),
                      let scale = template.fields[.q]?.scale else { return }
                let first = pinchStart == nil
                if first {
                    pinchStart = band.values[.q].flatMap(scale.real) ?? 1
                    pinchScale = fine ? 0.25 : 1
                }
                guard let start = pinchStart else { return }
                let factor = pow(Double(g.magnification), pinchScale ?? 1)
                move(b, .q, first ? .begin : .change, scale.value(ofReal: start * factor))
            }
            .onEnded { g in
                // A pinch that began always ends, even if a point is dragged by now.
                let began = pinchStart
                let pScale = pinchScale ?? 1
                pinchStart = nil
                pinchScale = nil
                guard let start = began, let b = selected, let scale = template.fields[.q]?.scale else { return }
                let factor = pow(Double(g.magnification), pScale)
                move(b, .q, .end, scale.value(ofReal: start * factor))
            }
    }
}
