import DeckCore
import SwiftUI

/// The meeting page (security.md 5.20, direction B): five equal keys for the call in Zoom, Teams,
/// Meet or a Discord voice channel (there the third key deafens and Leave disconnects), with the app's live state. Display only: each key presses its own control ID with `down` and
/// `up` (K1); the Mac decides what that does in the app.
///
/// - Mic: a tap toggles. No hold-to-talk yet: a hold the host does not track could leave the mic
///   open when the connection drops (security.md 5.20, K7).
/// - Leave: held for `leaveHold` with a filling ring, so a stray tap never ends a call.
/// - Stop Sharing: live only while a share runs; there is no key that starts one.
struct MeetingView: View {
    @ObservedObject var controller: RemoteController
    let view: RemoteViewState
    let page: PageLayout
    @Environment(\.verticalSizeClass) private var heightClass
    @Environment(\.horizontalSizeClass) private var widthClass

    static let leaveHold: Double = 0.6

    static func isMeeting(_ page: PageLayout) -> Bool {
        page.controls.contains { $0.controlID == DynamicSlot.meeting(.mic).controlID }
    }

    private func state(_ key: MeetingKey) -> ControlState? { view.states[DynamicSlot.meeting(key).controlID] }

    /// iPhone held upright, or a narrow iPad window: two columns.
    private var narrow: Bool {
        heightClass != .compact && (DeckStyle.isPhone || widthClass == .compact)
    }

    var body: some View {
        let gap = DeckStyle.keySpacing
        VStack(alignment: .leading, spacing: gap) {
            header
            if narrow {
                Grid(horizontalSpacing: gap, verticalSpacing: gap) {
                    GridRow { key(.mic); key(.camera) }
                    GridRow { key(.hand); key(.share) }
                }
                key(.leave).frame(height: 72)
            } else {
                HStack(spacing: gap) { key(.mic); key(.camera); key(.hand) }
                HStack(spacing: gap) {
                    key(.share).frame(maxWidth: .infinity)
                    key(.leave).frame(maxWidth: .infinity)
                }
                .frame(maxHeight: .infinity)
            }
        }
        .padding(.bottom, DeckStyle.isPhone ? 8 : 0)
    }

    private var header: some View {
        // "No call" sits on every key when there is none; one line here says it once.
        let noCall = state(.mic)?.badge == MeetingText.noCall
        return HStack(spacing: 8) {
            if !DeckStyle.isPhone {
                Text(page.title).font(.title2.weight(.bold))
            }
            Text(noCall ? "No call right now. Start one in Zoom, Teams, Meet or Discord on the Mac."
                 : view.appTab(page)?.title ?? MeetingText.page)
                .font(.subheadline)
                .foregroundStyle(DeckStyle.secondaryText)
        }
    }

    private func key(_ key: MeetingKey) -> some View {
        let s = state(key)
        return MeetingKeyView(key: key, state: s, connected: controller.connected) { event in
            controller.press(DynamicSlot.meeting(key).controlID, event)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

/// One meeting key: a large card with the symbol, the title and the app's state.
private struct MeetingKeyView: View {
    let key: MeetingKey
    let state: ControlState?
    let connected: Bool
    let send: (KeyEvent) -> Void

    @State private var isDown = false
    @State private var holdTask: Task<Void, Never>?
    /// This touch became a swipe: it sends nothing until the finger lifts.
    @State private var swiped = false
    /// Leave: the ring fills while held.
    @State private var progress: Double = 0

    private var enabled: Bool { connected && state?.enabled == true }
    /// The app's state: true on, false off, nil unknown.
    private var on: Bool? { state?.active }

    var body: some View {
        let look = Look(key: key, on: on, deafen: state?.title == MeetingText.deafen)
        RoundedRectangle(cornerRadius: DeckStyle.keyRadius, style: .continuous)
            .fill(look.fill)
            .overlay {
                RoundedRectangle(cornerRadius: DeckStyle.keyRadius, style: .continuous)
                    .strokeBorder(look.stroke ?? .clear, lineWidth: 2)
            }
            .overlay {
                if key == .leave {
                    HStack(spacing: 12) {
                        ZStack {
                            Circle().stroke(look.tint.opacity(0.25), lineWidth: 3)
                            Circle().trim(from: 0, to: progress).stroke(look.tint, lineWidth: 3)
                                .rotationEffect(.degrees(-90))
                            Image(systemName: look.symbol).font(.system(size: 18, weight: .semibold))
                        }
                        .frame(width: 40, height: 40)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(state?.title ?? MeetingText.leave).font(.title3.weight(.semibold))
                            Text("Hold").font(.footnote).opacity(0.7)
                        }
                    }
                    .foregroundStyle(look.tint)
                } else {
                    VStack(spacing: DeckStyle.isPhone ? 6 : 12) {
                        Image(systemName: look.symbol)
                            .font(.system(size: DeckStyle.isPhone ? 34 : 52, weight: .semibold))
                            .foregroundStyle(look.tint)
                        Text(look.title(state?.title)).font(DeckStyle.isPhone ? .headline : .title3.weight(.semibold))
                            .foregroundStyle(look.titleColor)
                            .multilineTextAlignment(.center)
                        if let note = look.note(state?.badge) {
                            Text(note).font(.footnote).foregroundStyle(DeckStyle.secondaryText)
                        }
                    }
                    .padding(8)
                }
            }
            .opacity(enabled ? 1 : 0.45)
            .brightness(isDown ? -0.12 : 0)
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 0)
                .onChanged { g in
                    guard !swiped else { return }
                    began()
                    // Past the slop it is a page swipe, not a press: the key lets go and sends
                    // nothing for this touch, like the deck's keys (StackTouch.slop, protocol.md 7.3).
                    let t = g.translation
                    if isDown, Double((t.width * t.width + t.height * t.height).squareRoot()) > StackTouch.slop {
                        swiped = true
                        cancel()
                    }
                }
                .onEnded { _ in
                    if swiped { swiped = false } else { ended() }
                })
            .onDisappear { cancel() }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(look.accessibility(state?.title, badge: state?.badge))
            .accessibilityAddTraits(enabled ? .isButton : [])
            .accessibilityAction { if enabled { tap() } }
    }

    private func tap() {
        send(.down)
        send(.up)
    }

    private func began() {
        guard enabled, !isDown else { return }
        isDown = true
        holdTask?.cancel()
        switch key {
        case .leave:
            withAnimation(.linear(duration: MeetingView.leaveHold)) { progress = 1 }
            holdTask = Task { @MainActor in
                try? await Task.sleep(nanoseconds: UInt64(MeetingView.leaveHold * 1_000_000_000))
                guard !Task.isCancelled, isDown else { return }
                tap()
            }
        default:
            break
        }
    }

    private func ended() {
        guard isDown else { return }
        holdTask?.cancel()
        holdTask = nil
        isDown = false
        switch key {
        case .leave:
            withAnimation(.easeOut(duration: 0.15)) { progress = 0 }
        default:
            tap()
        }
    }

    private func cancel() {
        holdTask?.cancel()
        holdTask = nil
        isDown = false
        progress = 0

    }
}

/// Colours and words of a meeting key from the app's state.
private struct Look {
    let key: MeetingKey
    let on: Bool?

    /// Discord: the host titles the `hand` key "Deafen"; `on` is then "deafened".
    var deafen = false

    /// Mic or camera off, or Discord deafened: red, so a muted mic is seen from across the desk.
    private var off: Bool { (key == .mic || key == .camera) && on == false || deafen && on == true }

    var symbol: String {
        switch key {
        case .mic: return on == false ? "mic.slash.fill" : "mic.fill"
        case .camera: return on == false ? "video.slash.fill" : "video.fill"
        case .hand where deafen: return on == true ? "speaker.slash.fill" : "headphones"
        case .hand: return "hand.raised.fill"
        case .share: return "rectangle.on.rectangle.slash"
        case .leave: return "phone.down.fill"
        }
    }

    var tint: Color {
        switch key {
        case .leave: return DeckStyle.danger
        case .hand where !deafen: return .yellow
        case .share: return on == true ? DeckStyle.accent : DeckStyle.secondaryText
        default: return off ? DeckStyle.danger : DeckStyle.text
        }
    }

    var fill: Color {
        if key == .leave { return DeckStyle.danger.opacity(0.18) }
        if off { return DeckStyle.danger.opacity(0.16) }
        if key == .hand && !deafen && on == true { return Color.yellow.opacity(0.18) }
        return on == true ? DeckStyle.well : DeckStyle.surface
    }

    var stroke: Color? {
        if off { return DeckStyle.danger.opacity(0.6) }
        if key == .hand && !deafen && on == true { return Color.yellow.opacity(0.6) }
        return nil
    }

    var titleColor: Color { off ? DeckStyle.danger : DeckStyle.text }

    func title(_ host: String?) -> String {
        switch key {
        case .mic: return on.map { $0 ? "Mic On" : "Muted" } ?? MeetingText.mic
        case .camera: return on.map { $0 ? "Camera On" : "Camera Off" } ?? MeetingText.camera
        case .hand where deafen: return on.map { $0 ? "Deafened" : "Sound On" } ?? MeetingText.deafen
        case .hand: return on == true ? "Lower Hand" : "Raise Hand"
        case .share: return on == true ? "Stop Sharing" : "Not Sharing"
        case .leave: return host ?? MeetingText.leave
        }
    }

    /// The host's badge ("Unknown", "Permission needed").
    func note(_ badge: String?) -> String? {
        badge == MeetingText.noCall ? nil : badge
    }

    func accessibility(_ host: String?, badge: String?) -> String {
        [title(host), badge].compactMap { $0 }.joined(separator: ", ")
    }
}
