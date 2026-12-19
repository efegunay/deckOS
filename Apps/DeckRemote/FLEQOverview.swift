import DeckCore
import SwiftUI

/// The whole range above a focused curve (FLEQCurveView `window`): the total curve, a dot per band and a frame
/// around the part shown. A tap picks the band nearest to it; the page's Focus switch shows everything again.
/// Display only.
struct FLEQOverview: View {
    let template: FLEQTemplate
    let bands: [FLEQBandInfo]
    let gainScale: Double
    let window: ClosedRange<Double>?
    let select: (Int) -> Void

    private static let low = FLEQCurveView.fullLow, high = FLEQCurveView.fullHigh

    var body: some View {
        GeometryReader { geo in
            Canvas { context, size in draw(&context, size) }
                .contentShape(Rectangle())
                .onTapGesture { point in pick(point.x, geo.size.width) }
        }
        .background(RoundedRectangle(cornerRadius: 10).fill(DeckStyle.surface))
        .clipShape(RoundedRectangle(cornerRadius: 10))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Whole range")
        .accessibilityHidden(true)
    }

    private func x(_ hz: Double, _ w: CGFloat) -> CGFloat {
        CGFloat(log(hz / Self.low) / log(Self.high / Self.low)) * w
    }

    private func draw(_ context: inout GraphicsContext, _ size: CGSize) {
        let w = size.width, h = size.height
        let range = 30.0
        func y(_ db: Double) -> CGFloat { h / 2 - CGFloat(max(min(db, range), -range) / range) * (h / 2 - 3) }
        let on = bands.filter(\.enabled)
        let main = on.filter { $0.inMainCurve(template) }.compactMap { $0.filter(template) }
        let hzs = FLEQCurve.frequencies(max(Int(w / 4), 2))
        let total = FLEQCurve.response(main, gainScale: gainScale, at: hzs)
        var line = Path()
        for (i, (f, g)) in zip(hzs, total).enumerated() {
            let p = CGPoint(x: x(f, w), y: y(g * 4))
            if i == 0 { line.move(to: p) } else { line.addLine(to: p) }
        }
        context.stroke(Path { $0.move(to: CGPoint(x: 0, y: h / 2)); $0.addLine(to: CGPoint(x: w, y: h / 2)) },
                       with: .color(DeckStyle.separator), lineWidth: 1)
        context.stroke(line, with: .color(.yellow), lineWidth: 1.5)
        for band in bands {
            guard let f = band.filter(template) else { continue }
            let dot = CGRect(x: x(f.frequency, w) - 4, y: h / 2 - 4, width: 8, height: 8)
            context.fill(Path(ellipseIn: dot), with: .color(band.enabled ? band.color : DeckStyle.offFill))
        }
        if let window {
            let frame = CGRect(x: x(window.lowerBound, w), y: 1,
                               width: x(window.upperBound, w) - x(window.lowerBound, w), height: h - 2)
            context.fill(Path(roundedRect: frame, cornerRadius: 5), with: .color(.white.opacity(0.08)))
            context.stroke(Path(roundedRect: frame, cornerRadius: 5), with: .color(.white.opacity(0.6)), lineWidth: 1.5)
        }
    }

    private func pick(_ px: CGFloat, _ w: CGFloat) {
        let nearest = bands.compactMap { band in band.filter(template).map { (band.id, abs(x($0.frequency, w) - px)) } }
            .min { $0.1 < $1.1 }
        if let nearest { select(nearest.0) }
    }
}
