import DeckCore
import SwiftUI

/// Compare and undo for a plug-in page (integrations-design.md "Plug-in templates"):
/// hold to hear the plug-in bypassed, A/B snapshots, copy, undo and redo. The page owns the snapshots
/// (`PluginAB`, `PluginHistory`) and sends values through its own controls (security.md K1).
struct PluginCompareBar<Trailing: View>: View {
    let compact: Bool
    let enabled: Bool
    /// Hold-to-bypass is offered (the template has a bypass).
    let canBypass: Bool
    let onB: Bool
    let otherDiffers: Bool
    let canUndo: Bool
    let canRedo: Bool
    /// The hold-to-bypass key went down (true) or up (false).
    let original: (Bool) -> Void
    let select: (PluginABSlot) -> Void
    let copy: () -> Void
    let undo: () -> Void
    let redo: () -> Void
    /// Condensed horizontal density for Variant B's slim edge bar.
    var slim = false
    /// The template's own switches at the end of the bar (an EQ's globals, auto gain, bypass).
    @ViewBuilder let trailing: Trailing

    var body: some View {
        Group {
            if compact {
                HStack(spacing: 6) {
                    compareControls(iconOnly: true)
                    Spacer(minLength: 0)
                    trailing
                }
            } else {
                // Single-row edge bar on standard iPad widths; falls back cleanly to two rows in Split View.
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: slim ? 6 : 8) {
                        compareControls(iconOnly: slim)
                        Spacer(minLength: 6)
                        trailing
                    }
                    HStack(spacing: 6) {
                        compareControls(iconOnly: true)
                        Spacer(minLength: 4)
                        trailing
                    }
                    VStack(spacing: 6) {
                        HStack(spacing: 6) {
                            compareControls(iconOnly: false)
                            Spacer(minLength: 0)
                        }
                        HStack(spacing: 6) {
                            Spacer(minLength: 0)
                            trailing
                        }
                    }
                }
            }
        }
        .padding(.horizontal, compact ? 6 : 10)
        .padding(.vertical, compact || slim ? 6 : 8)
        .background {
            RoundedRectangle(cornerRadius: FLEQTheme.panelRadius)
                .fill(FLEQTheme.panel)
                .stroke(FLEQTheme.border, lineWidth: 1)
        }
        .overlay(alignment: .top) {
            Rectangle()
                .fill(FLEQTheme.specular)
                .frame(height: 1)
                .padding(.horizontal, 12)
                .accessibilityHidden(true)
        }
    }

    @ViewBuilder
    private func compareControls(iconOnly: Bool) -> some View {
        if canBypass {
            PluginHoldKey(title: iconOnly ? "Orig" : "Hear original", enabled: enabled, onChange: original)
        }
        slots
        if iconOnly {
            Button("Copy to \(onB ? "A" : "B")", systemImage: "doc.on.doc", action: copy)
                .labelStyle(.iconOnly)
                .modifier(CompareBarButton(enabled: enabled))
        } else {
            Button("Copy \(onB ? "B → A" : "A → B")", action: copy)
                .modifier(CompareBarButton(enabled: enabled))
        }
        Group {
            if iconOnly {
                Button("Undo", systemImage: "arrow.uturn.backward", action: undo).labelStyle(.iconOnly)
            } else {
                Button("Undo", systemImage: "arrow.uturn.backward", action: undo)
            }
        }
        .modifier(CompareBarButton(enabled: enabled && canUndo))
        Button("Redo", systemImage: "arrow.uturn.forward", action: redo)
            .labelStyle(.iconOnly)
            .modifier(CompareBarButton(enabled: enabled && canRedo))
    }

    private var slots: some View {
        HStack(spacing: 2) {
            ForEach([PluginABSlot.a, .b], id: \.self) { slot in
                let on = (slot == .b) == onB
                Button { select(slot) } label: {
                    Text(slot == .a ? "A" : "B")
                        .font(.subheadline.bold())
                        .foregroundStyle(on ? FLEQTheme.darkInk : FLEQTheme.textSecondary)
                        .frame(minWidth: FLEQTheme.minimumTouchTarget, minHeight: FLEQTheme.minimumTouchTarget)
                        .background {
                            RoundedRectangle(cornerRadius: 7)
                                .fill(on ? FLEQTheme.soloAmber : Color.clear)
                        }
                        // A dot on the other slot when switching would change something.
                        .overlay(alignment: .topTrailing) {
                            if !on && otherDiffers {
                                Circle()
                                    .fill(FLEQTheme.soloAmber)
                                    .frame(width: 6, height: 6)
                                    .padding(6)
                                    .accessibilityHidden(true)
                            }
                        }
                        .contentShape(.rect(cornerRadius: 7))
                }
                .buttonStyle(.plain)
                .disabled(!enabled)
                .accessibilityLabel("Setting \(slot == .a ? "A" : "B")")
                .accessibilityValue(on ? "Active" : otherDiffers ? "Different" : "Same")
                .accessibilityAddTraits(on ? .isSelected : [])
            }
        }
        .padding(2)
        .background {
            RoundedRectangle(cornerRadius: FLEQTheme.buttonRadius)
                .fill(FLEQTheme.well)
                .stroke(FLEQTheme.border, lineWidth: 1)
        }
    }
}

private struct CompareBarButton: ViewModifier {
    let enabled: Bool

    func body(content: Content) -> some View {
        content
            .font(.footnote.weight(.semibold))
            .foregroundStyle(enabled ? FLEQTheme.textPrimary : FLEQTheme.textMuted)
            .lineLimit(1)
            .padding(.horizontal, 10)
            .frame(minWidth: FLEQTheme.minimumTouchTarget, minHeight: FLEQTheme.minimumTouchTarget)
            .background {
                RoundedRectangle(cornerRadius: FLEQTheme.buttonRadius)
                    .fill(FLEQTheme.control)
                    .stroke(FLEQTheme.border, lineWidth: 1)
            }
            .contentShape(.rect(cornerRadius: FLEQTheme.buttonRadius))
            .buttonStyle(.plain)
            .disabled(!enabled)
            .opacity(enabled ? 1 : 0.48)
    }
}
