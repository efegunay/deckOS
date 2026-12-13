import DeckCore
import SwiftUI

/// Where each Now Playing button is, so a stacked card can route a classified tap to it.
struct MediaPartFramesKey: PreferenceKey {
    static let defaultValue: [MediaPart: Anchor<CGRect>] = [:]
    static func reduce(value: inout [MediaPart: Anchor<CGRect>], nextValue: () -> [MediaPart: Anchor<CGRect>]) {
        value.merge(nextValue()) { $1 }
    }
}

/// A smart stack (protocol.md 7.6 "Stack"), like the iPadOS Smart Stack: one tile at a time,
/// vertical dots on the right edge, a vertical swipe shows the next or previous tile.
///
/// The tile itself takes no touches here. One gesture classifies each touch (`StackTouch`) so
/// a swipe never reaches the Mac: a tap sends `down` + `up`, a hold sends `down` after 0.3 s
/// and `up` on lift, both with the touch's start time; a swipe sends nothing (vertical turns the
/// stack, horizontal asks for a page like the deck's own swipe). A tap on a Now Playing button
/// goes to that button (`part`); a tap or a released hold on a session row with `info` opens its
/// detail on the iPad, never a swipe (`TileRow.info`).
struct SmartStackView<Content: View>: View {
    let stack: SmartStack
    /// Whether a press on the whole tile goes out: a key or plain tile that may run. Cards
    /// (Now Playing, clock, calendar, weather) take no body press, as outside a stack.
    let pressable: (String) -> Bool
    /// Whether the tile's card buttons work (Now Playing: connected and controls allowed).
    let partsEnabled: (String) -> Bool
    /// A classified tap on a session row with `info` (protocol.md 7.6); nothing goes to the Mac.
    let onRowInfo: (TileRow) -> Void
    @ViewBuilder let content: (String) -> Content
    @ObservedObject var controller: RemoteController
    let key: SmartStacks.StackKey

    @State private var touch: StackTouch?
    /// The tile and the button or session row (if any) the current touch began on.
    @State private var target: (id: String, part: MediaPart?, row: TileRow?)?
    /// The touch on `target.row` was classified as a tap or hold; it opens on release.
    @State private var rowDown = false
    /// The tile whose `down` was sent and still needs `up`.
    @State private var held: String?
    @State private var holdTimer: Task<Void, Never>?
    @State private var partFrames: [MediaPart: CGRect] = [:]
    @State private var rowFrames: [Int: InfoRowFrame] = [:]
    @State private var translation = CGSize.zero
    /// Where the current touch began, to tell a new touch from one SwiftUI dropped without `onEnded`.
    @State private var startLocation: CGPoint?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private static var uptime: Double { ProcessInfo.processInfo.systemUptime }

    var body: some View {
        ZStack(alignment: .trailing) {
            ZStack {
                content(stack.front)
                    .id(stack.front)
                    .transition(reduceMotion ? .opacity
                                : .asymmetric(insertion: .move(edge: .bottom).combined(with: .opacity),
                                              removal: .opacity))
            }
            .clipShape(RoundedRectangle(cornerRadius: DeckStyle.keyRadius, style: .continuous))
            .allowsHitTesting(false)
            .overlayPreferenceValue(MediaPartFramesKey.self) { anchors in
                GeometryReader { geo in
                    Color.clear
                        .onAppear { partFrames = anchors.mapValues { geo[$0] } }
                        .onChange(of: anchors.mapValues { geo[$0] }) { _, new in partFrames = new }
                }
            }
            .overlayPreferenceValue(InfoRowFramesKey.self) { anchors in
                GeometryReader { geo in
                    let frames = anchors.mapValues { InfoRowFrame(frame: geo[$0.bounds], row: $0.row) }
                    Color.clear
                        .onAppear { rowFrames = frames }
                        .onChange(of: frames) { _, new in rowFrames = new }
                }
            }
            dots.padding(.trailing, 6)
        }
        .animation(.easeInOut(duration: 0.25), value: stack.front)
        .contentShape(Rectangle())
        .gesture(classifier)
        .onDisappear { finish(cancel: true) }
        .accessibilityElement(children: .contain)
        .accessibilityAction(named: "Next tile") { controller.turnStack(key, 1) }
        .accessibilityAction(named: "Previous tile") { controller.turnStack(key, -1) }
        .accessibilityAction {
            // VoiceOver double-tap: a full press on the tile in front.
            guard pressable(stack.front) else { return }
            let now = Self.uptime
            controller.stackPress(key, stack.front, .down, t: now)
            controller.stackPress(key, stack.front, .up, t: now)
        }
    }

    private var dots: some View {
        VStack(spacing: 5) {
            ForEach(Array(stack.members.enumerated()), id: \.offset) { i, _ in
                Circle()
                    .fill(.white.opacity(i == stack.index ? 0.95 : 0.35))
                    .frame(width: 5, height: 5)
            }
        }
        .padding(.vertical, 6)
        .padding(.horizontal, 3)
        .background(.black.opacity(0.25), in: Capsule())
        .accessibilityHidden(true)
    }

    private var classifier: some Gesture {
        DragGesture(minimumDistance: 0, coordinateSpace: .local)
            .onChanged { g in
                let now = Self.uptime
                if touch != nil, startLocation != g.startLocation {
                    // The last touch was cancelled by the system without `onEnded`: close it first.
                    finish(cancel: true)
                }
                if touch == nil {
                    begin(at: g.startLocation, now: now)
                } else {
                    apply(touch!.move(dx: g.translation.width, dy: g.translation.height, now: now))
                }
            }
            .onEnded { g in
                guard touch != nil else { return }
                translation = g.translation
                apply(touch!.end(dx: g.translation.width, dy: g.translation.height, now: Self.uptime))
                finish(cancel: false)
            }
    }

    private func begin(at point: CGPoint, now: Double) {
        touch = StackTouch(start: now)
        startLocation = point
        let part = partFrames.first { $0.value.insetBy(dx: -6, dy: -6).contains(point) }?.key
        // A tile with an action takes its press instead; the host sends `info` only without one.
        let row = part == nil && !pressable(stack.front)
            ? rowFrames.values.first(where: { $0.frame.contains(point) })?.row : nil
        target = (stack.front, part, row)
        rowDown = false
        controller.stackTouch(true)
        holdTimer?.cancel()
        holdTimer = Task { @MainActor in
            try? await Task.sleep(nanoseconds: UInt64(StackTouch.holdDelay * 1_000_000_000))
            guard !Task.isCancelled, touch != nil else { return }
            apply(touch!.tick(now: Self.uptime))
        }
    }

    private func apply(_ outputs: [StackTouch.Output]) {
        for output in outputs {
            switch output {
            case .down(let t):
                guard let target, target.id == stack.front else { continue }
                if let part = target.part {
                    // A card button is one `down` with its `part`; no `up` follows (protocol.md 6.1).
                    if partsEnabled(target.id) { controller.stackPart(key, target.id, part, t: t) }
                } else if target.row != nil {
                    // Not a swipe: the detail opens when the finger lifts (7.6 `TileRow.info`).
                    rowDown = true
                } else if pressable(target.id) {
                    controller.stackPress(key, target.id, .down, t: t)
                    held = target.id
                }
            case .up:
                if rowDown, let target, target.id == stack.front, let row = target.row {
                    rowDown = false
                    onRowInfo(row)
                }
                if let id = held {
                    controller.stackPress(key, id, .up, t: Self.uptime)
                    held = nil
                }
            case .swipe(let direction):
                // Small swipes do nothing: like the deck, a page needs a clear sideways swipe.
                let dx = abs(translation.width), dy = abs(translation.height)
                if direction == .left || direction == .right {
                    guard dx > 60, dx > 2 * dy else { continue }
                } else {
                    guard dy > 24 else { continue }
                }
                switch direction {
                case .up: controller.turnStack(key, 1)
                case .down: controller.turnStack(key, -1)
                case .left: controller.requestPage(PageRequestBody(direction: .next))
                case .right: controller.requestPage(PageRequestBody(direction: .previous))
                }
            }
        }
    }

    /// Touch over (or the stack left the screen): a held tile gets `cancel` if it was not
    /// released normally (6.4, K7).
    private func finish(cancel: Bool) {
        holdTimer?.cancel()
        holdTimer = nil
        if cancel, let id = held { controller.press(id, .cancel) }
        held = nil
        rowDown = false
        touch = nil
        target = nil
        startLocation = nil
        controller.stackTouch(false)
    }
}
