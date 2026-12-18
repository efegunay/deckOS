import DeckCore
import SwiftUI

/// One used band of the EQ page as the host reports it (FLStudioEQ.swift): 0...1 fields, on or off.
struct FLEQBandInfo: Identifiable, Equatable {
    /// 0-based; shown from 1, like the plug-in's own band numbers.
    let id: Int
    var enabled: Bool
    /// Band solo (Pro-Q's Alt-click): only this band's range is heard.
    var solo = false
    /// Dynamic EQ on: the band moves by its Dynamic Range when the audio crosses its threshold.
    var dynamics = false
    var values: [FLEQField: Double]

    var color: Color { Self.colors[id % Self.colors.count] }

    static let colors: [Color] = [.orange, .yellow, .green, .cyan, .purple, .pink, .blue, .brown, .mint, .indigo,
                                  .red, .teal]

    func filter(_ template: FLEQTemplate) -> FLEQFilter? { FLEQFilter(template, values: values) }

    /// Dynamic Range in dB while dynamics are on and the shape has a gain; nil otherwise.
    func dynamicDB(_ template: FLEQTemplate) -> Double? {
        guard dynamics, let f = filter(template), f.shape.hasGain,
              let db = values[.dynamicRange].flatMap({ template.fields[.dynamicRange]?.scale.real($0) }) else { return nil }
        return db
    }

    /// The filter with its gain moved by the whole Dynamic Range: where the band goes when its dynamics act fully.
    func dynamicFilter(_ template: FLEQTemplate) -> FLEQFilter? {
        guard var f = filter(template), let db = dynamicDB(template) else { return nil }
        f.gain += db
        return f
    }

    /// Part of the plug-in's main curve (the template decides).
    func inMainCurve(_ template: FLEQTemplate) -> Bool { template.inMainCurve(values) }

    /// The bands a page shows: used ones, in order.
    static func bands(_ states: [String: ControlState], _ template: FLEQTemplate) -> [FLEQBandInfo] {
        (0..<template.bands).compactMap { b in
            func state(_ field: FLEQField) -> ControlState? { states[DynamicSlot.flStudioPlugin(.eq(b, field)).controlID] }
            guard let used = state(.used), used.hidden != true else { return nil }
            var values: [FLEQField: Double] = [:]
            for field in FLEQField.allCases {
                if let v = state(field)?.value { values[field] = v }
            }
            return FLEQBandInfo(id: b, enabled: state(.enabled)?.active == true, solo: state(.solo)?.active == true,
                                dynamics: state(.dynamics)?.active == true, values: values)
        }
    }
}
