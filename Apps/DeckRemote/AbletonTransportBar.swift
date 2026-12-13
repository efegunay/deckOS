import DeckCore
import SwiftUI

/// The Ableton Live page's bottom bar (integrations-design.md "Transport bar"): keys, position, tempo with
/// tap and -/+, and what is recorded. Display only, like the strips: each key presses its own control ID
/// (security.md K1).
struct AbletonTransportBar: View {
    let view: RemoteViewState
    let connected: Bool
    let style: FLTransportBar.Style
    let press: (DynamicSlot) -> Void

    private func state(_ key: AbletonTransport) -> ControlState? {
        view.states[DynamicSlot.abletonTransport(key).controlID]
    }
    private func isOn(_ key: AbletonTransport) -> Bool { state(key)?.active == true }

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
        case .full:
            HStack(spacing: 22) {
                keys
                position
                tempo
                recording
                Spacer(minLength: 0)
                HStack(spacing: 8) {
                    option(.loop)
                    option(.metronome)
                }
            }
        case .medium:
            HStack(spacing: 12) {
                keys
                position
                tempo
                Spacer(minLength: 0)
                option(.metronome)
                more([.loop])
            }
        case .twoRows:
            VStack(spacing: 8) {
                HStack(spacing: 12) {
                    position
                    Spacer(minLength: 0)
                    tempo
                    Spacer(minLength: 0)
                    recording
                }
                HStack(spacing: 8) {
                    keys
                    Spacer(minLength: 0)
                    option(.metronome)
                    more([.loop])
                }
            }
        case .compact:
            HStack(spacing: 12) {
                keys
                position
                more([.loop, .metronome], tempo: true)
            }
        }
    }

    // MARK: Keys

    private var keys: some View {
        HStack(spacing: 8) {
            key(.stop, "stop.fill")
            key(.play, "play.fill", fill: isOn(.play) ? DeckStyle.accent : nil)
                .accessibilityAddTraits(isOn(.play) ? .isSelected : [])
            key(.record, "record.circle", fill: isOn(.record) ? DeckStyle.danger : nil)
                .accessibilityAddTraits(isOn(.record) ? .isSelected : [])
            key(.sessionRecord, "circle.dashed.inset.filled", fill: isOn(.sessionRecord) ? DeckStyle.danger : nil)
                .accessibilityAddTraits(isOn(.sessionRecord) ? .isSelected : [])
        }
    }

    private func option(_ key: AbletonTransport) -> some View {
        self.key(key, key == .loop ? "repeat" : "metronome", fill: isOn(key) ? DeckStyle.accent : nil)
            .accessibilityAddTraits(isOn(key) ? .isSelected : [])
    }

    private func key(_ key: AbletonTransport, _ symbol: String, fill: Color? = nil) -> some View {
        FLRoundKey(symbol: symbol, label: key.title, fill: fill) { press(.abletonTransport(key)) }.equatable()
    }

    /// Toggles, and with `tempo` the tempo keys too (no room for them on the bar).
    private func more(_ keys: [AbletonTransport], tempo: Bool = false) -> some View {
        AbletonMoreMenu(toggles: keys, on: keys.filter(isOn),
                        presses: tempo ? [.tapTempo, .tempoDown, .tempoUp] : []) { press(.abletonTransport($0)) }
            .equatable()
    }

    // MARK: Readouts

    private var position: some View {
        readout(state(.play)?.subtitle, "Position", width: 70)
    }

    /// Live's tempo between -1 and +1, and Tap: all three are faster here than with the mouse.
    private var tempo: some View {
        HStack(spacing: 6) {
            AbletonSmallKey(label: Text(Image(systemName: "minus")), title: AbletonTransport.tempoDown.title) {
                press(.abletonTransport(.tempoDown))
            }
            .equatable()
            readout(state(.play)?.note, "BPM", width: 52)
            AbletonSmallKey(label: Text(Image(systemName: "plus")), title: AbletonTransport.tempoUp.title) {
                press(.abletonTransport(.tempoUp))
            }
            .equatable()
            AbletonSmallKey(label: Text("Tap"), title: AbletonTransport.tapTempo.title) {
                press(.abletonTransport(.tapTempo))
            }
            .equatable()
        }
    }

    private func readout(_ value: String?, _ title: String, width: CGFloat) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(value ?? "\u{2013}")
                .font(.title3.weight(.semibold))
                .monospacedDigit()
            Text(title)
                .font(.caption)
                .foregroundStyle(DeckStyle.secondaryText)
        }
        .lineLimit(1)
        .fixedSize()
        // The bar does not move while the song plays.
        .frame(minWidth: width, alignment: .leading)
        .accessibilityElement(children: .combine)
    }

    /// Armed tracks, red while Live records.
    @ViewBuilder private var recording: some View {
        let on = isOn(.record) || isOn(.sessionRecord)
        let names = state(.record)?.subtitle
        if on || names != nil {
            VStack(alignment: .leading, spacing: 1) {
                HStack(spacing: 6) {
                    Circle().fill(on ? DeckStyle.danger : DeckStyle.secondaryText).frame(width: 9, height: 9)
                    Text(!on ? "Armed" : isOn(.play) ? "Recording" : "Record Ready")
                        .font(.subheadline.weight(.semibold))
                }
                Text(names ?? "No tracks armed")
                    .font(.footnote)
                    .foregroundStyle(DeckStyle.secondaryText)
            }
            .lineLimit(1)
            .frame(maxWidth: 150, alignment: .leading)
            .accessibilityElement(children: .combine)
        }
    }
}

/// A small capsule key of the tempo readout. `Equatable`: the position changes ten times a second.
private struct AbletonSmallKey: View, Equatable {
    let label: Text
    let title: String
    let press: () -> Void

    static func == (a: Self, b: Self) -> Bool { a.title == b.title }

    var body: some View {
        Button(action: press) {
            label
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(DeckStyle.text)
                .padding(.horizontal, 12)
                .frame(minWidth: 44, minHeight: 44)
                .background(Capsule().fill(DeckStyle.well))
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(title)
    }
}

private struct AbletonMoreMenu: View, Equatable {
    let toggles: [AbletonTransport]
    let on: [AbletonTransport]
    let presses: [AbletonTransport]
    let press: (AbletonTransport) -> Void

    static func == (a: Self, b: Self) -> Bool { a.toggles == b.toggles && a.on == b.on && a.presses == b.presses }

    var body: some View {
        Menu {
            ForEach(toggles, id: \.self) { key in
                Toggle(key.title, isOn: Binding(get: { on.contains(key) }, set: { _ in press(key) }))
            }
            ForEach(presses, id: \.self) { key in
                Button(key.title) { press(key) }
            }
        } label: {
            FLRoundKeyLabel(symbol: "ellipsis")
        }
        .accessibilityLabel("More")
    }
}
