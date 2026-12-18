import DeckCore
import SwiftUI

/// The whole range above a focused curve (FLEQCurveView `window`): the filled summed curve, a colored dot per
/// band, and an illuminated viewport frame around the zoomed region. A tap selects the nearest band. Display only.
struct FLEQOverview: View {
    let template: FLEQTemplate
    let bands: [FLEQBandInfo]
    let gainScale: Double
    let window: ClosedRange<Double>?
    var selected: Int?
    let select: (Int) -> Void

    private static let low = FLEQTheme.fullLowHz, high = FLEQTheme.fullHighHz
    private static let decadeHz: [Double] = [50, 100, 200, 500, 1000, 2000, 5000, 10000, 20000]

    var body: some View {
        GeometryReader { geo in
            Canvas { context, size in draw(&context, size) }
                .contentShape(Rectangle())
                .onTapGesture { point in pick(point.x, geo.size.width) }
        }
        .background {
            RoundedRectangle(cornerRadius: 10)
                .fill(FLEQTheme.canvasGradient)
        }
        .compositingGroup()
        .clipShape(.rect(cornerRadius: 10))
        .overlay {
            RoundedRectangle(cornerRadius: 10)
                .stroke(FLEQTheme.border, lineWidth: 1)
                .allowsHitTesting(false)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Whole frequency range overview")
        .accessibilityHidden(true)
    }

    private func x(_ hz: Double, _ w: CGFloat) -> CGFloat {
        CGFloat(log(hz / Self.low) / log(Self.high / Self.low)) * w
    }

    private func draw(_ context: inout GraphicsContext, _ size: CGSize) {
        let w = size.width, h = size.height
        guard w > 4, h > 4 else { return }

        // Subtle decade grid marks and 0 dB center axis.
        for hz in Self.decadeHz {
            let px = x(hz, w)
            context.stroke(Path { $0.move(to: CGPoint(x: px, y: 2)); $0.addLine(to: CGPoint(x: px, y: h - 2)) },
                           with: .color(FLEQTheme.gridMinor), lineWidth: 1)
        }
        context.stroke(Path { $0.move(to: CGPoint(x: 0, y: h / 2)); $0.addLine(to: CGPoint(x: w, y: h / 2)) },
                       with: .color(FLEQTheme.zeroLine.opacity(0.7)), lineWidth: 1)

        // Summed EQ response: translucent fill + warm studio-gold trace.
        let range = 30.0
        func y(_ db: Double) -> CGFloat { h / 2 - CGFloat(max(min(db, range), -range) / range) * (h / 2 - 4) }
        let on = bands.filter(\.enabled)
        let main = on.filter { $0.inMainCurve(template) }.compactMap { $0.filter(template) }
        let hzs = FLEQCurve.frequencies(max(Int(w / 3), 2))
        let total = FLEQCurve.response(main, gainScale: gainScale, at: hzs)

        var fill = Path()
        var line = Path()
        fill.move(to: CGPoint(x: 0, y: h / 2))
        for (i, (f, g)) in zip(hzs, total).enumerated() {
            let p = CGPoint(x: x(f, w), y: y(g * 3))
            fill.addLine(to: p)
            if i == 0 { line.move(to: p) } else { line.addLine(to: p) }
        }
        fill.addLine(to: CGPoint(x: w, y: h / 2))
        fill.closeSubpath()

        context.fill(fill, with: .color(FLEQTheme.curveStroke.opacity(0.16)))
        context.stroke(line, with: .color(FLEQTheme.curveStroke), lineWidth: 1.5)

        // Dim regions outside the focused viewport so the active zoom window reads immediately.
        if let window {
            let loX = max(0, x(window.lowerBound, w))
            let hiX = min(w, x(window.upperBound, w))
            if loX > 0 {
                context.fill(Path(CGRect(x: 0, y: 0, width: loX, height: h)),
                             with: .color(Color.black.opacity(0.42)))
            }
            if hiX < w {
                context.fill(Path(CGRect(x: hiX, y: 0, width: w - hiX, height: h)),
                             with: .color(Color.black.opacity(0.42)))
            }
            let frame = CGRect(x: loX, y: 1.5, width: max(hiX - loX, 2), height: h - 3)
            let framePath = Path(roundedRect: frame, cornerRadius: 5)
            context.fill(framePath, with: .color(FLEQTheme.accent.opacity(0.09)))
            context.stroke(framePath, with: .color(FLEQTheme.accent.opacity(0.75)), lineWidth: 1.25)
        }

        // Per-band colored dots (selected band ringed on top).
        for band in bands {
            guard let f = band.filter(template) else { continue }
            let px = x(f.frequency, w)
            let py = f.shape.hasGain ? y(f.gain * gainScale * 1.6) : h / 2
            let isSelected = band.id == selected
            let r: CGFloat = isSelected ? 4.5 : 3.5
            let dot = CGRect(x: px - r, y: py - r, width: r * 2, height: r * 2)
            let dotPath = Path(ellipseIn: dot)
            context.fill(dotPath, with: .color(band.enabled ? band.color : FLEQTheme.textMuted.opacity(0.45)))
            if isSelected {
                context.stroke(dotPath, with: .color(.white), lineWidth: 1.5)
            }
        }
    }

    private func pick(_ px: CGFloat, _ w: CGFloat) {
        let nearest = bands.compactMap { band in band.filter(template).map { (band.id, abs(x($0.frequency, w) - px)) } }
            .min { $0.1 < $1.1 }
        if let nearest { select(nearest.0) }
    }
}
