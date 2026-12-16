import DeckCore
import SwiftUI

/// Compare and undo for a plug-in page (integrations-design.md "Plug-in templates", shared by every template):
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
    /// The template's own switches at the end of the bar (an EQ's auto gain, say).
    @ViewBuilder var trailing: Trailing

    var body: some View {
        HStack(spacing: compact ? 6 : 10) {
            if canBypass {
                PluginHoldKey(title: compact ? "Original" : "Hear original", enabled: enabled, onChange: original)
            }
            slots
            if compact {
                Button("Copy to \(onB ? "A" : "B")", systemImage: "doc.on.doc", action: copy)
                    .labelStyle(.iconOnly)
                    .modifier(BarButton(enabled: enabled))
            } else {
                Button("Copy \(onB ? "B → A" : "A → B")", action: copy)
                    .modifier(BarButton(enabled: enabled))
            }
            Group {
                if compact {
                    Button("Undo", systemImage: "arrow.uturn.backward", action: undo).labelStyle(.iconOnly)
                } else {
                    Button("Undo", systemImage: "arrow.uturn.backward", action: undo)
                }
            }
            .modifier(BarButton(enabled: enabled && canUndo))
            Button("Redo", systemImage: "arrow.uturn.forward", action: redo)
                .labelStyle(.iconOnly)
                .modifier(BarButton(enabled: enabled && canRedo))
            Spacer(minLength: 0)
            trailing
        }
        .padding(compact ? 6 : 8)
        .background(RoundedRectangle(cornerRadius: DeckStyle.keyRadius).fill(DeckStyle.surface))
    }

    private var slots: some View {
        HStack(spacing: 2) {
            ForEach([PluginABSlot.a, .b], id: \.self) { slot in
                let on = (slot == .b) == onB
                Button { select(slot) } label: {
                    Text(slot == .a ? "A" : "B")
                        .font(.headline)
                        .foregroundStyle(on ? Color.black : DeckStyle.secondaryText)
                        .frame(width: 44, height: 40)
                        .background(RoundedRectangle(cornerRadius: 9).fill(on ? Color.yellow : .clear))
                        // A dot on the other slot when switching would change something.
                        .overlay(alignment: .topTrailing) {
                            if !on && otherDiffers {
                                Circle().fill(Color.yellow).frame(width: 6, height: 6).padding(5)
                            }
                        }
                }
                .buttonStyle(.plain)
                .disabled(!enabled)
                .accessibilityLabel("Setting \(slot == .a ? "A" : "B")")
                .accessibilityAddTraits(on ? .isSelected : [])
            }
        }
        .padding(2)
        .background(RoundedRectangle(cornerRadius: 11).fill(DeckStyle.well))
    }
}

private struct BarButton: ViewModifier {
    let enabled: Bool

    func body(content: Content) -> some View {
        content
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(enabled ? DeckStyle.text : DeckStyle.secondaryText)
            .padding(.horizontal, 12)
            .frame(minWidth: 44, minHeight: 44)
            .background(RoundedRectangle(cornerRadius: 11).fill(DeckStyle.well))
            .buttonStyle(.plain)
            .disabled(!enabled)
    }
}
