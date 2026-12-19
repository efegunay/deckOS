import DeckCore
import SwiftUI
import UIKit

/// The iPadOS look (Apple HIG), dark by default, light on request: the system background,
/// widget surfaces without borders or glows, system colours, SF Pro text styles that follow
/// Dynamic Type. Display only: the remote still never knows what a control does (security.md K1).
enum DeckStyle {
    /// Widget surface: #1C1C1E in dark mode, white in light mode so it stands off the pale
    /// wallpaper like a widget.
    static let surface = Color(uiColor: .secondarySystemGroupedBackground)
    /// Laid over a surface while it is pressed.
    static let pressedOverlay = Color(uiColor: .systemFill)
    /// Empty part of a meter, ring or track.
    static let well = Color(uiColor: .tertiarySystemFill)
    /// Recessed fader groove, darker than a card surface.
    static let groove = Color(uiColor: .systemGroupedBackground)
    static let separator = Color(uiColor: .separator)
    static let text = Color.primary
    static let secondaryText = Color.secondary
    static let accent = Color.accentColor
    static let ok = Color.green
    static let warn = Color.orange
    static let danger = Color.red
    /// A status with no colour of its own (idle, unknown).
    static let neutral = Color(uiColor: .systemGray)
    /// The fill of a control that is off or cannot be used (fader cap, muted strip).
    static let offFill = Color(uiColor: .systemGray3)
    /// Smaller on the iPhone, where keys are about half as wide as on the iPad.
    static let keyRadius: CGFloat = isPhone ? 18 : 24
    /// Gap between keys: tighter on the iPhone's smaller screen.
    static let keySpacing: CGFloat = isPhone ? 12 : 20
    /// Running on an iPhone (portrait reflow, tighter margins; protocol.md 7.1 "Compact remotes").
    static let isPhone = UIDevice.current.userInterfaceIdiom == .phone
}

/// The Claude or Codex theme of the page being drawn (protocol.md 7.6 "Page themes"), nil on
/// every other page. Set by `DeckGrid` from the shown page's ID; only colours and fonts change.
extension EnvironmentValues {
    @Entry var pageTheme: PageTheme? = nil
}

extension Double {
    /// 0.42 as "42%", rounded to a whole percent.
    var percentText: String { "\(Int((self * 100).rounded()))%" }
}

/// A tile the host marks with an AI's theme (`ControlState.theme`, protocol.md 7.6 "Page themes"),
/// e.g. the Claude rings on Home, is drawn in that AI's colours on any page; otherwise the page's.
struct StateTheme: ViewModifier {
    let raw: String?
    @Environment(\.pageTheme) private var page

    func body(content: Content) -> some View {
        content.environment(\.pageTheme, raw.flatMap(PageTheme.init(rawValue:)) ?? page)
    }
}

extension Color {
    /// A 0xRRGGBB colour from a `ThemePalette`.
    init(rgb: UInt32) {
        self.init(red: Double((rgb >> 16) & 0xFF) / 255, green: Double((rgb >> 8) & 0xFF) / 255,
                  blue: Double(rgb & 0xFF) / 255)
    }
}

extension TileTint {
    var color: Color {
        switch self {
        case .green: return DeckStyle.ok
        case .blue: return .blue
        case .orange: return DeckStyle.warn
        case .pink: return .pink
        case .purple: return .purple
        }
    }
}

extension PageTheme {
    func palette(_ scheme: ColorScheme) -> ThemePalette { palette(dark: scheme == .dark) }

    /// Serif on the Claude page, monospaced on the Codex page, rounded on Antigravity: the page
    /// title and a tile's large value only.
    var fontDesign: Font.Design {
        switch palette(dark: false).titleDesign {
        case .serif: return .serif
        case .monospaced: return .monospaced
        case .rounded: return .rounded
        }
    }
}

/// The deck's background: the system grouped background, black in dark mode and light grey in
/// light mode, so widgets (#1C1C1E / white) stand off it like on the Home Screen (HIG: Dark Mode,
/// Materials). No glows: an app page, not a wallpaper.
struct Wallpaper: View {
    var body: some View {
        Color(uiColor: .systemGroupedBackground)
            .ignoresSafeArea()
            .accessibilityHidden(true)
    }
}

/// The body of a tile or rotary: a widget surface, darker while pressed. No border, no glow.
struct KeySlab: View {
    var pressed = false

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: DeckStyle.keyRadius, style: .continuous)
        shape
            .fill(DeckStyle.surface)
            .overlay(shape.fill(DeckStyle.pressedOverlay).opacity(pressed ? 1 : 0))
    }
}

/// A host badge such as "Permission needed", as a small tinted tag.
struct BadgePill: View {
    let text: String

    var body: some View {
        Text(text)
            .font(.caption.weight(.semibold))
            .foregroundStyle(DeckStyle.warn)
            .padding(.horizontal, 7)
            .padding(.vertical, 2)
            .background(Capsule().fill(DeckStyle.warn.opacity(0.15)))
            .lineLimit(1)
    }
}

/// How a key title is drawn. Page keys are written "Media ›" and "‹ Back" in config.md; the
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

/// Shrinks a pressed control a little, unless Reduce Motion is on (HIG: Motion).
private struct PressEffect: ViewModifier {
    let pressed: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        content
            .scaleEffect(pressed && !reduceMotion ? 0.96 : 1)
            .animation(reduceMotion ? nil : .easeOut(duration: 0.1), value: pressed)
    }
}

extension View {
    func pressEffect(_ pressed: Bool) -> some View { modifier(PressEffect(pressed: pressed)) }
}

/// One key, drawn like an icon on the iPadOS Home Screen: no card, the host's icon large in the
/// middle (an app's own icon, or a round Control Center button for other actions), the title
/// under it and the host's badge under that. Sends `down` and `up` as `KeyPress` decides (at
/// once, or after a tap or hold for a `tap` key). A disabled key (no connection, unsupported
/// action, missing Mac permission) is dimmed.
struct KeyView: View {
    let title: String
    let badge: String?
    /// The icon the host sent for this key (protocol.md 7.4).
    let icon: UIImage?
    let enabled: Bool
    /// The host's `ControlLayout.tap` (protocol.md 6.1 "Tap").
    var tap = false
    /// `down`, with the touch's start time when it was sent late.
    let onDown: (Double?) -> Void
    let onUp: () -> Void
    /// The key left the screen while held (page change): `cancel`, so nothing stays pressed (K7).
    let onCancel: () -> Void
    /// The thing the key controls is on (protocol.md 7.6 `active`): a ring around the icon.
    var active = false
    /// iPhone size: an icon like on the iPhone Home Screen with one short line of title.
    var compact = DeckStyle.isPhone
    /// Largest icon side in compact size (bigger when the iPhone page has only a few keys).
    var maxIcon: CGFloat = 64
    @State private var isDown = false
    @Environment(\.pageTheme) private var theme
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let t = KeyTitle(title)
        // On a themed page the round button is filled with the theme's key colour (7.6 "Page themes").
        let palette = theme?.palette(scheme)
        GeometryReader { geo in
            // Room for the title (up to two lines, one on the iPhone) and the badge under the icon.
            let side = compact
                ? max(30, min(geo.size.width * 0.75, geo.size.height - (badge == nil ? 24 : 38), maxIcon))
                : max(36, min(geo.size.width * 0.5, geo.size.height - 90, 112))
            VStack(spacing: compact ? 5 : 10) {
                Spacer(minLength: 0)
                Group {
                    if let icon {
                        Image(uiImage: icon)
                            .resizable()
                            .interpolation(.high)
                            .scaledToFit()
                    } else {
                        // No icon from the host: a round button with the page arrow or an initial.
                        Circle()
                            .fill(palette.map { Color(rgb: $0.keyFill) } ?? DeckStyle.well)
                            .overlay {
                                if let arrow = t.arrow {
                                    Image(systemName: arrow == .back ? "chevron.backward" : "chevron.forward")
                                        .font(.system(size: side * 0.36, weight: .semibold))
                                } else {
                                    Text(t.text.prefix(1).uppercased())
                                        .font(.system(size: side * 0.4, weight: .semibold, design: .rounded))
                                }
                            }
                            .foregroundStyle(palette.map { Color(rgb: $0.keyText) } ?? DeckStyle.text)
                    }
                }
                .frame(width: side, height: side)
                .overlay {
                    Circle()
                        .strokeBorder(DeckStyle.ok, lineWidth: max(3, side * 0.05))
                        .padding(-max(5, side * 0.08))
                        .opacity(active ? 1 : 0)
                }
                .brightness(isDown ? -0.2 : 0)
                .shadow(color: .black.opacity(0.3), radius: 8, y: 4)
                VStack(spacing: 1) {
                    if !t.text.isEmpty {
                        // Page keys keep a small chevron after the title so they read as navigation.
                        let chevron = Text(Image(systemName: "chevron.forward"))
                            .font(.footnote.weight(.semibold))
                            .foregroundStyle(.secondary)
                        (t.arrow == .forward ? Text("\(t.text) \(chevron)") : Text(t.text))
                            .font(compact ? .caption.weight(.medium) : .headline)
                            .foregroundStyle(DeckStyle.text)
                            .multilineTextAlignment(.center)
                            .lineLimit(compact ? 1 : 2)
                            .minimumScaleFactor(0.7)
                    }
                    if let badge {
                        Text(badge)
                            .font(compact ? .caption2.weight(.medium) : .footnote.weight(.medium))
                            .foregroundStyle(active ? DeckStyle.ok : DeckStyle.warn)
                            .lineLimit(1)
                            .minimumScaleFactor(0.8)
                    }
                }
                Spacer(minLength: 0)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .opacity(enabled ? 1 : 0.4)
        }
        .pressEffect(isDown)
        .sensoryFeedback(.impact(weight: .medium), trigger: isDown) { _, new in new }
        .contentShape(Rectangle())
        .modifier(KeyPress(tap: tap, enabled: enabled, isDown: $isDown,
                           onDown: onDown, onUp: onUp, onCancel: onCancel))
        .allowsHitTesting(enabled || isDown)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(accessibilityTitle(t) + (badge.map { ", \($0)" } ?? ""))
        .accessibilityAddTraits(enabled ? .isButton : [])
        // VoiceOver double-tap: a full press, since the drag gesture above is not reachable.
        .accessibilityAction {
            guard enabled else { return }
            onDown(nil)
            onUp()
        }
    }
}

/// How a key or an action tile turns a touch into `down`/`up`/`cancel` (protocol.md 6.1).
/// Without `tap`: `down` as soon as the finger lands, `up` on lift. With `tap` (the action runs
/// once): the touch is classified first, like a stacked tile (`StackTouch`): a lift within
/// 0.3 s sends `down` + `up`, a still finger after 0.3 s sends `down` (then `up` on lift), and a
/// finger that moves first is a swipe and sends nothing, so the deck's page swipe may take it
/// (7.3). The pressed look shows at once either way. A key that leaves the screen after its
/// `down` went out gets `cancel` (6.4, K7); before that, nothing was sent and nothing is.
struct KeyPress: ViewModifier {
    let tap: Bool
    let enabled: Bool
    @Binding var isDown: Bool
    let onDown: (Double?) -> Void
    let onUp: () -> Void
    let onCancel: () -> Void
    /// Which touches reach the gesture (a tile lets its rows take their own taps).
    var mask: GestureMask = .all

    @State private var touch: StackTouch?
    @State private var startLocation: CGPoint?
    /// `down` went to the Mac for this touch.
    @State private var sent = false
    @State private var holdTimer: Task<Void, Never>?

    private static var uptime: Double { ProcessInfo.processInfo.systemUptime }

    func body(content: Content) -> some View {
        content
            .gesture(DragGesture(minimumDistance: 0, coordinateSpace: .local)
                // The mode is fixed for the whole touch: a layout that changes `tap` under the
                // finger never leaves a `down` without its `up` (K7).
                .onChanged { g in
                    if touch != nil || (tap && !isDown) { changed(g) } else { immediateDown() }
                }
                .onEnded { g in touch != nil ? ended(g) : immediateUp() }, including: mask)
            .onDisappear {
                if tap {
                    finish(cancel: true)
                } else if isDown {
                    isDown = false
                    onCancel()
                }
            }
    }

    private func immediateDown() {
        guard enabled, !isDown else { return }
        isDown = true
        onDown(nil)
    }

    private func immediateUp() {
        guard isDown else { return }
        isDown = false
        onUp()
    }

    private func changed(_ g: DragGesture.Value) {
        if touch != nil, startLocation != g.startLocation {
            // The last touch was cancelled by the system without `onEnded`: close it first.
            finish(cancel: true)
        }
        guard touch != nil else {
            guard enabled else { return }
            let now = Self.uptime
            touch = StackTouch(start: now)
            startLocation = g.startLocation
            isDown = true
            holdTimer?.cancel()
            holdTimer = Task { @MainActor in
                try? await Task.sleep(nanoseconds: UInt64(StackTouch.holdDelay * 1_000_000_000))
                guard !Task.isCancelled, touch != nil else { return }
                apply(touch!.tick(now: Self.uptime))
            }
            return
        }
        apply(touch!.move(dx: g.translation.width, dy: g.translation.height, now: Self.uptime))
        // A swipe: the key lets go of its pressed look; the page swipe decides (7.3).
        if touch?.isSwipe == true { isDown = false }
    }

    private func ended(_ g: DragGesture.Value) {
        guard touch != nil else { return }
        apply(touch!.end(dx: g.translation.width, dy: g.translation.height, now: Self.uptime))
        finish(cancel: false)
    }

    private func apply(_ outputs: [StackTouch.Output]) {
        for output in outputs {
            switch output {
            case .down(let t):
                sent = true
                onDown(t)
            case .up:
                if sent { onUp() }
                sent = false
            case .swipe:
                break
            }
        }
    }

    private func finish(cancel: Bool) {
        holdTimer?.cancel()
        holdTimer = nil
        if cancel, sent { onCancel() }
        sent = false
        touch = nil
        startLocation = nil
        isDown = false
    }
}

private func accessibilityTitle(_ t: KeyTitle) -> String {
    switch t.arrow {
    case .forward: return t.text.isEmpty ? "Forward" : "\(t.text), page"
    case .back: return t.text.isEmpty ? "Back" : "\(t.text), back"
    case nil: return t.text
    }
}

/// A fader (protocol.md 6.2). Tall: a Control Center slider, a material plate that fills white
/// from the bottom, the finger's height is the value. Wide (the iPhone, or a cell much wider than
/// tall): a row like iOS Settings, the app's icon and name, then a standard iOS slider with a
/// white knob; the finger's x on the track is the value. Either way a drag sends `begin`,
/// `change` (throttled by the controller) and `end` with absolute values 0...1. While the finger
/// is down it shows its own value, so the host's echo does not make it jump; afterwards it
/// follows the host's value.
struct FaderView: View {
    let title: String
    let badge: String?
    /// The app's icon on the audio page, or the Mac's speaker symbol (protocol.md 7.4).
    let icon: UIImage?
    let value: Double?
    let enabled: Bool
    let onChange: (FaderPhase, Double) -> Void
    /// iPhone column: always the row with the iOS slider.
    var horizontal = false
    @State private var dragValue: Double?
    /// Where the row's slider track is (in the row), for drags that start anywhere on the row.
    @State private var track = CGRect(x: 0, y: 0, width: 1, height: 1)

    private static let radius: CGFloat = 28
    private static let rowSpace = "faderRow"
    /// VoiceOver swipe up/down step.
    private static let accessibilityStep = 0.05
    private static let knob: CGFloat = 28

    var body: some View {
        let shown = dragValue ?? value ?? 0
        let hasValue = value != nil || dragValue != nil
        GeometryReader { geo in
            // Each look ends a drag in progress when it goes away (rotation, Split View), so
            // switching looks mid-drag still sends `end` (6.2, 6.4).
            if horizontal || geo.size.width > geo.size.height * 1.6 {
                row(shown: shown, hasValue: hasValue)
                    .onDisappear(perform: finishDrag)
            } else {
                plate(shown: shown, hasValue: hasValue, size: geo.size)
                    .onDisappear(perform: finishDrag)
            }
        }
        .opacity(enabled || dragValue != nil ? 1 : 0.5)
        .sensoryFeedback(.selection, trigger: dragValue == nil)
        .allowsHitTesting(enabled || dragValue != nil)
        // Left the screen mid-drag (page change): finish with the last value (6.2, 6.4).
        .onDisappear(perform: finishDrag)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(title + (badge.map { ", \($0)" } ?? ""))
        .accessibilityValue(hasValue ? shown.percentText : "")
        .accessibilityAdjustableAction { direction in
            guard enabled, let value else { return }
            let step = direction == .increment ? Self.accessibilityStep : -Self.accessibilityStep
            let v = min(1, max(0, value + step))
            onChange(.begin, v)
            onChange(.end, v)
        }
    }

    private func finishDrag() {
        guard let v = dragValue else { return }
        dragValue = nil
        onChange(.end, v)
    }

    /// The finger's position as the value: `position` maps the local touch point to 0...1.
    private func drag(_ position: @escaping (CGPoint) -> Double) -> some Gesture {
        DragGesture(minimumDistance: 0, coordinateSpace: .local)
            .onChanged { g in
                guard enabled || dragValue != nil else { return }
                let v = position(g.location)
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
                let v = position(g.location)
                dragValue = nil
                onChange(.end, v)
            }
    }

    /// Control Center's tall slider.
    private func plate(shown: Double, hasValue: Bool, size: CGSize) -> some View {
        let h = size.height
        let fill = hasValue ? h * shown : 0
        return ZStack(alignment: .bottom) {
            Rectangle().fill(.regularMaterial)
            Rectangle()
                .fill(enabled ? Color.white : DeckStyle.offFill)
                .frame(height: fill)
            labels(shown: shown, hasValue: hasValue, onFill: false)
            // The part of the labels over the fill turns black, as in Control Center.
            labels(shown: shown, hasValue: hasValue, onFill: true)
                .mask(alignment: .bottom) { Rectangle().frame(height: fill) }
        }
        .clipShape(RoundedRectangle(cornerRadius: Self.radius, style: .continuous))
        // Control Center sliders are dark in light mode too: a white fill needs a dark plate.
        .environment(\.colorScheme, .dark)
        .contentShape(Rectangle())
        // The whole card is the track: the finger's height is the value.
        .gesture(drag { level($0.y, height: h) })
    }

    /// iOS Settings row: icon, name, the standard slider, the value. A drag anywhere on the row
    /// moves the knob to the finger's x on the track, so a swipe that starts on the name is the
    /// fader's, not a page swipe.
    private func row(shown: Double, hasValue: Bool) -> some View {
        HStack(spacing: 12) {
            Group {
                if let icon {
                    Image(uiImage: icon)
                        .resizable()
                        .interpolation(.high)
                        .scaledToFit()
                } else {
                    Image(systemName: "speaker.wave.2.fill")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.white)
                        .frame(width: 32, height: 32)
                        .background(RoundedRectangle(cornerRadius: 7, style: .continuous).fill(Color.blue))
                }
            }
            .frame(width: 32, height: 32)
            .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 1) {
                Text(title)
                    .font(.body)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                if let badge {
                    Text(badge)
                        .font(.caption.weight(.medium))
                        .foregroundStyle(DeckStyle.warn)
                        .lineLimit(1)
                }
            }
            .frame(minWidth: 56, maxWidth: 120, alignment: .leading)
            GeometryReader { trackGeo in
                let w = max(trackGeo.size.width, Self.knob)
                let x = hasValue ? (w - Self.knob) * shown : 0
                ZStack(alignment: .leading) {
                    Capsule().fill(DeckStyle.well).frame(height: 4)
                    Capsule()
                        .fill(enabled ? DeckStyle.accent : DeckStyle.offFill)
                        .frame(width: hasValue ? x + Self.knob / 2 : 0, height: 4)
                    if hasValue {
                        Circle()
                            .fill(Color.white)
                            .shadow(color: .black.opacity(0.25), radius: 3, y: 1)
                            .frame(width: Self.knob, height: Self.knob)
                            .offset(x: x)
                    }
                }
                .frame(maxHeight: .infinity)
                .onAppear { track = trackGeo.frame(in: .named(Self.rowSpace)) }
                .onChange(of: trackGeo.frame(in: .named(Self.rowSpace))) { _, new in track = new }
            }
            if hasValue {
                Text(shown.percentText)
                    .font(.subheadline)
                    .monospacedDigit()
                    .foregroundStyle(DeckStyle.secondaryText)
                    .frame(minWidth: 42, alignment: .trailing)
            }
        }
        .foregroundStyle(DeckStyle.text)
        .padding(.horizontal, 14)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(RoundedRectangle(cornerRadius: DeckStyle.keyRadius, style: .continuous)
            .fill(DeckStyle.surface))
        .coordinateSpace(.named(Self.rowSpace))
        .contentShape(Rectangle())
        .gesture(drag {
            across($0.x - track.minX - Self.knob / 2, width: max(track.width, Self.knob) - Self.knob)
        })
    }

    private func labels(shown: Double, hasValue: Bool, onFill: Bool) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(alignment: .top) {
                if let icon {
                    Image(uiImage: icon)
                        .resizable()
                        .interpolation(.high)
                        .scaledToFit()
                        .frame(width: 36, height: 36)
                }
                Spacer(minLength: 4)
                if hasValue {
                    Text(shown.percentText)
                        .font(.headline)
                        .monospacedDigit()
                }
            }
            Spacer(minLength: 4)
            Text(title)
                .font(.headline)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
            if let badge {
                Text(badge)
                    .font(.caption.weight(.medium))
                    .foregroundStyle(onFill && enabled ? Color.black.opacity(0.7) : DeckStyle.warn)
                    .lineLimit(1)
            }
        }
        .foregroundStyle(onFill && enabled ? Color.black : DeckStyle.text)
        .padding(16)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    private func level(_ y: CGFloat, height: CGFloat) -> Double {
        guard height > 0 else { return 0 }
        return min(1, max(0, Double(1 - y / height)))
    }

    private func across(_ x: CGFloat, width: CGFloat) -> Double {
        guard width > 0 else { return 0 }
        return min(1, max(0, Double(x / width)))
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
                KeySlab(pressed: turning)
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
                                .font(.title3.weight(.semibold))
                                .monospacedDigit()
                                .foregroundStyle(DeckStyle.text)
                        } else {
                            Image(systemName: "arrow.up.and.down")
                                .font(.title3.weight(.semibold))
                                .foregroundStyle(DeckStyle.secondaryText)
                        }
                    }
                    .frame(width: dial, height: dial)
                    Text(title)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(DeckStyle.text)
                        .lineLimit(2)
                        .multilineTextAlignment(.center)
                        .minimumScaleFactor(0.7)
                    if let badge { BadgePill(text: badge) }
                }
                .padding(12)
                .opacity(enabled ? 1 : 0.4)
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
        .accessibilityLabel(title + (badge.map { ", \($0)" } ?? ""))
        .accessibilityValue(value.map { $0.percentText } ?? "")
        .accessibilityAdjustableAction { direction in
            guard enabled else { return }
            onTurn(direction == .increment ? 1 : -1)
        }
    }
}
