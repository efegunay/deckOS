import Foundation

/// Selectable visual layouts for the iPad FL Studio EQ page, persisted with `@AppStorage("flEQDesign")`.
enum FLEQDesign: String, CaseIterable, Identifiable, Sendable {
    /// Variant A: overview strip, zoomed curve, band chips, selected band card and compare bar.
    case classic = "A"
    /// Variant B: full-range curve filling the page, floating band HUD near the node and slim edge bar.
    case fullCurve = "B"

    var id: String { rawValue }

    var title: String {
        switch self {
        case .classic: return "Classic"
        case .fullCurve: return "Full Curve"
        }
    }

    var shortTitle: String {
        switch self {
        case .classic: return "Classic"
        case .fullCurve: return "Full"
        }
    }

    var accessibilityName: String {
        switch self {
        case .classic: return "Classic layout"
        case .fullCurve: return "Full curve layout"
        }
    }

    var symbol: String {
        switch self {
        case .classic: return "rectangle.split.1x2"
        case .fullCurve: return "waveform.path"
        }
    }
}
