import Foundation

// FabFilter Pro-Q 4: what is Pro-Q's own on the shared EQ page (FLStudioEQ.swift, protocol.md 7.5).

extension FLEQTemplate {
    /// Measured on FabFilter Pro-Q 4 4.0.2 (AU parameter tree, 2026-12-16): 24 bands of 24 parameters, then 24
    /// global ones. FL Studio's 0...1 is (plain - low) / (high - low). Checked against Pro-Q's own display in FL
    /// Studio the same day: its Q already has 1 as Butterworth, and its main curve has only the Stereo bands
    /// (Left, Right, Mid and Side bands get curves of their own).
    public static let proQ4 = FLEQTemplate(
        title: "Pro-Q 4", names: ["Pro-Q 4", "FabFilter Pro-Q 4"], bands: 24, bandFormat: "Band {n} {name}",
        fields: [
            .used: FLEQParam(name: "Used", low: 0, high: 1, scale: .choice(2)),
            .enabled: FLEQParam(name: "Enabled", low: 0, high: 1, scale: .choice(2)),
            .frequency: FLEQParam(name: "Frequency", low: 3.321928, high: 14.872674, scale: .pow2(3.321928, 14.872674)),
            .gain: FLEQParam(name: "Gain", low: -30, high: 30, scale: .linear(-30, 30)),
            .q: FLEQParam(name: "Q", low: 0, high: 1, scale: .exponential(0.025, 40)),
            .shape: FLEQParam(name: "Shape", low: 0, high: 9, scale: .choice(10), labels: FLEQShape.allCases.map(\.title)),
            .slope: FLEQParam(name: "Slope", low: 0, high: 10, scale: .steps([0, 6, 12, 18, 24, 30, 36, 48, 72, 96, nil]),
                              labels: ["0", "6", "12", "18", "24", "30", "36", "48", "72", "96", "Brickwall"]),
            .stereo: FLEQParam(name: "Stereo Placement", low: 0, high: 4, scale: .choice(5),
                               labels: ["Left", "Right", "Stereo", "Mid", "Side"]),
            .solo: FLEQParam(name: "Solo", low: 0, high: 1, scale: .choice(2)),
            .dynamics: FLEQParam(name: "Dynamics Enabled", low: 0, high: 1, scale: .choice(2)),
            .dynamicRange: FLEQParam(name: "Dynamic Range", low: -30, high: 30, scale: .linear(-30, 30)),
        ],
        gainScale: FLEQParam(name: "Gain Scale", low: 0, high: 2, scale: .linear(0, 2)),
        output: FLEQParam(name: "Output Level", low: -1, high: 1, scale: .linear(-1, 1)),
        bypass: "Bypass",
        autoGain: "Auto Gain",
        shapes: FLEQShape.allCases,
        qToCurve: 1,
        mainCurvePlacements: [2],
        // -1...1 is -inf...+36 dB, linear in dB.
        outputDBScale: .linear(-36, 36),
        outputSilentAtLow: true)
}
