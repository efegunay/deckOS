import DeckCore
import SwiftUI

/// Global EQ plug-in controls (Gain Scale, Output Level, optional Track Solo, Auto Gain and Bypass).
/// Reused in Variant A's compare bar, Variant B's slim edge bar and iPhone's globals card (security.md K1).
struct FLEQGlobalsStrip: View {
    let template: FLEQTemplate
    let scaleState: ControlState?
    let scaleValue: Double?
    let outputState: ControlState?
    let outputValue: Double?
    let soloState: ControlState?
    let autoGainState: ControlState?
    let bypassState: ControlState?
    let connected: Bool
    let enabled: Bool
    /// Stacked card style for iPhone (`narrow`); inline strip for iPad edge bars.
    var stacked = false
    /// Includes Track Solo inline (used by Variant B's slim edge bar).
    var includeSolo = false
    let onMoveGlobal: (FLPluginSlot, FaderPhase, Double) -> Void
    let onPressGlobal: (FLPluginSlot) -> Void

    var body: some View {
        if stacked {
            VStack(spacing: 8) {
                HStack(spacing: 8) {
                    toggleButtons(compact: false)
                    Spacer(minLength: 0)
                }
                fields(compact: false)
            }
            .padding(10)
            .background {
                RoundedRectangle(cornerRadius: FLEQTheme.panelRadius)
                    .fill(FLEQTheme.panel)
                    .stroke(FLEQTheme.border, lineWidth: 1)
            }
        } else {
            HStack(spacing: 6) {
                fields(compact: true)
                    .frame(width: includeSolo ? 248 : 276)
                toggleButtons(compact: includeSolo)
            }
        }
    }

    private func fields(compact: Bool) -> some View {
        HStack(spacing: 6) {
            PluginValueField(
                name: compact ? "Scale" : (scaleState?.title ?? "Gain Scale"),
                accessibilityTitle: scaleState?.title ?? "Gain Scale",
                text: scaleText,
                value: scaleValue,
                enabled: enabled && scaleState?.enabled == true,
                tint: FLEQTheme.curveStroke,
                compact: compact
            ) { phase, value in
                onMoveGlobal(.eqScale, phase, value)
            }
            .id("eq.global.eqScale")

            PluginValueField(
                name: compact ? "Output" : (outputState?.title ?? "Output Level"),
                accessibilityTitle: outputState?.title ?? "Output Level",
                text: outputText,
                value: outputValue,
                enabled: enabled && outputState?.enabled == true,
                tint: FLEQTheme.curveStroke,
                compact: compact
            ) { phase, value in
                onMoveGlobal(.eqOutput, phase, value)
            }
            .id("eq.global.eqOutput")
        }
    }

    @ViewBuilder
    private func toggleButtons(compact: Bool) -> some View {
        if includeSolo, let s = soloState, s.hidden != true {
            FLEQToggleButton(
                title: "Solo",
                symbol: nil,
                isOn: s.active == true,
                tint: FLEQTheme.soloAmber,
                showsLED: true,
                enabled: connected && s.enabled == true,
                accessibilityTitle: (s.subtitle ?? "").isEmpty ? "Solo track" : "Solo \(s.subtitle ?? "")"
            ) {
                onPressGlobal(.eqSolo)
            }
        }
        if let s = autoGainState, s.hidden != true {
            FLEQToggleButton(
                title: compact ? "Auto" : "Auto Gain",
                symbol: nil,
                isOn: s.active == true,
                tint: FLEQTheme.powerOn,
                showsLED: true,
                enabled: enabled && s.enabled == true,
                accessibilityTitle: "Auto Gain"
            ) {
                onPressGlobal(.eqAutoGain)
            }
        }
        if let s = bypassState, s.hidden != true {
            FLEQToggleButton(
                title: "Bypass",
                symbol: "power",
                iconOnly: compact,
                isOn: s.active == true,
                tint: FLEQTheme.bypassCoral,
                showsLED: !compact,
                enabled: enabled && s.enabled == true,
                accessibilityTitle: "Bypass"
            ) {
                onPressGlobal(.eqBypass)
            }
        }
    }

    private var scaleText: String {
        scaleValue
            .flatMap(template.gainScale.scale.real)
            .map { String(format: "%.0f %%", $0 * 100) } ?? ""
    }

    private var outputText: String {
        outputValue
            .map { template.outputDB($0) }
            .map { $0.isFinite ? String(format: "%+.1f dB", $0) : "-inf dB" } ?? ""
    }
}
