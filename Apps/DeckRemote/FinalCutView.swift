import DeckCore
import SwiftUI

/// Final Cut Pro's jog and edit controls. The iPad sends the same fixed key IDs as a grid (K1).
struct FinalCutView: View {
    @ObservedObject var controller: RemoteController
    let view: RemoteViewState

    static func isFinalCut(_ page: PageLayout) -> Bool {
        page.controls.contains { $0.controlID == DynamicSlot.finalCut(.play).controlID }
    }

    private func state(_ key: FinalCutKey) -> ControlState? {
        view.states[DynamicSlot.finalCut(key).controlID]
    }

    private func enabled(_ key: FinalCutKey) -> Bool {
        controller.connected && state(key)?.enabled == true
    }

    private var transportKeys: [FinalCutKey] { [.previousEdit, .nextEdit, .reverse, .play, .forward] }

    var body: some View {
        GeometryReader { geometry in
            let narrow = geometry.size.width < 600
            let tight = geometry.size.height < 340
            let gap: CGFloat = tight ? 8 : 12
            VStack(spacing: gap) {
                if let badge = state(.play)?.badge {
                    Text(badge).font(.footnote).foregroundStyle(DeckStyle.secondaryText)
                }
                if narrow, !tight {
                    jog(size: min(170, geometry.size.width * 0.52))
                    HStack(spacing: gap) { editKeys; markerKeys }
                } else {
                    HStack(spacing: gap) {
                        editKeys
                        jog(size: max(55, min(215, geometry.size.width * 0.23, geometry.size.height - 155)))
                        markerKeys
                    }
                    .frame(maxHeight: .infinity)
                }
                transport
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .opacity(enabled(.play) ? 1 : 0.5)
        }
        .dynamicTypeSize(...DynamicTypeSize.xLarge)
    }

    private var editKeys: some View {
        VStack(spacing: 8) {
            HStack(spacing: 8) { tile(.blade); tile(.undo) }
            HStack(spacing: 8) { tile(.setIn); tile(.setOut) }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var markerKeys: some View {
        VStack(spacing: 8) {
            HStack(spacing: 8) { tile(.marker); tile(.loop) }
            HStack(spacing: 8) { tile(.previousMarker); tile(.nextMarker) }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func tile(_ key: FinalCutKey) -> some View {
        Button { tap(key) } label: {
            VStack(spacing: 6) {
                Image(systemName: symbol(key)).font(.title2.weight(.medium))
                Text(key.title).font(.subheadline.weight(.semibold))
                    .lineLimit(2).minimumScaleFactor(0.75).multilineTextAlignment(.center)
            }
            .padding(3)
            .frame(maxWidth: .infinity, minHeight: 44, maxHeight: .infinity)
            .background(DeckStyle.surface, in: RoundedRectangle(cornerRadius: DeckStyle.keyRadius))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(!enabled(key))
    }

    private func jog(size: CGFloat) -> some View {
        FinalCutJogView(size: size, enabled: enabled(.nextFrame), tap: tap) { dragging in
            controller.pageSwipeBlocked = dragging
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(DeckStyle.surface, in: RoundedRectangle(cornerRadius: DeckStyle.keyRadius))
    }

    private var transport: some View {
        HStack(spacing: 8) {
            ForEach(transportKeys, id: \.self) { key in
                FLRoundKey(symbol: symbol(key), label: key.title, fill: key == .play ? DeckStyle.accent : nil) {
                    tap(key)
                }
                .disabled(!enabled(key))
            }
        }
        .padding(.vertical, 7)
        .frame(maxWidth: .infinity)
        .background(DeckStyle.surface, in: RoundedRectangle(cornerRadius: DeckStyle.keyRadius))
    }

    private func tap(_ key: FinalCutKey) {
        guard enabled(key) else { return }
        let id = DynamicSlot.finalCut(key).controlID
        controller.press(id, .down)
        controller.press(id, .up)
    }

    private func symbol(_ key: FinalCutKey) -> String {
        switch key {
        case .blade: "scissors"
        case .undo: "arrow.uturn.backward"
        case .setIn: "arrow.right.to.line"
        case .setOut: "arrow.left.to.line"
        case .marker: "bookmark"
        case .loop: "repeat"
        case .previousMarker: "chevron.left.2"
        case .nextMarker: "chevron.right.2"
        case .previousEdit: "backward.end.fill"
        case .nextEdit: "forward.end.fill"
        case .reverse: "backward.fill"
        case .play: "playpause.fill"
        case .forward: "forward.fill"
        default: "arrow.left.and.right"
        }
    }
}

private struct FinalCutJogView: View {
    let size: CGFloat
    let enabled: Bool
    let tap: (FinalCutKey) -> Void
    let onDrag: (Bool) -> Void

    @State private var turn = 0.0
    @State private var coarse = false
    @State private var motion: FinalCutJog?
    @GestureState private var dragging = false

    var body: some View {
        VStack(spacing: 6) {
            Text("Jog").font(.subheadline.weight(.semibold))
            ZStack {
                Circle().fill(DeckStyle.well)
                // Twenty-four detents make angular movement visible without a position readout.
                ForEach(0..<24, id: \.self) { i in
                    Capsule()
                        .fill(DeckStyle.secondaryText.opacity(0.6))
                        .frame(width: 1, height: size * 0.035)
                        .offset(y: -size * 0.44)
                        .rotationEffect(.degrees(Double(i) * 15))
                }
                Circle().fill(DeckStyle.surface).padding(size * 0.14)
                Capsule().fill(DeckStyle.accent)
                    .frame(width: 3, height: size * 0.065)
                    .offset(y: -size * 0.31)
                    .rotationEffect(.degrees(turn))
                Image(systemName: "arrow.left.and.right")
                    .font(.body.weight(.medium))
                    .foregroundStyle(DeckStyle.secondaryText)
            }
            .frame(width: size, height: size)
            .contentShape(Circle())
            .highPriorityGesture(jogGesture, including: enabled ? .all : .none)
            .accessibilityHidden(true)
            HStack(spacing: 2) {
                frameKey("−1", .previousFrame)
                Text(coarse ? "10 frames" : "1 frame")
                    .font(.caption).monospacedDigit().foregroundStyle(DeckStyle.secondaryText)
                    .lineLimit(1).minimumScaleFactor(0.7)
                frameKey("+1", .nextFrame)
            }
        }
        .padding(.vertical, 4)
        .onChange(of: dragging) { _, value in
            onDrag(value)
            if !value { motion = nil }
        }
        .onDisappear { onDrag(false) }
    }

    private func frameKey(_ title: String, _ key: FinalCutKey) -> some View {
        Button {
            coarse = false
            tap(key)
        } label: {
            Text(title).font(.caption.weight(.semibold))
                .frame(minWidth: 44, minHeight: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(!enabled)
        .accessibilityLabel(key.title)
    }

    private var jogGesture: some Gesture {
        DragGesture(minimumDistance: 0)
            .updating($dragging) { _, state, _ in state = true }
            .onChanged { value in
                let dx = value.location.x - size / 2
                let dy = value.location.y - size / 2
                guard hypot(dx, dy) >= size * 0.2 else { motion = nil; return }
                let angle = atan2(Double(dy), Double(dx))
                let now = value.time.timeIntervalSinceReferenceDate
                guard var sample = motion else {
                    motion = FinalCutJog(angle: angle, now: now)
                    return
                }
                if let key = sample.move(angle: angle, now: now) {
                    coarse = key == .backTen || key == .forwardTen
                    turn += key == .backTen || key == .previousFrame ? -6 : 6
                    tap(key)
                }
                motion = sample
            }
    }
}
