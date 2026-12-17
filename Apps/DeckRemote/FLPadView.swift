import DeckCore
import SwiftUI

/// The Pads area of the FL Studio page (FLStudioPads.swift): sixteen pads that play the channel rack's channels,
/// or the selected channel's FPC pads, with the names and colours FL Studio reports. A pad sounds from touch down
/// until the finger lifts; several fingers play together. Display only: a pad sends its control ID and how hard it
/// was struck, the Mac decides the channel and note (security.md K1).
///
/// Velocity: where the finger lands on the pad (top loud, bottom soft), or fixed (the Mac's 100). Same on iPad and
/// iPhone: 4 x 4 pads, pad 1 at the bottom left as on hardware.
struct FLPadView: View {
    let view: RemoteViewState
    let connected: Bool
    /// `down` with a velocity (nil: fixed), then `up`/`cancel`.
    let press: (DynamicSlot, KeyEvent, Double?) -> Void
    let tap: (DynamicSlot) -> Void
    @AppStorage("flPadsFixedVelocity") private var fixedVelocity = false

    private func state(_ part: FLPadSlot) -> ControlState? { view.states[DynamicSlot.flStudioPad(part).controlID] }

    private var banks: [Int] {
        (0..<FLStudioPads.banks).filter { state(.bank($0)).map { $0.hidden != true } == true }
    }

    var body: some View {
        VStack(spacing: DeckStyle.isPhone ? 8 : 12) {
            controls
            Grid(horizontalSpacing: DeckStyle.isPhone ? 7 : 10, verticalSpacing: DeckStyle.isPhone ? 7 : 10) {
                ForEach(0..<4, id: \.self) { row in
                    GridRow {
                        ForEach(0..<4, id: \.self) { col in
                            let i = (3 - row) * 4 + col
                            FLPadKey(state: state(.pad(i)), connected: connected, fixed: fixedVelocity) { event, velocity in
                                press(.flStudioPad(.pad(i)), event, velocity)
                            }
                        }
                    }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    private var controls: some View {
        HStack(spacing: 10) {
            if !banks.isEmpty {
                HStack(spacing: 2) {
                    ForEach(banks, id: \.self) { b in
                        let s = state(.bank(b))
                        let selected = s?.active == true
                        Button { tap(.flStudioPad(.bank(b))) } label: {
                            Text(s?.title ?? "")
                                .font(.subheadline.weight(selected ? .semibold : .medium))
                                .foregroundStyle(selected ? DeckStyle.text : DeckStyle.secondaryText)
                                .padding(.horizontal, 16)
                                .frame(minHeight: 44)
                                .background(Capsule().fill(selected ? DeckStyle.well : .clear).padding(.vertical, 4))
                                .contentShape(Capsule())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Bank \(s?.title ?? "")")
                        .accessibilityAddTraits(selected ? .isSelected : [])
                    }
                }
                .padding(.horizontal, 4)
                .background(Capsule().fill(DeckStyle.surface))
            }
            Spacer(minLength: 0)
            Picker("Velocity", selection: $fixedVelocity) {
                Text(DeckStyle.isPhone ? "Touch" : "Velocity: Touch").tag(false)
                Text(DeckStyle.isPhone ? "Fixed" : "Fixed 100").tag(true)
            }
            .pickerStyle(.segmented)
            .fixedSize()
        }
    }
}

/// One pad. Plays at touch down (no tap delay, protocol.md 6.1) and ends when the finger lifts or the gesture is
/// cancelled; SwiftUI gives each pad its own touch, so pads play together.
private struct FLPadKey: View {
    let state: ControlState?
    let connected: Bool
    let fixed: Bool
    let send: (KeyEvent, Double?) -> Void
    /// Velocity of the touch on the pad now, for the light; nil when not touched.
    @State private var hit: Double?
    /// Resets when the touch ends or the system cancels it (no `onEnded` then): the note always ends (K7).
    @GestureState private var touching = false

    private var shown: Bool { state.map { $0.hidden != true } == true }
    private var enabled: Bool { connected && state?.enabled == true }
    private var color: Color { state?.color.map { Color(rgb: $0) } ?? DeckStyle.well }

    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .topLeading) {
                RoundedRectangle(cornerRadius: DeckStyle.isPhone ? 12 : 16, style: .continuous)
                    .fill(hit != nil ? color.opacity(0.25 + 0.55 * (hit ?? 0)) : DeckStyle.surface)
                if shown {
                    Rectangle().fill(color).frame(height: 5)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(state?.title ?? "")
                            .font((DeckStyle.isPhone ? Font.subheadline : .headline).weight(.semibold))
                            .lineLimit(2)
                        Spacer(minLength: 0)
                        Text(state?.subtitle ?? "")
                            .font(.caption.monospacedDigit())
                            .foregroundStyle(DeckStyle.secondaryText)
                    }
                    .padding(DeckStyle.isPhone ? 8 : 12)
                    .padding(.top, 4)
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: DeckStyle.isPhone ? 12 : 16, style: .continuous))
            .opacity(shown ? (enabled ? 1 : 0.45) : 0.3)
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 0, coordinateSpace: .local)
                .updating($touching) { _, touching, _ in touching = true }
                .onChanged { value in
                    guard hit == nil, shown, enabled else { return }
                    // Top of the pad loud, bottom soft; never silent.
                    let y = min(max(value.startLocation.y / max(geo.size.height, 1), 0), 1)
                    let velocity = 0.15 + 0.85 * (1 - y)
                    hit = fixed ? 0.75 : velocity
                    send(.down, fixed ? nil : velocity)
                }
                .onEnded { _ in end() })
            .onChange(of: touching) { if !touching { end() } }
            .onDisappear { end() }
            .onChange(of: enabled) { if !enabled { end() } }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(state?.title ?? "")
        .accessibilityAddTraits(.isButton)
        .accessibilityAction {
            guard shown, enabled else { return }
            send(.down, nil)
            send(.up, nil)
        }
    }

    private func end() {
        guard hit != nil else { return }
        hit = nil
        send(.up, nil)
    }
}
