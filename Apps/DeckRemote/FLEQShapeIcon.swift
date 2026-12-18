import DeckCore
import SwiftUI

/// A small drawing of a filter shape, for the shape buttons of the EQ page.
struct FLEQShapeIcon: View {
    let shape: FLEQShape

    var body: some View {
        Canvas { context, size in
            let w = size.width, h = size.height
            func p(_ x: Double, _ y: Double) -> CGPoint { CGPoint(x: x * w, y: y * h) }
            var path = Path()
            switch shape {
            case .bell:
                path.move(to: p(0, 0.8))
                path.addCurve(to: p(0.5, 0.15), control1: p(0.3, 0.8), control2: p(0.35, 0.15))
                path.addCurve(to: p(1, 0.8), control1: p(0.65, 0.15), control2: p(0.7, 0.8))
            case .lowShelf:
                path.move(to: p(0, 0.25))
                path.addCurve(to: p(1, 0.75), control1: p(0.55, 0.25), control2: p(0.45, 0.75))
            case .highShelf:
                path.move(to: p(0, 0.75))
                path.addCurve(to: p(1, 0.25), control1: p(0.55, 0.75), control2: p(0.45, 0.25))
            case .lowCut:
                path.move(to: p(0.05, 0.95))
                path.addCurve(to: p(0.5, 0.35), control1: p(0.2, 0.6), control2: p(0.3, 0.35))
                path.addLine(to: p(1, 0.35))
            case .highCut:
                path.move(to: p(0, 0.35))
                path.addLine(to: p(0.5, 0.35))
                path.addCurve(to: p(0.95, 0.95), control1: p(0.7, 0.35), control2: p(0.8, 0.6))
            case .notch:
                path.move(to: p(0, 0.3))
                path.addLine(to: p(0.38, 0.3))
                path.addLine(to: p(0.5, 0.95))
                path.addLine(to: p(0.62, 0.3))
                path.addLine(to: p(1, 0.3))
            case .bandPass:
                path.move(to: p(0.05, 0.95))
                path.addCurve(to: p(0.5, 0.2), control1: p(0.3, 0.9), control2: p(0.35, 0.2))
                path.addCurve(to: p(0.95, 0.95), control1: p(0.65, 0.2), control2: p(0.7, 0.9))
            case .tiltShelf:
                path.move(to: p(0, 0.75))
                path.addCurve(to: p(1, 0.25), control1: p(0.6, 0.75), control2: p(0.4, 0.25))
            case .flatTilt:
                path.move(to: p(0, 0.8))
                path.addLine(to: p(1, 0.2))
            case .allPass:
                path.move(to: p(0, 0.5))
                path.addLine(to: p(1, 0.5))
            }
            let baseline = Path { p in
                p.move(to: CGPoint(x: 0, y: h * 0.5))
                p.addLine(to: CGPoint(x: w, y: h * 0.5))
            }
            context.stroke(baseline, with: .color(Color.white.opacity(0.16)), lineWidth: 1)
            context.stroke(path, with: .foreground, style: StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round))
        }
        .accessibilityHidden(true)
    }
}
