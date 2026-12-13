import DeckCore
import SwiftUI

/// The Logic Pro page's bottom bar (integrations-design.md "Transport bar", layout B): go to start, rewind, forward,
/// play, stop, record, cycle, metronome and the position from Logic's time display. Mackie Control has no tempo, so
/// none is shown. Display only: each key presses its own control ID (security.md K1).
struct LogicTransportBar: View {
    let view: RemoteViewState
    let connected: Bool
    let style: FLTransportBar.Style
    let press: (DynamicSlot) -> Void

    private func state(_ key: LogicTransport) -> ControlState? {
        view.states[DynamicSlot.logicTransport(key).controlID]
    }
    private func isOn(_ key: LogicTransport) -> Bool { state(key)?.active == true }

    var body: some View {
        content
            .padding(.horizontal, DeckStyle.isPhone ? 10 : 14)
            .padding(.vertical, style == .compact ? 4 : 10)
            .background(RoundedRectangle(cornerRadius: DeckStyle.keyRadius, style: .continuous)
                .fill(DeckStyle.surface))
            .opacity(connected && state(.play)?.enabled == true ? 1 : 0.5)
            .disabled(!connected || state(.play)?.enabled != true)
    }

    @ViewBuilder private var content: some View {
        switch style {
        case .full, .medium:
            HStack(spacing: 8) {
                key(.start, "backward.end.fill")
                key(.rewind, "backward.fill")
                key(.forward, "forward.fill")
                main
                options
                Spacer(minLength: 0)
                position
            }
        case .twoRows:
            VStack(spacing: 8) {
                HStack {
                    position
                    Spacer(minLength: 0)
                    options
                }
                HStack(spacing: 8) {
                    key(.start, "backward.end.fill")
                    key(.rewind, "backward.fill")
                    key(.forward, "forward.fill")
                    Spacer(minLength: 0)
                    main
                }
            }
        case .compact:
            HStack(spacing: 8) {
                main
                position
                more
            }
        }
    }

    private var main: some View {
        HStack(spacing: 8) {
            key(.play, "play.fill", fill: isOn(.play) ? DeckStyle.accent : nil)
                .accessibilityAddTraits(isOn(.play) ? .isSelected : [])
            key(.stop, "stop.fill")
            key(.record, "record.circle", fill: isOn(.record) ? DeckStyle.danger : nil)
                .accessibilityAddTraits(isOn(.record) ? .isSelected : [])
        }
    }

    private var options: some View {
        HStack(spacing: 8) {
            key(.cycle, "repeat", fill: isOn(.cycle) ? DeckStyle.accent : nil)
                .accessibilityAddTraits(isOn(.cycle) ? .isSelected : [])
            key(.click, "metronome", fill: isOn(.click) ? DeckStyle.accent : nil)
                .accessibilityAddTraits(isOn(.click) ? .isSelected : [])
        }
    }

    private func key(_ key: LogicTransport, _ symbol: String, fill: Color? = nil) -> some View {
        FLRoundKey(symbol: symbol, label: key.title, fill: fill) { press(.logicTransport(key)) }.equatable()
    }

    /// iPhone in landscape: the keys used less go into a menu.
    private var more: some View {
        Menu {
            Button(LogicTransport.start.title) { press(.logicTransport(.start)) }
            Button(LogicTransport.rewind.title) { press(.logicTransport(.rewind)) }
            Button(LogicTransport.forward.title) { press(.logicTransport(.forward)) }
            Toggle(LogicTransport.cycle.title, isOn: Binding(get: { isOn(.cycle) },
                                                             set: { _ in press(.logicTransport(.cycle)) }))
            Toggle(LogicTransport.click.title, isOn: Binding(get: { isOn(.click) },
                                                             set: { _ in press(.logicTransport(.click)) }))
        } label: {
            FLRoundKeyLabel(symbol: "ellipsis")
        }
        .accessibilityLabel("More")
    }

    /// Bars, beats, divisions and ticks, as Logic's own display shows them.
    private var position: some View {
        VStack(alignment: .trailing, spacing: 1) {
            Text(state(.play)?.subtitle ?? "\u{2013}")
                .font(style == .compact ? .title3.weight(.semibold) : .title2.weight(.semibold))
                .monospacedDigit()
            Text("Position")
                .font(.caption)
                .foregroundStyle(DeckStyle.secondaryText)
        }
        .lineLimit(1)
        .fixedSize()
        .frame(minWidth: 96, alignment: .trailing)
        .accessibilityElement(children: .combine)
    }
}
