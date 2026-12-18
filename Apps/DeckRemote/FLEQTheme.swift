import SwiftUI

/// Visual tokens for the studio plug-in look of the FL Studio EQ page (display only, security.md K1).
/// Original dark-console palette: obsidian chassis, recessed analyzer canvas, hairline bevels, warm
/// platinum-gold summed response curve, and calibrated signal LEDs.
enum FLEQTheme {
    // MARK: Chassis and Surfaces

    /// Outer dark anodized chassis framing the EQ plug-in page.
    static let chassis = Color(rgb: 0x0D1017)
    /// Top edge of the recessed analyzer canvas.
    static let canvasTop = Color(rgb: 0x080B11)
    /// Bottom edge of the recessed analyzer canvas.
    static let canvasBottom = Color(rgb: 0x0E131D)
    /// Elevated machined panel (band inspector, compare bar, overview frame).
    static let panel = Color(rgb: 0x141923)
    /// Floating band inspector HUD over the full-range curve.
    static let panelFloating = Color(rgb: 0x151B27)
    /// Deep recessed readout well (value fields, segmented troughs, inactive pills).
    static let well = Color(rgb: 0x0B0F16)
    /// Resting tactile keycap surface.
    static let control = Color(rgb: 0x1D2433)
    /// Subtle pressed/active neutral keycap fill.
    static let controlActive = Color(rgb: 0x283246)

    // MARK: Hairlines and Grid

    /// Subtle panel outline.
    static let border = Color.white.opacity(0.09)
    /// Stronger active bevel outline.
    static let borderStrong = Color.white.opacity(0.18)
    /// Top specular highlight on machined panels.
    static let specular = Color.white.opacity(0.06)
    /// Major octave/decade frequency lines and primary dB divisions.
    static let gridMajor = Color.white.opacity(0.11)
    /// Intermediate logarithmic frequency and sub-dB divisions.
    static let gridMinor = Color.white.opacity(0.045)
    /// Horizontal 0 dB reference line.
    static let zeroLine = Color.white.opacity(0.26)

    // MARK: Typography

    static let textPrimary = Color(rgb: 0xF2F5FB)
    static let textSecondary = Color(rgb: 0x94A0B6)
    static let textMuted = Color(rgb: 0x6A758C)
    /// Dark ink placed inside bright band badges and active LED buttons.
    static let darkInk = Color(rgb: 0x0A0D13)

    // MARK: Curve, Spectrum and Signal LEDs

    /// Summed EQ response line.
    static let curveStroke = Color(rgb: 0xF2CE74)
    /// Soft bloom behind the summed response line.
    static let curveGlow = Color(rgb: 0xE8B94F).opacity(0.28)
    /// Vertical translucent fill under the summed curve toward 0 dB.
    static let curveFillTop = Color(rgb: 0xF2CE74).opacity(0.28)
    static let curveFillMid = Color(rgb: 0xF2CE74).opacity(0.15)
    static let curveFillBottom = Color(rgb: 0xF2CE74).opacity(0.05)
    /// Real-time spectrum analyzer behind the EQ curve.
    static let spectrumTop = Color(rgb: 0x7BA7DB).opacity(0.28)
    static let spectrumBottom = Color(rgb: 0x45638D).opacity(0.02)
    static let spectrumLine = Color(rgb: 0x9CC4F2).opacity(0.45)
    /// Dynamic EQ dashed response, shaded reach, DYN handle and toggle.
    static let dynamic = Color(rgb: 0x3ADAE8)
    /// Band on / Auto Gain emerald LED.
    static let powerOn = Color(rgb: 0x3FD47A)
    /// Track solo / A-B slot studio amber-gold LED.
    static let soloAmber = Color(rgb: 0xF6C445)
    /// Bypassed / Hold-for-original studio coral LED.
    static let bypassCoral = Color(rgb: 0xF26052)
    /// Neutral active accent (focus frame, spectrum active, design switch).
    static let accent = Color(rgb: 0x58A0FF)

    // MARK: Geometry

    static let fullLowHz: Double = 10.0
    static let fullHighHz: Double = 30000.0
    static let chassisRadius: CGFloat = 20
    static let canvasRadius: CGFloat = 14
    static let panelRadius: CGFloat = 14
    static let fieldRadius: CGFloat = 10
    static let buttonRadius: CGFloat = 9
    static let minimumTouchTarget: CGFloat = 44

    /// Recessed dark background gradient for the EQ analyzer and overview strip.
    static let canvasGradient = LinearGradient(
        colors: [canvasTop, canvasBottom],
        startPoint: .top,
        endPoint: .bottom)
}
