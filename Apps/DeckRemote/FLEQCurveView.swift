import DeckCore
import SwiftUI

/// The curve of the EQ page (FLStudioEQ.swift): drawn here from the bands' values, a point per band. Dragging a
/// point moves its frequency and gain, two fingers on the curve change the selected band's Q, and two points can
/// be dragged at once. Holding a point still for a moment solos its band while the finger stays down ("listen"),
/// and the point can then be swept to find a frequency. With a focus window the curve shows only that range.
/// Display only: moves go out as the page's own controls (security.md K1).
struct FLEQCurveView<FloatingPanel: View>: View {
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
    /// Optional compact band panel placed near the selected node (Variant B "Full curve").
    @ViewBuilder let floatingPanel: FloatingPanel

    /// Where each dragged point started, by band: frequency in Hz and gain in dB.
    @State private var drags: [Int: CGPoint] = [:]
    @State private var pinchStart: Double?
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
    /// Measured size of the optional floating band panel, used to place it without hiding the node.
    @State private var floatingPanelSize: CGSize = .zero
    /// Holds the floating panel steady while the user scrubs a readout inside it (unless the node approaches).
    @GestureState private var touchingFloatingPanel = false
    @State private var frozenPanelCenter: CGPoint?

    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityDifferentiateWithoutColor) private var differentiateWithoutColor

    static var fullLow: Double { FLEQTheme.fullLowHz }
    static var fullHigh: Double { FLEQTheme.fullHighHz }
    private var shownWindow: ClosedRange<Double> { dragWindow ?? window ?? Self.fullLow...Self.fullHigh }
    private var low: Double { shownWindow.lowerBound }
    private var high: Double { shownWindow.upperBound }
    private static var gridHz: [Double] { [20, 50, 100, 200, 500, 1000, 2000, 5000, 10000, 20000] }
    /// Intermediate log-frequency subdivisions.
    private static var fineHz: [Double] { [30, 40, 70, 150, 300, 400, 700, 1500, 3000, 4000, 7000, 15000] }
    /// How long a point is held still before its band is heard alone.
    private static var listenDelay: Duration { .milliseconds(350) }

    private var isInteracting: Bool { !drags.isEmpty || !dynDrags.isEmpty }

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
                            .zIndex(band.id == selected ? 2 : 1)
                    }
                }
                ForEach(bands) { band in
                    if let filter = band.filter(template) {
                        point(band, filter, size)
                            .zIndex(band.id == selected ? 4 : 3)
                    }
                }
                if FloatingPanel.self != EmptyView.self,
                   let band = bands.first(where: { $0.id == selected }),
                   let filter = band.filter(template) {
                    positionedFloatingPanel(band, filter, size)
                        .zIndex(5)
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
        .onDisappear { releaseAll() }
        .background {
            RoundedRectangle(cornerRadius: FLEQTheme.canvasRadius)
                .fill(FLEQTheme.canvasGradient)
        }
        .compositingGroup()
        .clipShape(.rect(cornerRadius: FLEQTheme.canvasRadius))
        .overlay {
            RoundedRectangle(cornerRadius: FLEQTheme.canvasRadius)
                .stroke(FLEQTheme.borderStrong, lineWidth: 1)
                .allowsHitTesting(false)
        }
    }

    private func positionedFloatingPanel(_ band: FLEQBandInfo, _ filter: FLEQFilter, _ size: CGSize) -> some View {
        let nodePoint = CGPoint(
            x: x(filter.frequency, size.width),
            y: min(max(y(pointDB(filter), size.height), 0), size.height)
        )
        let dynPoint: CGPoint? = band.enabled
            ? band.dynamicFilter(template).map {
                CGPoint(x: x($0.frequency, size.width), y: handleY(band, $0, size.height))
            }
            : nil
        let idealCenter = FLEQFloatingPlacement.center(
            node: nodePoint,
            dynPoint: dynPoint,
            panelSize: floatingPanelSize,
            canvasSize: size
        )
        let targetCenter: CGPoint = {
            if let frozen = frozenPanelCenter,
               touchingFloatingPanel,
               FLEQFloatingPlacement.isClear(
                   center: frozen,
                   node: nodePoint,
                   dynPoint: dynPoint,
                   panelSize: floatingPanelSize,
                   canvasSize: size
               ) {
                return frozen
            }
            return idealCenter
        }()
        let measured = floatingPanelSize != .zero
        return floatingPanel
            .frame(maxWidth: max(240, min(560, size.width - 24)))
            .onGeometryChange(for: CGSize.self) { $0.size } action: { floatingPanelSize = $0 }
            .simultaneousGesture(
                DragGesture(minimumDistance: 0)
                    .updating($touchingFloatingPanel) { _, state, _ in state = true }
            )
            .onChange(of: touchingFloatingPanel) { _, active in
                frozenPanelCenter = active ? targetCenter : nil
            }
            .onChange(of: selected) { _, _ in
                frozenPanelCenter = nil
            }
            .position(targetCenter)
            .opacity(measured ? (isInteracting ? 0.35 : 1) : 0)
            .allowsHitTesting(measured && !isInteracting)
            .animation(reduceMotion || !measured ? nil : .snappy(duration: 0.22), value: targetCenter)
            .animation(reduceMotion ? nil : .easeOut(duration: 0.14), value: isInteracting)
    }

    private static var space: String { "eqCurve" }

    /// Bands that show a DYN handle.
    private var handleIDs: Set<Int> {
        Set(bands.filter { $0.enabled && $0.dynamicFilter(template) != nil }.map(\.id))
    }

    /// Ends a DYN drag where the band's range is now, and lets go of the frozen scale if nothing else holds it.
    private func endDynamic(_ b: Int) {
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
        h / 2 - CGFloat(db / range) * (h / 2 - 22)
    }

    private func db(_ y: CGFloat, _ h: CGFloat) -> Double {
        Double((h / 2 - y) / max(h / 2 - 22, 1)) * range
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
        guard w > 4, h > 4 else { return }
        drawGrid(&context, size)
        if let spectrum, spectrum.count > 1 { drawSpectrum(&context, size, spectrum) }
        drawSelectedRange(&context, size)

        let count = max(Int(w / 2.5), 2)
        let hzs = FLEQCurve.frequencies(count, low: low, high: high)
        let on = bands.filter(\.enabled)

        // Subtle individual band fills and hairlines; the selected band reads slightly stronger.
        let zeroY = y(0, h)
        for band in on {
            guard let filter = band.filter(template) else { continue }
            let isSelected = band.id == selected
            let isSideChannel = !band.inMainCurve(template)
            let gains = FLEQCurve.response([filter], gainScale: gainScale, at: hzs)
            var fill = Path()
            var trace = Path()
            fill.move(to: CGPoint(x: 0, y: zeroY))
            for (i, (f, g)) in zip(hzs, gains).enumerated() {
                let pt = CGPoint(x: x(f, w), y: clamp(y(g, h), h))
                fill.addLine(to: pt)
                if i == 0 { trace.move(to: pt) } else { trace.addLine(to: pt) }
            }
            fill.addLine(to: CGPoint(x: w, y: zeroY))
            fill.closeSubpath()
            context.fill(fill, with: .color(band.color.opacity(isSelected ? 0.22 : 0.08)))
            let strokeOpacity = isSelected ? 0.75 : (isSideChannel ? 0.65 : 0.28)
            let strokeWidth: CGFloat = isSelected ? 1.4 : (isSideChannel ? 1.35 : 0.75)
            context.stroke(trace, with: .color(band.color.opacity(strokeOpacity)), lineWidth: strokeWidth)
        }

        // Summed main EQ curve: translucent fill to 0 dB, soft outer bloom and crisp primary line.
        let main = on.filter { $0.inMainCurve(template) }.compactMap { $0.filter(template) }
        let total = FLEQCurve.response(main, gainScale: gainScale, outputDB: outputDB, at: hzs)
        var summedFill = Path()
        var summedLine = Path()
        summedFill.move(to: CGPoint(x: 0, y: zeroY))
        for (i, (f, g)) in zip(hzs, total).enumerated() {
            let pt = CGPoint(x: x(f, w), y: clamp(y(g, h), h))
            summedFill.addLine(to: pt)
            if i == 0 { summedLine.move(to: pt) } else { summedLine.addLine(to: pt) }
        }
        summedFill.addLine(to: CGPoint(x: w, y: zeroY))
        summedFill.closeSubpath()

        let curveGradient = Gradient(stops: [
            .init(color: FLEQTheme.curveFillTop, location: 0.0),
            .init(color: FLEQTheme.curveFillMid, location: 0.35),
            .init(color: FLEQTheme.curveFillBottom, location: 0.5),
            .init(color: FLEQTheme.curveFillMid, location: 0.65),
            .init(color: FLEQTheme.curveFillTop, location: 1.0)
        ])
        context.fill(
            summedFill,
            with: .linearGradient(curveGradient, startPoint: .zero, endPoint: CGPoint(x: 0, y: h))
        )
        context.stroke(summedLine, with: .color(FLEQTheme.curveGlow),
                       style: StrokeStyle(lineWidth: 6, lineCap: .round, lineJoin: .round))
        context.stroke(summedLine, with: .color(FLEQTheme.curveStroke),
                       style: StrokeStyle(lineWidth: 2.25, lineCap: .round, lineJoin: .round))

        drawDynamics(&context, size, hzs, on, total)
    }

    private func drawGrid(_ context: inout GraphicsContext, _ size: CGSize) {
        let w = size.width, h = size.height
        let zoomed = high / low < 300

        // Minor logarithmic frequency grid lines.
        for f in Self.fineHz where f > low && f < high {
            let px = x(f, w)
            context.stroke(Path { $0.move(to: CGPoint(x: px, y: 0)); $0.addLine(to: CGPoint(x: px, y: h)) },
                           with: .color(zoomed ? FLEQTheme.gridMajor.opacity(0.65) : FLEQTheme.gridMinor),
                           lineWidth: 1)
        }
        // Major frequency grid lines.
        for f in Self.gridHz where f > low && f < high {
            let px = x(f, w)
            context.stroke(Path { $0.move(to: CGPoint(x: px, y: 0)); $0.addLine(to: CGPoint(x: px, y: h)) },
                           with: .color(FLEQTheme.gridMajor), lineWidth: 1)
        }

        // Frequency labels along bottom axis, guarded against overlap and edge clipping.
        let labeledHz = (zoomed ? (Self.gridHz + Self.fineHz).sorted() : Self.gridHz)
            .filter { $0 > low && $0 < high }
        var lastLabelX: CGFloat = -.infinity
        for f in labeledHz {
            let px = x(f, w)
            guard px > 12, px < w - 46, px - lastLabelX >= 38 else { continue }
            lastLabelX = px
            let label = Self.gridFrequencyLabel(f)
            let isMajor = Self.gridHz.contains(f)
            context.draw(
                Text(label)
                    .font(.caption2.monospacedDigit().weight(isMajor ? .medium : .regular))
                    .foregroundStyle(isMajor ? FLEQTheme.textSecondary : FLEQTheme.textMuted),
                at: CGPoint(x: px + 3, y: h - 5),
                anchor: .bottomLeading
            )
        }

        // Horizontal dB lines (minor half-steps + major labeled divisions + 0 dB reference).
        let step = range > 12 ? 10.0 : range / 2
        let minorStep = step / 2
        for db in stride(from: -range, through: range, by: minorStep) {
            let isZero = abs(db) < 0.001
            let isMajor = abs(db.truncatingRemainder(dividingBy: step)) < 0.001
            let py = y(db, h)
            let color = isZero ? FLEQTheme.zeroLine : isMajor ? FLEQTheme.gridMajor : FLEQTheme.gridMinor
            context.stroke(Path { $0.move(to: CGPoint(x: 0, y: py)); $0.addLine(to: CGPoint(x: w, y: py)) },
                           with: .color(color), lineWidth: 1)
            if isMajor && py > 12 && py < h - 18 {
                let text = isZero ? "0" : (db > 0 ? "+\(Int(db))" : "\(Int(db))")
                context.draw(
                    Text(text)
                        .font(.caption2.monospacedDigit().weight(isZero ? .semibold : .regular))
                        .foregroundStyle(isZero ? FLEQTheme.textSecondary : FLEQTheme.curveStroke.opacity(0.68)),
                    at: CGPoint(x: w - 6, y: py - 2),
                    anchor: .bottomTrailing
                )
            }
        }

        // Subtle vertical range readout in bottom-right corner.
        context.draw(
            Text("±\(Int(range)) dB")
                .font(.caption2.monospacedDigit().weight(.medium))
                .foregroundStyle(FLEQTheme.textMuted),
            at: CGPoint(x: w - 6, y: h - 5),
            anchor: .bottomTrailing
        )
    }

    private static func gridFrequencyLabel(_ hz: Double) -> String {
        if hz >= 1000 {
            return hz.truncatingRemainder(dividingBy: 1000) == 0
                ? "\(Int(hz / 1000))k"
                : String(format: "%.1fk", hz / 1000)
        }
        return "\(Int(hz))"
    }

    /// Dynamic EQ: where the curve goes when dynamic bands act fully (dashed), with the selected band's dynamic
    /// reach shaded and a tether linking each active dynamic band node to its DYN handle.
    private func drawDynamics(_ context: inout GraphicsContext, _ size: CGSize, _ hzs: [Double],
                              _ on: [FLEQBandInfo], _ total: [Double]) {
        guard on.contains(where: { $0.dynamicDB(template) != nil }) else { return }
        let w = size.width, h = size.height
        let main = on.filter { $0.inMainCurve(template) }.compactMap { $0.dynamicFilter(template) ?? $0.filter(template) }
        let moved = FLEQCurve.response(main, gainScale: gainScale, outputDB: outputDB, at: hzs)

        // Vertical dashed tether connecting each dynamic band node to its DYN handle.
        for band in on {
            guard let f = band.filter(template), let d = band.dynamicFilter(template),
                  shownWindow.contains(f.frequency) else { continue }
            let px = x(f.frequency, w)
            let fromY = min(max(y(pointDB(f), h), 0), h)
            let toY = handleY(band, d, h)
            context.stroke(
                Path { $0.move(to: CGPoint(x: px, y: fromY)); $0.addLine(to: CGPoint(x: px, y: toY)) },
                with: .color(FLEQTheme.dynamic.opacity(band.id == selected ? 0.7 : 0.35)),
                style: StrokeStyle(lineWidth: 1.25, dash: [3, 3])
            )
        }

        if let band = on.first(where: { $0.id == selected }), let f = band.filter(template),
           let d = band.dynamicFilter(template) {
            let still = FLEQCurve.response([f], gainScale: gainScale, at: hzs)
            let reach = FLEQCurve.response([d], gainScale: gainScale, at: hzs)
            var shade = Path()
            for (i, (hz, g)) in zip(hzs, reach).enumerated() {
                let p = CGPoint(x: x(hz, w), y: clamp(y(g, h), h))
                if i == 0 { shade.move(to: p) } else { shade.addLine(to: p) }
            }
            for (hz, g) in zip(hzs, still).reversed() {
                shade.addLine(to: CGPoint(x: x(hz, w), y: clamp(y(g, h), h)))
            }
            shade.closeSubpath()
            context.fill(shade, with: .color(FLEQTheme.dynamic.opacity(0.2)))
        }
        guard moved != total else { return }
        var line = Path()
        for (i, (hz, g)) in zip(hzs, moved).enumerated() {
            let p = CGPoint(x: x(hz, w), y: clamp(y(g, h), h))
            if i == 0 { line.move(to: p) } else { line.addLine(to: p) }
        }
        context.stroke(line, with: .color(FLEQTheme.dynamic), style: StrokeStyle(lineWidth: 1.6, dash: [6, 4]))
    }

    /// The selected band's width as a subtle shaded column with dashed Q bounds and center frequency guide.
    private func drawSelectedRange(_ context: inout GraphicsContext, _ size: CGSize) {
        guard let band = bands.first(where: { $0.id == selected }), band.enabled,
              let f = band.filter(template), shownWindow.contains(f.frequency) else { return }
        let w = size.width, h = size.height
        // A bell's bandwidth in octaves from its Q; cuts and shelves get the same width around their corner.
        let octaves = 2 * asinh(1 / (2 * max(f.q, 0.025))) / log(2)
        let half = pow(2, min(octaves, 8) / 2)
        let lo = x(f.frequency / half, w), hi = x(f.frequency * half, w), mid = x(f.frequency, w)
        context.fill(Path(CGRect(x: lo, y: 0, width: max(hi - lo, 1), height: h)),
                     with: .color(band.color.opacity(0.07)))
        let dashed = StrokeStyle(lineWidth: 1, dash: [4, 5])
        for px in [lo, hi] {
            context.stroke(Path { $0.move(to: CGPoint(x: px, y: 0)); $0.addLine(to: CGPoint(x: px, y: h)) },
                           with: .color(band.color.opacity(0.35)), style: dashed)
        }
        context.stroke(Path { $0.move(to: CGPoint(x: mid, y: 0)); $0.addLine(to: CGPoint(x: mid, y: h)) },
                       with: .color(band.color.opacity(0.28)), style: dashed)
    }

    /// The spectrum on its own scale: 0 dBFS at the top, -90 at the bottom, with translucent fill and crisp trace.
    private func drawSpectrum(_ context: inout GraphicsContext, _ size: CGSize, _ levels: [Double]) {
        let w = size.width, h = size.height
        let points = FLEQSpectrum.points(levels).map { p in
            CGPoint(x: x(p.hz, w), y: min(max(CGFloat(p.db / FLEQSpectrum.floorDB) * h, 0), h))
        }
        guard let first = points.first, let last = points.last else { return }
        var area = Path()
        var trace = Path()
        area.move(to: CGPoint(x: first.x, y: h))
        for (i, p) in points.enumerated() {
            area.addLine(to: p)
            if i == 0 { trace.move(to: p) } else { trace.addLine(to: p) }
        }
        area.addLine(to: CGPoint(x: last.x, y: h))
        area.closeSubpath()
        let shade = Gradient(colors: [FLEQTheme.spectrumTop, FLEQTheme.spectrumBottom])
        context.fill(area, with: .linearGradient(shade, startPoint: .zero, endPoint: CGPoint(x: 0, y: h)))
        context.stroke(trace, with: .color(FLEQTheme.spectrumLine), lineWidth: 1)
    }

    private func clamp(_ y: CGFloat, _ h: CGFloat) -> CGFloat { min(max(y, -40), h + 40) }

    // MARK: Points

    private func point(_ band: FLEQBandInfo, _ filter: FLEQFilter, _ size: CGSize) -> some View {
        let isSelected = band.id == selected
        let isListening = listening == band.id
        let diameter: CGFloat = isSelected ? 34 : 28
        let strokeColor: Color = isSelected
            ? Color.white
            : (band.enabled ? FLEQTheme.darkInk.opacity(0.85) : band.color.opacity(0.5))
        let strokeStyle = StrokeStyle(lineWidth: isSelected ? 2.5 : 1.5, dash: band.enabled ? [] : [3, 2])
        let freqText = FLStudioEQ.text(template, .frequency, band.values[.frequency])
        let gainText = FLStudioEQ.text(template, .gain, band.values[.gain])
        var accessibilityParts = [freqText, gainText]
        if !band.enabled { accessibilityParts.append("Off") }
        if band.solo { accessibilityParts.append("Solo") }
        let accessibilityValue = accessibilityParts.joined(separator: ", ")
        let inWindow = shownWindow.contains(filter.frequency)

        return Text("\(band.id + 1)")
            .font(.system(size: isSelected ? 14 : 12, weight: .heavy, design: .rounded))
            .monospacedDigit()
            .foregroundStyle(band.enabled ? FLEQTheme.darkInk : band.color.opacity(0.8))
            .frame(width: diameter, height: diameter)
            .background {
                Circle()
                    .fill(band.enabled ? band.color : FLEQTheme.well)
                    .stroke(strokeColor, style: strokeStyle)
            }
            .shadow(color: band.enabled ? band.color.opacity(isSelected ? 0.55 : 0.25) : .clear,
                    radius: isSelected ? 10 : 4)
            .overlay {
                if band.solo {
                    Circle()
                        .stroke(FLEQTheme.dynamic, lineWidth: 2)
                        .frame(width: diameter + 8, height: diameter + 8)
                }
            }
            .frame(width: 48, height: 48)
            .background {
                if isSelected && band.enabled {
                    Circle()
                        .fill(band.color.opacity(0.18))
                        .stroke(band.color.opacity(differentiateWithoutColor ? 0.65 : 0.35), lineWidth: 1)
                        .frame(width: 68, height: 68)
                }
            }
            .contentShape(Circle())
            .gesture(drag(band, filter, size))
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Band \(band.id + 1), \(filter.shape.title)")
            .accessibilityValue(accessibilityValue)
            .accessibilityAddTraits(isSelected ? .isSelected : [])
            .accessibilityAdjustableAction { direction in
                guard enabled, filter.shape.hasGain, band.values[.gain] != nil,
                      let scale = template.fields[.gain]?.scale else { return }
                let next = scale.value(ofReal: filter.gain + (direction == .increment ? 0.5 : -0.5))
                move(band.id, .gain, .begin, next)
                move(band.id, .gain, .end, next)
            }
            .scaleEffect(isListening ? 1.2 : 1)
            .animation(reduceMotion ? nil : .easeOut(duration: 0.14), value: isListening)
            .overlay {
                if isListening {
                    Image(systemName: "headphones")
                        .font(.caption.bold())
                        .foregroundStyle(FLEQTheme.darkInk)
                        .padding(5)
                        .background(Circle().fill(FLEQTheme.dynamic))
                        .offset(y: -36)
                }
            }
            .opacity(inWindow ? 1 : 0)
            .allowsHitTesting(inWindow || drags[band.id] != nil)
            .position(x: x(filter.frequency, size.width), y: min(max(y(pointDB(filter), size.height), 0), size.height))
    }

    /// A dynamic band's DYN handle where its gain goes when the dynamics act fully; dragged up or down it sets the
    /// Dynamic Range (sent as the page's own fader, K1).
    private func dynHandle(_ band: FLEQBandInfo, _ dynamic: FLEQFilter, _ size: CGSize) -> some View {
        let shown = shownWindow.contains(dynamic.frequency)
        let dbDelta = band.dynamicDB(template) ?? 0
        let arrow = dbDelta >= 0 ? "chevron.up" : "chevron.down"
        return HStack(spacing: 3) {
            Image(systemName: arrow)
                .font(.system(size: 8, weight: .bold))
            Text("DYN")
                .font(.caption2.weight(.heavy))
        }
        .foregroundStyle(FLEQTheme.dynamic)
        .padding(.horizontal, 7)
        .padding(.vertical, 4)
        .background {
            Capsule()
                .fill(FLEQTheme.well.opacity(0.92))
                .stroke(FLEQTheme.dynamic, lineWidth: 1.5)
        }
        .shadow(color: FLEQTheme.dynamic.opacity(0.35), radius: 5)
        .frame(minWidth: 52, minHeight: FLEQTheme.minimumTouchTarget)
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
        let at = y(pointDB(dynamic), h)
        guard let f = band.filter(template) else { return min(max(at, 0), h) }
        let point = y(pointDB(f), h)
        let gap: CGFloat = 40
        guard abs(at - point) < gap else { return min(max(at, 0), h) }
        let down = (band.dynamicDB(template) ?? 0) < 0
        var moved = point + (down ? gap : -gap)
        if moved < 0 || moved > h { moved = point + (down ? -gap : gap) }
        return min(max(moved, 0), h)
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
                }
                guard let start = dynDrags[band.id] else { return }
                sendDynamic(band, start + g.translation.height, size, first ? .begin : .change)
            }
            .onEnded { g in
                guard let start = dynDrags.removeValue(forKey: band.id) else { return }
                sendDynamic(band, start + g.translation.height, size, .end)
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
                }
                guard let start = drags[band.id] else { return }
                send(band, filter, start, g.translation, size, first ? .begin : .change)
            }
            .onEnded { g in
                still.remove(band.id)
                touches[band.id] = nil
                if held == band.id {
                    held = nil
                    listen(band.id, false)
                }
                if let start = drags.removeValue(forKey: band.id) {
                    send(band, filter, start, g.translation, size, .end)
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
        dynDrags = [:]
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
                // Two fingers on two points drag them; only a pinch elsewhere on the curve is Q.
                guard enabled, drags.isEmpty, dynDrags.isEmpty, !touchingFloatingPanel, let b = selected,
                      let band = bands.first(where: { $0.id == b }),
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

extension FLEQCurveView where FloatingPanel == EmptyView {
    init(
        template: FLEQTemplate,
        bands: [FLEQBandInfo],
        gainScale: Double,
        outputDB: Double,
        spectrum: [Double]?,
        selected: Int?,
        enabled: Bool,
        window: ClosedRange<Double>? = nil,
        select: @escaping (Int) -> Void,
        move: @escaping (Int, FLEQField, FaderPhase, Double) -> Void,
        listen: @escaping (Int, Bool) -> Void = { _, _ in },
        listening: Int? = nil
    ) {
        self.template = template
        self.bands = bands
        self.gainScale = gainScale
        self.outputDB = outputDB
        self.spectrum = spectrum
        self.selected = selected
        self.enabled = enabled
        self.window = window
        self.select = select
        self.move = move
        self.listen = listen
        self.listening = listening
        self.floatingPanel = EmptyView()
    }
}
