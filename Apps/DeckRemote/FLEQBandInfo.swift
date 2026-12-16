import DeckCore
import SwiftUI

/// One used band of the EQ page as the host reports it (FLStudioEQ.swift): 0...1 fields, on or off.
struct FLEQBandInfo: Identifiable, Equatable {
    /// 0-based; shown from 1, like the plug-in's own band numbers.
    let id: Int
    var enabled: Bool
    var values: [FLEQField: Double]

    var color: Color { Self.colors[id % Self.colors.count] }

    static let colors: [Color] = [.orange, .yellow, .green, .cyan, .purple, .pink, .blue, .brown, .mint, .indigo,
                                  .red, .teal]

    func filter(_ template: FLEQTemplate) -> FLEQFilter? { FLEQFilter(template, values: values) }

    /// Pro-Q's main curve has only the Stereo bands: Left, Right, Mid and Side bands get curves of their own.
    func inMainCurve(_ template: FLEQTemplate) -> Bool {
        guard let v = values[.stereo], let placement = template.fields[.stereo]?.scale.real(v) else { return true }
        return Int(placement.rounded()) == 2
    }

    /// The bands a page shows: used ones, in order.
    static func bands(_ states: [String: ControlState], _ template: FLEQTemplate) -> [FLEQBandInfo] {
        (0..<template.bands).compactMap { b in
            func state(_ field: FLEQField) -> ControlState? { states[DynamicSlot.flStudioPlugin(.eq(b, field)).controlID] }
            guard let used = state(.used), used.hidden != true else { return nil }
            var values: [FLEQField: Double] = [:]
            for field in FLEQField.allCases {
                if let v = state(field)?.value { values[field] = v }
            }
            return FLEQBandInfo(id: b, enabled: state(.enabled)?.active == true, values: values)
        }
    }
}
