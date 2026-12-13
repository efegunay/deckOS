import DeckCore
import SwiftUI

/// The Audio page (protocol.md 7.5) drawn as one card per app, so its mute and output buttons
/// read as that app's: in landscape a Control Center slider with the two buttons under it, in
/// portrait an iOS Settings slider row with the two buttons under it. The Mac's output fader
/// and "More ›" come last. Display only: every part presses the page's own controls by their
/// controlID, the same `down`/`up` and fader phases as the grid (K1).
struct AudioMixerView: View {
    @ObservedObject var controller: RemoteController
    let view: RemoteViewState
    let page: PageLayout

    /// One app slot of the page (`deckos.audio.N.*`).
    private struct Strip: Identifiable {
        let id: String
        let volume: ControlLayout
        let mute: ControlLayout?
        let menu: ControlLayout?
    }

    private static let button: CGFloat = 44

    /// The host's Audio page: it alone has the system output fader (protocol.md 7.5).
    static func isAudioPage(_ page: PageLayout) -> Bool {
        page.hidden != true && page.controls.contains { $0.controlID == DynamicSlot.audioMaster.controlID }
    }

    var body: some View {
        GeometryReader { geo in
            if geo.size.width > geo.size.height {
                wide(geo.size)
            } else {
                tall
            }
        }
    }

    // MARK: Controls of the page

    private let byID: [String: ControlLayout]

    init(controller: RemoteController, view: RemoteViewState, page: PageLayout) {
        _controller = ObservedObject(wrappedValue: controller)
        self.view = view
        self.page = page
        byID = Dictionary(page.controls.map { ($0.controlID, $0) }, uniquingKeysWith: { a, _ in a })
    }

    /// A control the page has and does not hide (an empty slot is not drawn, 7.5).
    private func shown(_ slot: DynamicSlot) -> ControlLayout? {
        guard let c = byID[slot.controlID], view.states[slot.controlID]?.hidden != true else { return nil }
        return c
    }

    private var strips: [Strip] {
        (0..<page.controls.count).compactMap { c in
            guard let volume = shown(.audioVolume(c)) else { return nil }
            return Strip(id: volume.controlID, volume: volume, mute: shown(.audioMute(c)),
                         menu: shown(.audioMenu(c)))
        }
    }

    private var master: ControlLayout? { shown(.audioMaster) }
    private var more: ControlLayout? { shown(.audioMore) }

    /// No app slot is filled: the empty state, and whether Mixr is off (the output fader's badge).
    private var mixrOff: Bool {
        view.states[DynamicSlot.audioMaster.controlID]?.badge == MixrAPI.offBadge
    }

    // MARK: Layouts

    /// Landscape: a column per app, like Control Center's tall sliders, the buttons under each.
    private func wide(_ size: CGSize) -> some View {
        let strips = self.strips
        let spacing = DeckStyle.keySpacing
        let lastColumn = master != nil || more != nil
        // Sized by the page's app slots, not the apps playing now, so columns keep their width
        // when an app starts or stops (like Control Center).
        let ids = byID
        let slots = (0..<page.controls.count).filter { ids[DynamicSlot.audioVolume($0).controlID] != nil }.count
        let count = CGFloat(max(slots, strips.count, 1) + (lastColumn ? 1 : 0))
        let width = max(1, min(240, (size.width - spacing * (count - 1)) / count))
        // A narrow column (an iPhone in landscape) stacks the two buttons, so the output's
        // device name keeps its room.
        let stacked = width < 170
        return HStack(spacing: spacing) {
            if strips.isEmpty {
                AudioEmptyView(mixrOff: mixrOff)
                    .frame(maxWidth: .infinity)
            } else {
                ForEach(strips) { strip in
                    card {
                        VStack(spacing: 10) {
                            fader(strip.volume, horizontal: false)
                            if stacked {
                                if let menu = strip.menu {
                                    outputButton(menu, app: title(strip.volume), fill: true)
                                }
                                if let mute = strip.mute {
                                    muteButton(mute, app: title(strip.volume), fill: true)
                                }
                            } else {
                                HStack(spacing: 8) {
                                    if let mute = strip.mute { muteButton(mute, app: title(strip.volume)) }
                                    if let menu = strip.menu {
                                        outputButton(menu, app: title(strip.volume), fill: true)
                                    }
                                }
                                .frame(height: Self.button)
                            }
                        }
                    }
                    .frame(width: width)
                }
            }
            if lastColumn {
                card {
                    VStack(spacing: 10) {
                        if let master { fader(master, horizontal: false) } else { Spacer(minLength: 0) }
                        // Without "More" the fader fills the card.
                        if let more {
                            moreButton(more)
                                // Level with the app columns' buttons.
                                .frame(height: stacked && !strips.isEmpty ? 2 * Self.button + 10 : Self.button,
                                       alignment: .bottom)
                        }
                    }
                }
                .frame(width: width)
            }
        }
        .frame(width: size.width, height: size.height)
    }

    /// Portrait: a card per app, the iOS slider row with the output and mute buttons under it.
    private var tall: some View {
        let strips = self.strips
        return ScrollView(.vertical) {
            VStack(spacing: 12) {
                if strips.isEmpty {
                    AudioEmptyView(mixrOff: mixrOff)
                        .frame(height: 220)
                }
                ForEach(strips) { strip in
                    VStack(spacing: 0) {
                        fader(strip.volume, horizontal: true)
                            .frame(height: PhoneMetrics.faderBar)
                        HStack(spacing: 10) {
                            if let menu = strip.menu {
                                outputButton(menu, app: title(strip.volume), fill: false)
                            }
                            Spacer(minLength: 0)
                            if let mute = strip.mute { muteButton(mute, app: title(strip.volume)) }
                        }
                        .padding(.horizontal, 14)
                        .padding(.bottom, 12)
                    }
                    .background(RoundedRectangle(cornerRadius: DeckStyle.keyRadius, style: .continuous)
                        .fill(DeckStyle.surface))
                }
                if let master {
                    fader(master, horizontal: true)
                        .frame(height: PhoneMetrics.faderBar)
                        .padding(.top, strips.isEmpty ? 0 : 8)
                }
                if let more { moreButton(more) }
            }
            .padding(.bottom, 24)
        }
        .scrollIndicators(.hidden)
        .scrollBounceBehavior(.basedOnSize)
    }

    private func card<Content: View>(@ViewBuilder _ content: () -> Content) -> some View {
        content()
            .padding(10)
            // Concentric with the slider plate inside it (radius 28, 10 in).
            .background(RoundedRectangle(cornerRadius: 38, style: .continuous)
                .fill(DeckStyle.surface))
    }

    // MARK: Parts

    private func title(_ control: ControlLayout) -> String {
        view.states[control.controlID]?.title ?? ""
    }

    private func isEnabled(_ control: ControlLayout) -> Bool {
        controller.connected && (view.states[control.controlID]?.enabled ?? false)
    }

    private func fader(_ control: ControlLayout, horizontal: Bool) -> some View {
        let state = view.states[control.controlID]
        return FaderView(title: state?.title ?? "", badge: state?.badge,
                         icon: state?.iconHash.flatMap { controller.icons[$0] },
                         value: state?.value, enabled: isEnabled(control),
                         onChange: { controller.fader(control.controlID, $0, $1) },
                         horizontal: horizontal)
    }

    /// A tap is the key's `down` and `up` (the host's keys here are `tap`, 6.1).
    private func press(_ control: ControlLayout) {
        controller.press(control.controlID, .down)
        controller.press(control.controlID, .up)
    }

    /// Round, like Control Center's buttons; red with the slashed speaker while the app is muted.
    /// `fill`: a full-width capsule (a narrow column), else a circle.
    private func muteButton(_ control: ControlLayout, app: String, fill: Bool = false) -> some View {
        let state = view.states[control.controlID]
        let muted = state?.title == DynamicText.unmute
        let enabled = isEnabled(control)
        return Button { press(control) } label: {
            Image(systemName: muted ? "speaker.slash.fill" : "speaker.wave.2.fill")
                .font(.body.weight(.semibold))
                .foregroundStyle(muted ? Color.white : DeckStyle.text)
                .frame(maxWidth: fill ? .infinity : Self.button)
                .frame(width: fill ? nil : Self.button, height: Self.button)
                .background(Capsule().fill(muted ? DeckStyle.danger : DeckStyle.well))
        }
        .buttonStyle(.plain)
        .disabled(!enabled)
        .opacity(enabled ? 1 : 0.5)
        .accessibilityLabel("\(state?.title ?? DynamicText.mute) \(app)")
    }

    /// The app's output device; opens the audio menu to pick another (7.5).
    private func outputButton(_ control: ControlLayout, app: String, fill: Bool) -> some View {
        let state = view.states[control.controlID]
        let enabled = isEnabled(control)
        let device = state?.title ?? DynamicText.output
        return Button { press(control) } label: {
            HStack(spacing: 6) {
                Image(systemName: "hifispeaker.fill")
                    .accessibilityHidden(true)
                Text(device)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                if !fill {
                    Image(systemName: "chevron.up.chevron.down")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(DeckStyle.secondaryText)
                        .accessibilityHidden(true)
                }
            }
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(DeckStyle.text)
            .padding(.horizontal, 12)
            .frame(maxWidth: fill ? .infinity : nil)
            .frame(height: Self.button)
            .background(Capsule().fill(DeckStyle.well))
        }
        .buttonStyle(.plain)
        .disabled(!enabled)
        .opacity(enabled ? 1 : 0.5)
        .accessibilityLabel("\(app) output: \(device)")
    }

    /// "More 1/2": the next group of apps.
    private func moreButton(_ control: ControlLayout) -> some View {
        let state = view.states[control.controlID]
        let enabled = isEnabled(control)
        return Button { press(control) } label: {
            HStack(spacing: 6) {
                Text(KeyTitle(state?.title ?? DynamicText.more).text)
                if let badge = state?.badge {
                    Text(badge).foregroundStyle(DeckStyle.secondaryText).monospacedDigit()
                }
                Image(systemName: "chevron.right")
                    .font(.caption.weight(.semibold))
                    .accessibilityHidden(true)
            }
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(DeckStyle.text)
            .lineLimit(1)
            .minimumScaleFactor(0.7)
            .padding(.horizontal, 14)
            .frame(maxWidth: .infinity)
            .frame(minHeight: Self.button)
            .background(Capsule().fill(DeckStyle.well))
        }
        .buttonStyle(.plain)
        .disabled(!enabled)
        .opacity(enabled ? 1 : 0.5)
    }
}
