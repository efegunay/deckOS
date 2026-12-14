import DeckCore
import SwiftUI

/// The FL Studio page's bottom bar (integrations-design.md "Transport bar"): keys, position, tempo and what is
/// recorded. Display only, like the strips: each key presses its own control ID (security.md K1).
struct FLTransportBar: View {
    enum Style {
        case full, medium, twoRows, compact

        init(width: CGFloat) { self = width >= 940 ? .full : width >= 720 ? .medium : .twoRows }
    }

    let view: RemoteViewState
    let connected: Bool
    let style: Style
    let press: (DynamicSlot) -> Void

    private func state(_ key: FLStudioTransport) -> ControlState? {
        view.states[DynamicSlot.flStudioTransport(key).controlID]
    }
    private func isOn(_ key: FLStudioTransport) -> Bool { state(key)?.active == true }

    var body: some View {
        content.transportBarChrome(compact: style == .compact, enabled: connected && state(.play)?.enabled == true)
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
                modePicker
                HStack(spacing: 8) {
                    option(.metronome)
                    option(.countIn)
                    option(.loopRecord)
                }
            }
        case .medium:
            HStack(spacing: 12) {
                keys
                position
                tempo
                recording
                Spacer(minLength: 0)
                modePicker
                more([.metronome, .countIn, .loopRecord])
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
                    more([.songMode, .countIn, .loopRecord])
                }
            }
        case .compact:
            HStack(spacing: 12) {
                keys
                position
                more([.songMode, .metronome, .countIn, .loopRecord])
            }
        }
    }

    // MARK: Keys

    private var keys: some View {
        HStack(spacing: 8) {
            key(.stop, "stop.fill")
            key(.play, isOn(.play) ? "pause.fill" : "play.fill", label: isOn(.play) ? "Pause" : "Play")
            key(.record, "record.circle", fill: isOn(.record) ? DeckStyle.danger : nil)
                .accessibilityAddTraits(isOn(.record) ? .isSelected : [])
        }
    }

    private func option(_ key: FLStudioTransport) -> some View {
        self.key(key, Self.symbol(key), fill: isOn(key) ? DeckStyle.accent : nil)
            .accessibilityAddTraits(isOn(key) ? .isSelected : [])
    }

    private static func symbol(_ key: FLStudioTransport) -> String {
        switch key {
        case .metronome: return "metronome"
        case .countIn: return "timer"
        default: return "repeat"
        }
    }

    private func key(_ key: FLStudioTransport, _ symbol: String, label: String? = nil, fill: Color? = nil) -> some View {
        FLRoundKey(symbol: symbol, label: label ?? key.title, fill: fill) { press(.flStudioTransport(key)) }.equatable()
    }

    private func more(_ keys: [FLStudioTransport]) -> some View {
        FLMoreMenu(keys: keys, on: keys.filter(isOn)) { press(.flStudioTransport($0)) }.equatable()
    }

    private var modePicker: some View {
        HStack(spacing: 0) {
            mode("Pattern", song: false)
            mode("Song", song: true)
        }
        .padding(.horizontal, 4)
        .background(Capsule().fill(DeckStyle.well))
    }

    private func mode(_ title: String, song: Bool) -> some View {
        let selected = isOn(.songMode) == song
        return Button { if !selected { press(.flStudioTransport(.songMode)) } } label: {
            Text(title)
                .font(.subheadline.weight(selected ? .semibold : .medium))
                .foregroundStyle(selected ? DeckStyle.text : DeckStyle.secondaryText)
                .lineLimit(1)
                .fixedSize()
                .padding(.horizontal, 12)
                .frame(minHeight: 48)
                .background(Capsule().fill(selected ? DeckStyle.well : .clear).padding(.vertical, 4))
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    // MARK: Readouts

    private var position: some View { readout(state(.play)?.subtitle, "Position", width: 86) }
    private var tempo: some View { readout(state(.play)?.note, "BPM", width: 44) }

    private func readout(_ value: String?, _ title: String, width: CGFloat) -> some View {
        TransportReadout(value: value, title: title, width: width)
    }

    /// Armed tracks, red while FL Studio's record button is on.
    private var recording: some View {
        TransportRecording(on: isOn(.record), playing: isOn(.play), names: state(.record)?.subtitle)
    }
}

/// `Equatable`: the position changes about 20 times a second, the keys do not.
struct FLRoundKey: View, Equatable {
    let symbol: String
    let label: String
    let fill: Color?
    let press: () -> Void

    static func == (a: Self, b: Self) -> Bool { a.symbol == b.symbol && a.label == b.label && a.fill == b.fill }

    var body: some View {
        Button(action: press) { FLRoundKeyLabel(symbol: symbol, fill: fill) }
            .buttonStyle(.plain)
            .accessibilityLabel(label)
            // Its Dynamic Type is capped: a long press shows it large instead (HIG).
            .accessibilityShowsLargeContentViewer()
    }
}

struct FLRoundKeyLabel: View {
    let symbol: String
    var fill: Color?

    var body: some View {
        let size: CGFloat = DeckStyle.isPhone ? 44 : 48
        Image(systemName: symbol)
            .font(.body.weight(.semibold))
            .foregroundStyle(fill == nil ? DeckStyle.text : .white)
            .frame(width: size, height: size)
            .background(Circle().fill(fill ?? DeckStyle.well))
    }
}

private struct FLMoreMenu: View, Equatable {
    let keys: [FLStudioTransport]
    let on: [FLStudioTransport]
    let press: (FLStudioTransport) -> Void

    static func == (a: Self, b: Self) -> Bool { a.keys == b.keys && a.on == b.on }

    var body: some View {
        Menu {
            ForEach(keys, id: \.self) { key in
                Toggle(key.title, isOn: Binding(get: { on.contains(key) }, set: { _ in press(key) }))
            }
        } label: {
            FLRoundKeyLabel(symbol: "ellipsis")
        }
        .accessibilityLabel("More")
    }
}

extension View {
    /// The look the FL Studio, Ableton Live and Logic bars share: dim and off while the app is away.
    func transportBarChrome(compact: Bool, enabled: Bool) -> some View {
        padding(.horizontal, DeckStyle.isPhone ? 10 : 14)
            .padding(.vertical, compact ? 4 : 10)
            .background(RoundedRectangle(cornerRadius: DeckStyle.keyRadius, style: .continuous)
                .fill(DeckStyle.surface))
            .opacity(enabled ? 1 : 0.5)
            .disabled(!enabled)
    }
}

/// A transport readout: the value large, what it is small under it (FL Studio and Ableton Live).
struct TransportReadout: View {
    let value: String?
    let title: String
    /// The bar does not move while the song plays.
    let width: CGFloat

    var body: some View {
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
        .frame(minWidth: width, alignment: .leading)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.updatesFrequently)
    }
}

/// Armed tracks, red while the app records; nothing when no track is armed and nothing records.
struct TransportRecording: View {
    let on: Bool
    let playing: Bool
    let names: String?

    var body: some View {
        if on || names != nil {
            VStack(alignment: .leading, spacing: 1) {
                HStack(spacing: 6) {
                    Circle().fill(on ? DeckStyle.danger : DeckStyle.secondaryText).frame(width: 9, height: 9)
                    Text(!on ? "Armed" : playing ? "Recording" : "Record Ready")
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
