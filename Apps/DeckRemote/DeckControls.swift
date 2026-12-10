import DeckCore
import SwiftUI
import UIKit

/// The "Stüdyo" look: dark deck, raised keys, one amber accent. Display only: the remote still
/// never knows what a control does (security.md K1).
enum DeckStyle {
    static let background = Color(red: 0.051, green: 0.055, blue: 0.063)      // #0D0E10
    static let surface = Color(red: 0.090, green: 0.098, blue: 0.110)         // #17191C
    static let keyTop = Color(red: 0.125, green: 0.133, blue: 0.149)          // #202226
    static let keyEdge = Color(red: 0.173, green: 0.184, blue: 0.204)         // #2C2F34
    static let well = Color(red: 0.043, green: 0.047, blue: 0.055)            // #0B0C0E
    static let text = Color(red: 0.949, green: 0.949, blue: 0.953)            // #F2F2F3
    static let secondaryText = Color(red: 0.541, green: 0.553, blue: 0.576)   // #8A8D93
    static let accent = Color(red: 0.961, green: 0.647, blue: 0.141)          // #F5A524
    static let ok = Color(red: 0.239, green: 0.839, blue: 0.549)              // #3DD68C
    static let warn = Color(red: 0.961, green: 0.769, blue: 0.420)            // #F5C46B
    static let badgeFill = Color(red: 0.231, green: 0.165, blue: 0.043)       // #3B2A0B
    static let danger = Color(red: 0.898, green: 0.369, blue: 0.369)
    static let keyRadius: CGFloat = 22
}

/// The body of a key, fader or rotary: a raised rounded slab. Pressed keys sink a little and
/// get an amber ring.
struct KeySlab: View {
    var pressed = false
    var enabled = true

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: DeckStyle.keyRadius, style: .continuous)
        shape
            .fill(LinearGradient(colors: [DeckStyle.keyTop, DeckStyle.surface], startPoint: .top, endPoint: .bottom))
            .overlay(shape.strokeBorder(DeckStyle.keyEdge.opacity(enabled ? 1 : 0.4), lineWidth: 1))
            .overlay(shape.strokeBorder(DeckStyle.accent, lineWidth: pressed ? 2 : 0))
            .shadow(color: pressed ? DeckStyle.accent.opacity(0.35) : .black.opacity(enabled ? 0.5 : 0.2),
                    radius: pressed ? 12 : 7, y: pressed ? 0 : 5)
            .opacity(enabled || pressed ? 1 : 0.55)
    }
}

/// A host badge such as "İzin gerekli", as a small pill.
struct BadgePill: View {
    let text: String

    var body: some View {
        Text(text)
            .font(.system(size: 11, weight: .semibold))
            .foregroundStyle(DeckStyle.warn)
            .padding(.horizontal, 8)
            .padding(.vertical, 3)
            .background(Capsule().fill(DeckStyle.badgeFill))
            .lineLimit(1)
    }
}

/// How a key title is drawn. Page keys are written "Medya ›" and "‹ Geri" in config.md; the
/// arrow becomes a chevron so they read as navigation. Only the text is looked at.
struct KeyTitle: Equatable {
    enum Arrow { case forward, back }
    var text: String
    var arrow: Arrow?

    init(_ raw: String) {
        let trimmed = raw.trimmingCharacters(in: .whitespaces)
        if trimmed.hasSuffix("›") {
            text = String(trimmed.dropLast()).trimmingCharacters(in: .whitespaces)
            arrow = .forward
        } else if trimmed.hasPrefix("‹") {
            text = String(trimmed.dropFirst()).trimmingCharacters(in: .whitespaces)
            arrow = .back
        } else {
            text = trimmed
            arrow = nil
        }
    }
}

/// One key. Sends `down` on touch and `up` on release. A disabled key (no connection,
/// unsupported action, missing Mac permission) is dimmed; the host's badge is a pill in the corner.
struct KeyView: View {
    let title: String
    let badge: String?
    /// The app icon the host sent for this key (protocol.md 7.4), drawn in full colour.
    let icon: UIImage?
    let enabled: Bool
    let onDown: () -> Void
    let onUp: () -> Void
    /// The key left the screen while held (page change): `cancel`, so nothing stays pressed (K7).
    let onCancel: () -> Void
    @State private var isDown = false

    var body: some View {
        let t = KeyTitle(title)
        GeometryReader { geo in
            let big = min(geo.size.width, geo.size.height) > 150
            ZStack {
                KeySlab(pressed: isDown, enabled: enabled)
                VStack(spacing: big ? 12 : 8) {
                    if let icon {
                        Image(uiImage: icon)
                            .resizable()
                            .interpolation(.high)
                            .scaledToFit()
                            .frame(width: big ? 76 : 52, height: big ? 76 : 52)
                            .shadow(color: .black.opacity(0.35), radius: 4, y: 2)
                    } else if let arrow = t.arrow {
                        Image(systemName: arrow == .forward ? "chevron.right" : "chevron.left")
                            .font(.system(size: big ? 34 : 24, weight: .semibold))
                            .foregroundStyle(isDown ? DeckStyle.accent : DeckStyle.secondaryText)
                    }
                    if !t.text.isEmpty {
                        Text(t.text)
                            .font(.system(size: icon == nil ? (big ? 19 : 15) : (big ? 15 : 13),
                                          weight: .semibold))
                            .foregroundStyle(isDown ? DeckStyle.accent : DeckStyle.text)
                            .multilineTextAlignment(.center)
                            .lineLimit(icon == nil ? 3 : 2)
                            .minimumScaleFactor(0.7)
                    }
                }
                .padding(12)
                .opacity(enabled ? 1 : 0.5)
                if let badge {
                    BadgePill(text: badge)
                        .padding(10)
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing)
                }
            }
        }
        .scaleEffect(isDown ? 0.97 : 1)
        .animation(.easeOut(duration: 0.08), value: isDown)
        .sensoryFeedback(.impact(weight: .medium), trigger: isDown) { _, new in new }
        .contentShape(Rectangle())
        .gesture(
            DragGesture(minimumDistance: 0)
                .onChanged { _ in
                    guard enabled, !isDown else { return }
                    isDown = true
                    onDown()
                }
                .onEnded { _ in
                    guard isDown else { return }
                    isDown = false
                    onUp()
                }
        )
        .allowsHitTesting(enabled || isDown)
        .onDisappear {
            guard isDown else { return }
            isDown = false
            onCancel()
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(accessibilityTitle(t) + (badge.map { ", \($0)" } ?? ""))
        .accessibilityAddTraits(.isButton)
    }
}

private func accessibilityTitle(_ t: KeyTitle) -> String {
    switch t.arrow {
    case .forward: return t.text.isEmpty ? "İleri" : "\(t.text), sayfa"
    case .back: return t.text.isEmpty ? "Geri" : "\(t.text), geri"
    case nil: return t.text
    }
}

/// A vertical fader (protocol.md 6.2). Dragging anywhere on it sends `begin`, `change` (throttled
/// by the controller) and `end` with absolute values 0...1. While the finger is down it shows its
/// own value, so the host's echo does not make it jump; afterwards it follows the host's value.
struct FaderView: View {
    let title: String
    let badge: String?
    /// The app's icon on the audio page (protocol.md 7.4), next to the name.
    let icon: UIImage?
    let value: Double?
    let enabled: Bool
    let onChange: (FaderPhase, Double) -> Void
    @State private var dragValue: Double?
    /// The track's frame in the fader's own space: the drag maps its height to 0...1.
    @State private var track: CGRect = .zero

    var body: some View {
        let shown = dragValue ?? value ?? 0
        let hasValue = value != nil || dragValue != nil
        ZStack {
            KeySlab(pressed: dragValue != nil, enabled: enabled)
            VStack(alignment: .leading, spacing: 6) {
                HStack(alignment: .center, spacing: 8) {
                    if let icon {
                        Image(uiImage: icon)
                            .resizable()
                            .interpolation(.high)
                            .scaledToFit()
                            .frame(width: 26, height: 26)
                    }
                    Text(title)
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(DeckStyle.text)
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                    Spacer(minLength: 4)
                    if hasValue {
                        Text("\(Int((shown * 100).rounded()))%")
                            .font(.system(size: 20, weight: .bold))
                            .monospacedDigit()
                            .foregroundStyle(enabled ? DeckStyle.accent : DeckStyle.secondaryText)
                    }
                }
                if let badge { BadgePill(text: badge) }
                GeometryReader { geo in
                    let h = geo.size.height
                    let frame = geo.frame(in: .named(Self.space))
                    ZStack(alignment: .bottom) {
                        RoundedRectangle(cornerRadius: 12, style: .continuous).fill(DeckStyle.well)
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .fill(DeckStyle.accent.opacity(enabled ? 0.9 : 0.3))
                            .frame(height: h * shown)
                        // The cap: where the fader sits.
                        Capsule()
                            .fill(DeckStyle.text)
                            .frame(height: 6)
                            .padding(.horizontal, -4)
                            .offset(y: -(h * shown - 3))
                            .shadow(color: .black.opacity(0.6), radius: 2, y: 1)
                            .opacity(hasValue ? 1 : 0)
                    }
                    .onAppear { track = frame }
                    .onChange(of: frame) { _, f in track = f }
                }
            }
            .padding(14)
            .opacity(enabled ? 1 : 0.5)
        }
        // The track measures itself in the card's space; the drag below uses the same (local) space.
        .coordinateSpace(.named(Self.space))
        .contentShape(Rectangle())
        // The whole card takes the drag; the finger's height on the track is the value.
        .gesture(
            DragGesture(minimumDistance: 0, coordinateSpace: .local)
                .onChanged { g in
                    guard enabled || dragValue != nil else { return }
                    let v = level(g.location.y)
                    if dragValue == nil {
                        dragValue = v
                        onChange(.begin, v)
                    } else {
                        dragValue = v
                        onChange(.change, v)
                    }
                }
                .onEnded { g in
                    guard dragValue != nil else { return }
                    let v = level(g.location.y)
                    dragValue = nil
                    onChange(.end, v)
                }
        )
        .sensoryFeedback(.selection, trigger: dragValue == nil)
        .allowsHitTesting(enabled || dragValue != nil)
        .onDisappear {
            // Left the screen mid-drag (page change): finish with the last value (6.2, 6.4).
            guard let v = dragValue else { return }
            dragValue = nil
            onChange(.end, v)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(title)
        .accessibilityValue(hasValue ? "\(Int((shown * 100).rounded()))%" : "")
    }

    private static let space = "fader"

    private func level(_ y: CGFloat) -> Double {
        guard track.height > 0 else { return 0 }
        return min(1, max(0, Double(1 - (y - track.minY) / track.height)))
    }
}

/// A rotary knob (protocol.md 6.3): a vertical or horizontal drag turns it, one step every
/// 8 points; the host decides what a step changes. Up and right turn up.
struct RotaryView: View {
    let title: String
    let badge: String?
    let value: Double?
    let enabled: Bool
    let onTurn: (Int) -> Void
    @State private var sentSteps = 0
    @State private var turning = false

    private static let pointsPerStep: CGFloat = 8
    /// The arc covers 270 degrees, open at the bottom.
    private static let sweep = 0.75

    var body: some View {
        GeometryReader { geo in
            let dial = min(geo.size.width, geo.size.height) * 0.5
            ZStack {
                KeySlab(pressed: turning, enabled: enabled)
                VStack(spacing: 10) {
                    ZStack {
                        ZStack {
                            Circle()
                                .trim(from: 0, to: Self.sweep)
                                .stroke(DeckStyle.well, style: StrokeStyle(lineWidth: 8, lineCap: .round))
                            Circle()
                                .trim(from: 0, to: Self.sweep * (value ?? 0))
                                .stroke(DeckStyle.accent, style: StrokeStyle(lineWidth: 8, lineCap: .round))
                        }
                        .rotationEffect(.degrees(135))
                        if let value {
                            Text("\(Int((value * 100).rounded()))")
                                .font(.system(size: 18, weight: .bold))
                                .monospacedDigit()
                                .foregroundStyle(DeckStyle.text)
                        } else {
                            Image(systemName: "arrow.up.and.down")
                                .font(.system(size: 18, weight: .semibold))
                                .foregroundStyle(DeckStyle.secondaryText)
                        }
                    }
                    .frame(width: dial, height: dial)
                    Text(title)
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(DeckStyle.text)
                        .lineLimit(2)
                        .multilineTextAlignment(.center)
                        .minimumScaleFactor(0.7)
                    if let badge { BadgePill(text: badge) }
                }
                .padding(12)
                .opacity(enabled ? 1 : 0.5)
            }
        }
        .contentShape(Rectangle())
        .gesture(
            DragGesture(minimumDistance: 4)
                .onChanged { g in
                    guard enabled else { return }
                    turning = true
                    let distance = g.translation.width - g.translation.height
                    let steps = Int((distance / Self.pointsPerStep).rounded(.towardZero))
                    let delta = steps - sentSteps
                    if delta != 0 {
                        sentSteps = steps
                        onTurn(delta)
                    }
                }
                .onEnded { _ in
                    sentSteps = 0
                    turning = false
                }
        )
        .sensoryFeedback(.selection, trigger: sentSteps) { _, new in new != 0 }
        .allowsHitTesting(enabled)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(title)
        .accessibilityValue(value.map { "\(Int(($0 * 100).rounded()))%" } ?? "")
    }
}
