import DeckCore
import SwiftUI

/// Final Cut Pro's ergonomic editing surface, transport, and jog/shuttle strip.
/// Display and input only: the remote sends fixed control IDs from the host layout (security.md K1).
struct FinalCutView: View {
    private enum Workspace {
        case browser, timeline
    }

    private enum ButtonTone {
        case standard
        case primary
        case destructive
    }

    var controller: RemoteController
    let view: RemoteViewState
    @State private var workspace: Workspace = .timeline
    @State private var tapTick = 0
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass

    static func isFinalCut(_ page: PageLayout) -> Bool {
        page.controls.contains { $0.controlID == DynamicSlot.finalCut(.play).controlID }
    }

    private func state(_ key: FinalCutKey) -> ControlState? {
        view.states[DynamicSlot.finalCut(key).controlID]
    }

    private func enabled(_ key: FinalCutKey) -> Bool {
        controller.connected && state(key)?.enabled == true
    }

    private var supportsWorkspaces: Bool { state(.focusBrowser) != nil && state(.focusTimeline) != nil }
    private var browsing: Bool { supportsWorkspaces && workspace == .browser }
    private var previousJump: FinalCutKey { browsing ? .previousBrowserClip : .previousEdit }
    private var nextJump: FinalCutKey { browsing ? .nextBrowserClip : .nextEdit }

    var body: some View {
        GeometryReader { geometry in
            let wide = horizontalSizeClass == .regular && geometry.size.width >= 680
            let sideBySide = wide && geometry.size.width > geometry.size.height
            let compact = geometry.size.height < 380
            let needsScroll = geometry.size.height < (sideBySide ? 420 : 620)
            let spacing: CGFloat = compact ? 6 : (wide ? 14 : 10)
            let stripHeight: CGFloat = compact ? 58 : (wide ? 86 : 74)

            ZStack(alignment: .bottom) {
                VStack(spacing: spacing) {
                    if let badge = state(.play)?.badge {
                        statusBanner(badge)
                    }
                    topBar(wide: wide)
                    if needsScroll {
                        ScrollView {
                            workspaceContent(wide: wide, sideBySide: sideBySide, compact: compact, fillsHeight: false)
                        }
                        .scrollIndicators(.hidden)
                        .scrollBounceBehavior(.basedOnSize)
                    } else {
                        workspaceContent(wide: wide, sideBySide: sideBySide, compact: compact, fillsHeight: true)
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                    }
                    transport(wide: wide, compact: compact)
                    // Reserve the jog strip at rest. Its gesture expands it above the controls.
                    Color.clear.frame(height: stripHeight)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)

                FinalCutJogStripView(
                    baseHeight: stripHeight,
                    maxHeight: max(stripHeight, geometry.size.height - 12),
                    wide: wide,
                    coordinateSpace: "finalCutCanvas",
                    enabled: enabled(.nextFrame),
                    supportsShuttle: state(.stop) != nil,
                    supportsHalfSpeed: state(.forwardHalfSpeed) != nil && state(.reverseHalfSpeed) != nil,
                    previousJump: previousJump,
                    nextJump: nextJump,
                    tap: sendKey
                ) { dragging in
                    controller.pageSwipeBlocked = dragging
                }
                .frame(maxWidth: .infinity)
                .zIndex(10)
            }
            .coordinateSpace(name: "finalCutCanvas")
            .sensoryFeedback(.selection, trigger: tapTick)
        }
    }

    private func statusBanner(_ badge: String) -> some View {
        Label(badge, systemImage: "exclamationmark.circle")
            .font(.footnote.weight(.medium))
            .foregroundStyle(DeckStyle.warn)
            .padding(.horizontal, 12)
            .padding(.vertical, 6)
            .frame(maxWidth: .infinity)
            .background(DeckStyle.warn.opacity(0.12), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
    }

    private func topBar(wide: Bool) -> some View {
        let controlHeight: CGFloat = wide ? 50 : 44
        return HStack(spacing: wide ? 10 : 8) {
            if supportsWorkspaces {
                workspaceSwitcher(wide: wide, height: controlHeight)
            }
            if wide && !browsing {
                zoomCluster(height: controlHeight)
            }
            quickUndoButton(showLabel: wide, height: controlHeight)
            moreMenu(height: controlHeight)
        }
    }

    private func workspaceSwitcher(wide: Bool, height: CGFloat) -> some View {
        HStack(spacing: 4) {
            workspaceButton("Browser", symbol: "film.stack", target: .browser, focus: .focusBrowser,
                            wide: wide, height: height)
            workspaceButton("Timeline", symbol: "timeline.selection", target: .timeline, focus: .focusTimeline,
                            wide: wide, height: height)
        }
        .padding(4)
        .background(DeckStyle.surface, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
    }

    private func workspaceButton(
        _ title: String, symbol: String, target: Workspace, focus: FinalCutKey, wide: Bool, height: CGFloat
    ) -> some View {
        let selected = workspace == target
        return Button {
            tap(focus)
            workspace = target
        } label: {
            Label(title, systemImage: symbol)
                .font((wide ? Font.body : .subheadline).weight(selected ? .semibold : .medium))
                .foregroundStyle(selected ? DeckStyle.accent : DeckStyle.text)
                .lineLimit(1)
                .minimumScaleFactor(0.85)
                .padding(.horizontal, 12)
                .frame(maxWidth: .infinity, minHeight: height)
                .background(
                    selected ? DeckStyle.accent.opacity(0.18) : Color.clear,
                    in: RoundedRectangle(cornerRadius: 12, style: .continuous)
                )
                .overlay {
                    if selected {
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .strokeBorder(DeckStyle.accent.opacity(0.65), lineWidth: 1)
                    }
                }
                .contentShape(Rectangle())
        }
        .buttonStyle(FinalCutButtonStyle())
        .disabled(!enabled(focus))
        .accessibilityAddTraits(selected ? .isSelected : [])
        .accessibilityHint("Focuses this workspace in Final Cut Pro on the Mac.")
    }

    private func zoomCluster(height: CGFloat) -> some View {
        HStack(spacing: 4) {
            compactIconButton(.zoomOut, height: height)
            Button { tap(.zoomToFit) } label: {
                Text("Fit")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(DeckStyle.text)
                    .padding(.horizontal, 14)
                    .frame(minWidth: 52, minHeight: height)
                    .background(DeckStyle.well, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    .contentShape(Rectangle())
            }
            .buttonStyle(FinalCutButtonStyle())
            .disabled(!enabled(.zoomToFit))
            .accessibilityLabel(FinalCutKey.zoomToFit.title)
            compactIconButton(.zoomIn, height: height)
        }
        .padding(4)
        .background(DeckStyle.surface, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Timeline Zoom")
    }

    private func quickUndoButton(showLabel: Bool, height: CGFloat) -> some View {
        Button { tap(.undo) } label: {
            Group {
                if showLabel {
                    Label("Undo", systemImage: symbol(.undo))
                        .font(.body.weight(.semibold))
                        .padding(.horizontal, 16)
                } else {
                    Image(systemName: symbol(.undo))
                        .font(.body.weight(.semibold))
                }
            }
            .foregroundStyle(DeckStyle.text)
            .frame(minWidth: height, minHeight: height + 8)
            .background(DeckStyle.surface, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            .contentShape(Rectangle())
        }
        .buttonStyle(FinalCutButtonStyle())
        .disabled(!enabled(.undo))
        .accessibilityLabel(FinalCutKey.undo.title)
    }

    private func compactIconButton(_ key: FinalCutKey, height: CGFloat) -> some View {
        Button { tap(key) } label: {
            Image(systemName: symbol(key))
                .font(.body.weight(.semibold))
                .foregroundStyle(DeckStyle.text)
                .frame(width: height, height: height)
                .background(DeckStyle.well, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                .contentShape(Rectangle())
        }
        .buttonStyle(FinalCutButtonStyle())
        .disabled(!enabled(key))
        .accessibilityLabel(key.title)
    }

    private func moreMenu(height: CGFloat) -> some View {
        Menu {
            if browsing {
                Section("Range") {
                    menuCommand(.clearRange)
                    menuCommand(.selectClipRange)
                    menuCommand(.goToBeginning)
                }
            } else {
                Section("Clip & Selection") {
                    menuCommand(.selectClip)
                    menuCommand(.disableClip)
                    menuCommand(.setIn)
                    menuCommand(.setOut)
                    menuCommand(.delete, role: .destructive)
                }
                Section("Markers") {
                    menuCommand(.marker)
                    menuCommand(.previousMarker)
                    menuCommand(.nextMarker)
                }
                Section("Timeline") {
                    menuCommand(.snapping)
                    menuCommand(.loop)
                }
            }
            Section("View") {
                if supportsWorkspaces { menuCommand(.skimming) }
                menuCommand(.zoomOut)
                menuCommand(.zoomIn)
                menuCommand(.zoomToFit)
            }
            Section("Playhead") {
                menuCommand(.previousFrame)
                menuCommand(.nextFrame)
            }
        } label: {
            Label("More Commands", systemImage: "ellipsis")
                .labelStyle(.iconOnly)
                .font(.body.weight(.semibold))
                .foregroundStyle(DeckStyle.text)
                .frame(width: height + 8, height: height + 8)
                .background(DeckStyle.surface, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                .contentShape(Rectangle())
        }
        .menuStyle(.borderlessButton)
        .disabled(!enabled(.play))
    }

    private func menuCommand(_ key: FinalCutKey, role: ButtonRole? = nil) -> some View {
        Button(role: role) { tap(key) } label: {
            Label(key.title, systemImage: symbol(key))
        }
        .disabled(!enabled(key))
    }

    @ViewBuilder
    private func workspaceContent(wide: Bool, sideBySide: Bool, compact: Bool, fillsHeight: Bool) -> some View {
        let gap: CGFloat = compact ? 6 : (wide ? 14 : 10)
        let columns = sideBySide ? AnyLayout(HStackLayout(alignment: .top, spacing: gap))
                                 : AnyLayout(VStackLayout(spacing: gap))
        VStack(spacing: gap) {
            if browsing {
                columns {
                    commandGroup("Mark Range", wide: wide, fillsHeight: fillsHeight) {
                        commandRow([.setIn, .setOut], wide: wide, compact: compact, fillsHeight: fillsHeight)
                        commandRow([.goToBeginning, .selectClipRange, .clearRange],
                                   wide: wide, compact: compact, fillsHeight: fillsHeight)
                    }
                    commandGroup("Add to Timeline", wide: wide, fillsHeight: fillsHeight) {
                        commandRow([.playSelection, .append],
                                   wide: wide, compact: compact, fillsHeight: fillsHeight, primary: .append)
                        commandRow([.previousBrowserClip, .nextBrowserClip],
                                   wide: wide, compact: compact, fillsHeight: fillsHeight)
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: fillsHeight ? .infinity : nil)
            } else if supportsWorkspaces {
                columns {
                    // Spatially mirror the playhead: Trim Start (left), Blade (center), Trim End (right).
                    commandGroup("Cut & Trim", wide: wide, fillsHeight: fillsHeight) {
                        commandRow([.trimStart, .blade, .trimEnd],
                                   wide: wide, compact: compact, fillsHeight: fillsHeight, primary: .blade)
                        commandRow(
                            [.selectClip, .disableClip, .marker, .delete],
                            wide: wide,
                            compact: compact,
                            fillsHeight: fillsHeight,
                            destructive: .delete
                        )
                    }
                    commandGroup("Fine Trim", wide: wide, fillsHeight: fillsHeight) {
                        commandRow([.selectLeftEdge, .selectBothEdges, .selectRightEdge],
                                   wide: wide, compact: compact, fillsHeight: fillsHeight)
                        commandRow([.nudgeLeft, .nudgeRight],
                                   wide: wide, compact: compact, fillsHeight: fillsHeight)
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: fillsHeight ? .infinity : nil)
                timelineUtilityStrip(wide: wide, compact: compact)
            } else {
                commandGroup("Cut & Trim", wide: wide, fillsHeight: fillsHeight) {
                    commandRow([.trimStart, .blade, .trimEnd],
                               wide: wide, compact: compact, fillsHeight: fillsHeight, primary: .blade)
                    commandRow(
                        [.selectClip, .disableClip, .marker, .delete],
                        wide: wide,
                        compact: compact,
                        fillsHeight: fillsHeight,
                        destructive: .delete
                    )
                    commandRow([.setIn, .setOut, .zoomOut, .zoomToFit, .zoomIn],
                               wide: wide, compact: compact, fillsHeight: fillsHeight)
                }
                .frame(maxWidth: .infinity, maxHeight: fillsHeight ? .infinity : nil)
            }
        }
    }

    private func timelineUtilityStrip(wide: Bool, compact: Bool) -> some View {
        let keys: [FinalCutKey] = wide
            ? [.snapping, .skimming, .loop, .previousMarker, .nextMarker]
            : [.zoomOut, .zoomToFit, .zoomIn, .snapping, .skimming]
        let rowHeight: CGFloat = compact ? 44 : (wide ? 58 : 52)
        return HStack(spacing: wide ? 10 : 6) {
            ForEach(keys, id: \.self) { key in
                Button { tap(key) } label: {
                    HStack(spacing: 6) {
                        Image(systemName: symbol(key))
                            .font((wide ? Font.body : .subheadline).weight(.semibold))
                            .accessibilityHidden(true)
                        if wide || key == .zoomToFit {
                            Text(utilityTitle(key))
                                .font((wide ? Font.subheadline : .caption).weight(.semibold))
                                .lineLimit(1)
                                .minimumScaleFactor(0.8)
                        }
                    }
                    .foregroundStyle(DeckStyle.text)
                    .padding(.horizontal, 8)
                    .frame(maxWidth: .infinity, minHeight: rowHeight)
                    .background(DeckStyle.well, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    .contentShape(Rectangle())
                }
                .buttonStyle(FinalCutButtonStyle())
                .disabled(!enabled(key))
                .accessibilityLabel(key.title)
            }
        }
        .padding(wide ? 8 : 6)
        .background(DeckStyle.surface, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Timeline Tools")
    }

    private func commandGroup<Content: View>(
        _ title: String, wide: Bool, fillsHeight: Bool, @ViewBuilder content: () -> Content
    ) -> some View {
        VStack(alignment: .leading, spacing: wide ? 10 : 8) {
            Text(title)
                .font((wide ? Font.footnote : .caption).weight(.semibold))
                .foregroundStyle(DeckStyle.secondaryText)
                .textCase(.uppercase)
                .padding(.horizontal, 4)
                .accessibilityAddTraits(.isHeader)
            content()
        }
        .padding(wide ? 12 : 8)
        .frame(maxWidth: .infinity, maxHeight: fillsHeight ? .infinity : nil, alignment: .topLeading)
        .background(DeckStyle.surface, in: RoundedRectangle(cornerRadius: DeckStyle.keyRadius, style: .continuous))
    }

    private func commandRow(
        _ keys: [FinalCutKey],
        wide: Bool,
        compact: Bool,
        fillsHeight: Bool,
        primary: FinalCutKey? = nil,
        destructive: FinalCutKey? = nil
    ) -> some View {
        HStack(spacing: wide ? 10 : 8) {
            ForEach(keys, id: \.self) { key in
                let tone: ButtonTone = key == primary ? .primary : (key == destructive ? .destructive : .standard)
                commandButton(key, wide: wide, compact: compact, fillsHeight: fillsHeight, tone: tone)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: fillsHeight ? .infinity : nil)
    }

    private func commandButton(
        _ key: FinalCutKey, wide: Bool, compact: Bool, fillsHeight: Bool, tone: ButtonTone
    ) -> some View {
        let foreground: Color = switch tone {
        case .standard: DeckStyle.text
        case .primary: DeckStyle.accent
        case .destructive: DeckStyle.danger
        }
        let background: Color = switch tone {
        case .standard: DeckStyle.well
        case .primary: DeckStyle.accent.opacity(0.20)
        case .destructive: DeckStyle.danger.opacity(0.14)
        }
        let iconFont: Font = if wide {
            tone == .primary ? .largeTitle.weight(.semibold) : .title2.weight(.semibold)
        } else {
            tone == .primary ? .title2.weight(.semibold) : .title3.weight(.semibold)
        }
        let labelFont: Font = if wide {
            tone == .primary ? .headline.weight(.semibold) : .subheadline.weight(.semibold)
        } else {
            tone == .primary ? .subheadline.weight(.semibold) : .footnote.weight(.semibold)
        }
        let cornerRadius: CGFloat = wide ? 16 : 13

        return Button { tap(key) } label: {
            VStack(spacing: wide ? 8 : 5) {
                Image(systemName: symbol(key))
                    .font(iconFont)
                    .accessibilityHidden(true)
                Text(buttonTitle(key))
                    .font(labelFont)
                    .lineLimit(2)
                    .minimumScaleFactor(0.8)
                    .multilineTextAlignment(.center)
            }
            .foregroundStyle(foreground)
            .padding(.horizontal, 6)
            .padding(.vertical, 8)
            .frame(maxWidth: .infinity, minHeight: compact ? 52 : 62, maxHeight: fillsHeight ? .infinity : nil)
            .background(background, in: RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
            .overlay {
                if tone == .primary {
                    RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                        .strokeBorder(DeckStyle.accent.opacity(0.5), lineWidth: 1.5)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(FinalCutButtonStyle())
        .disabled(!enabled(key))
        .accessibilityLabel(key.title)
    }

    private func transport(wide: Bool, compact: Bool) -> some View {
        let buttonHeight: CGFloat = compact ? 44 : (wide ? 60 : 52)
        return ViewThatFits(in: .horizontal) {
            transportRow([previousJump, .previousFrame, .play, .stop, .nextFrame, nextJump],
                         wide: wide, height: buttonHeight)
            transportRow([previousJump, .play, .stop, nextJump],
                         wide: wide, height: buttonHeight)
        }
        .padding(wide ? 8 : 6)
        .frame(maxWidth: .infinity)
        .background(DeckStyle.surface, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Transport")
    }

    private func transportRow(_ keys: [FinalCutKey], wide: Bool, height: CGFloat) -> some View {
        HStack(spacing: wide ? 10 : 6) {
            ForEach(keys, id: \.self) { key in
                let isPlay = key == .play
                Button { tap(key) } label: {
                    Group {
                        switch key {
                        case .previousFrame: Text("−1f").monospacedDigit()
                        case .nextFrame: Text("+1f").monospacedDigit()
                        default: Image(systemName: symbol(key))
                        }
                    }
                    .font(isPlay
                          ? (wide ? Font.title2.weight(.bold) : .title3.weight(.bold))
                          : (wide ? Font.title3.weight(.semibold) : .body.weight(.semibold)))
                    .foregroundStyle(isPlay ? DeckStyle.accent : DeckStyle.text)
                    .frame(minWidth: isPlay ? 64 : 44, maxWidth: .infinity, minHeight: height)
                    .background(
                        isPlay ? DeckStyle.accent.opacity(0.20) : DeckStyle.well,
                        in: RoundedRectangle(cornerRadius: 13, style: .continuous)
                    )
                    .overlay {
                        if isPlay {
                            RoundedRectangle(cornerRadius: 13, style: .continuous)
                                .strokeBorder(DeckStyle.accent.opacity(0.5), lineWidth: 1.5)
                        }
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(FinalCutButtonStyle())
                .disabled(!enabled(key))
                .accessibilityLabel(key.title)
            }
        }
    }

    private func buttonTitle(_ key: FinalCutKey) -> String {
        switch key {
        case .goToBeginning: "Start"
        case .selectClipRange: "Whole Clip"
        case .clearRange: "Clear Range"
        case .playSelection: "Preview"
        case .append: "Append"
        case .previousBrowserClip: "Prev Clip"
        case .nextBrowserClip: "Next Clip"
        case .selectClip: "Select"
        case .disableClip: "Disable"
        case .marker: "Marker"
        case .selectLeftEdge: "Left Edge"
        case .selectBothEdges: "Both Edges"
        case .selectRightEdge: "Right Edge"
        case .nudgeLeft: "Nudge −1f"
        case .nudgeRight: "Nudge +1f"
        case .zoomToFit: "Fit"
        default: key.title
        }
    }

    private func utilityTitle(_ key: FinalCutKey) -> String {
        switch key {
        case .snapping: "Snap"
        case .skimming: "Skim"
        case .loop: "Loop"
        case .previousMarker: "Prev Mark"
        case .nextMarker: "Next Mark"
        case .zoomToFit: "Fit"
        default: key.title
        }
    }

    private func tap(_ key: FinalCutKey) {
        guard enabled(key) else { return }
        tapTick &+= 1
        sendKey(key)
    }

    private func sendKey(_ key: FinalCutKey) {
        guard enabled(key) else { return }
        let id = DynamicSlot.finalCut(key).controlID
        controller.press(id, .down)
        controller.press(id, .up)
    }

    private func symbol(_ key: FinalCutKey) -> String {
        switch key {
        case .blade: "scissors"
        case .undo: "arrow.uturn.backward"
        case .trimStart: "arrow.right.to.line.compact"
        case .trimEnd: "arrow.left.to.line.compact"
        case .delete: "trash"
        case .selectClip: "viewfinder"
        case .snapping: "magnet"
        case .disableClip: "eye.slash"
        case .setIn: "arrow.right.to.line"
        case .setOut: "arrow.left.to.line"
        case .marker: "bookmark"
        case .loop: "repeat"
        case .previousMarker: "chevron.left.2"
        case .nextMarker: "chevron.right.2"
        case .zoomIn: "plus.magnifyingglass"
        case .zoomOut: "minus.magnifyingglass"
        case .zoomToFit: "arrow.up.left.and.arrow.down.right"
        case .previousEdit: "backward.end.fill"
        case .nextEdit: "forward.end.fill"
        case .reverse: "backward.fill"
        case .play: "playpause.fill"
        case .stop: "stop.fill"
        case .forward: "forward.fill"
        case .previousBrowserClip: "chevron.up"
        case .nextBrowserClip: "chevron.down"
        case .goToBeginning: "backward.end"
        case .selectClipRange: "selection.pin.in.out"
        case .clearRange: "xmark.circle"
        case .append: "plus.rectangle.on.rectangle"
        case .playSelection: "play.rectangle"
        case .skimming: "waveform.path"
        case .selectLeftEdge, .nudgeLeft, .previousFrame: "arrow.left"
        case .selectRightEdge, .nudgeRight, .nextFrame: "arrow.right"
        case .selectBothEdges: "arrow.left.and.right"
        default: "arrow.left.and.right"
        }
    }
}

private struct FinalCutButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var enabled
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(!reduceMotion && configuration.isPressed ? 0.97 : 1)
            .opacity(enabled ? (configuration.isPressed ? 0.72 : 1) : 0.4)
    }
}

private struct FinalCutJogStripView: View {
    let baseHeight: CGFloat
    let maxHeight: CGFloat
    let wide: Bool
    let coordinateSpace: String
    let enabled: Bool
    let supportsShuttle: Bool
    let supportsHalfSpeed: Bool
    let previousJump: FinalCutKey
    let nextJump: FinalCutKey
    let tap: (FinalCutKey) -> Void
    let onDrag: (Bool) -> Void

    @State private var stripHeight: CGFloat?
    @State private var anchorY: CGFloat?
    @State private var lastX: CGFloat?
    @State private var phase: CGFloat = 0
    @State private var motion: FinalCutJogStrip?
    @State private var jogTick = 0
    @State private var activeShuttleKey: FinalCutKey?
    @State private var pendingShuttleKey: FinalCutKey?
    @State private var shuttleHoldTask: Task<Void, Never>?
    @State private var shuttle: FinalCutShuttle?
    @State private var shuttleLevel = 0
    @State private var shuttleHalfSpeed = false
    @State private var shuttleTask: Task<Void, Never>?
    @GestureState private var dragging = false
    @GestureState private var shuttleDragging = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var activeHeight: CGFloat {
        max(baseHeight, stripHeight ?? baseHeight)
    }

    private var precisionScale: Double {
        FinalCutJogStrip.precisionScale(height: Double(activeHeight), baseHeight: Double(baseHeight))
    }

    private var isExpanded: Bool {
        activeHeight > baseHeight + 1
    }

    private var isFine: Bool {
        FinalCutJogStrip.isFineMode(precisionScale: precisionScale)
    }

    private var isShuttling: Bool {
        activeShuttleKey != nil && shuttleLevel > 0
    }

    private var shuttleFeedbackValue: Int {
        shuttleHalfSpeed ? -1 : shuttleLevel
    }

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: DeckStyle.keyRadius, style: .continuous)
        HStack(spacing: wide ? 10 : 6) {
            shuttleKey(.reverse, symbol: "backward.fill")
            scrubTrack
            shuttleKey(.forward, symbol: "forward.fill")
        }
        .padding(.horizontal, wide ? 10 : 6)
        .padding(.vertical, wide ? 8 : 6)
        .frame(maxWidth: .infinity)
        .frame(height: activeHeight)
        .background(DeckStyle.surface, in: shape)
        .overlay(alignment: .top) {
            Capsule()
                .fill(DeckStyle.secondaryText.opacity((dragging || shuttleDragging) ? 0.55 : 0.32))
                .frame(width: 40, height: 4)
                .padding(.top, 5)
                .allowsHitTesting(false)
        }
        .overlay {
            if isExpanded {
                shape.strokeBorder(DeckStyle.separator.opacity(0.45), lineWidth: 0.5)
            }
        }
        .shadow(color: .black.opacity(isExpanded ? 0.28 : 0), radius: isExpanded ? 18 : 0, y: -4)
        .simultaneousGesture(
            DragGesture(minimumDistance: 0)
                .onChanged { _ in onDrag(true) }
                .onEnded { _ in
                    if !dragging && !shuttleDragging { onDrag(false) }
                }
        )
        .onChange(of: dragging) { _, value in
            onDrag(value || shuttleDragging)
            if !value {
                motion = nil
                lastX = nil
                if !shuttleDragging {
                    anchorY = nil
                    withAnimation(reduceMotion ? nil : .spring(response: 0.28, dampingFraction: 0.85)) {
                        stripHeight = nil
                    }
                }
            }
        }
        .onChange(of: shuttleDragging) { _, value in
            onDrag(dragging || value)
            if !value {
                stopShuttleIfNeeded()
                if !dragging {
                    anchorY = nil
                    withAnimation(reduceMotion ? nil : .spring(response: 0.28, dampingFraction: 0.85)) {
                        stripHeight = nil
                    }
                }
            }
        }
        .onDisappear {
            stopShuttleIfNeeded()
            anchorY = nil
            stripHeight = nil
            onDrag(false)
        }
        .sensoryFeedback(.selection, trigger: jogTick)
        .sensoryFeedback(.impact(flexibility: .soft, intensity: 0.7), trigger: isFine)
        .sensoryFeedback(.impact(flexibility: .rigid, intensity: 0.6), trigger: shuttleFeedbackValue)
    }

    private func sendShuttleKeys(_ keys: [FinalCutKey]) {
        guard !keys.isEmpty else { return }
        shuttleTask?.cancel()
        shuttleTask = nil
        tap(keys[0])
        guard keys.count > 1 else { return }
        let remaining = Array(keys.dropFirst())
        // Space key taps so Final Cut registers each one within the 66 ms shuttle rate limit.
        shuttleTask = Task { @MainActor in
            for (index, key) in remaining.enumerated() {
                try? await Task.sleep(for: .milliseconds(index == 0 ? 15 : 10))
                guard !Task.isCancelled else { return }
                tap(key)
            }
        }
    }

    private func stopShuttleIfNeeded() {
        shuttleHoldTask?.cancel()
        shuttleHoldTask = nil
        pendingShuttleKey = nil
        shuttleTask?.cancel()
        shuttleTask = nil
        guard var active = shuttle else {
            activeShuttleKey = nil
            shuttleLevel = 0
            shuttleHalfSpeed = false
            return
        }
        for key in active.stop() { tap(key) }
        shuttle = nil
        activeShuttleKey = nil
        shuttleLevel = 0
        shuttleHalfSpeed = false
    }

    private var scrubTrack: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(DeckStyle.well)

            Canvas { context, size in
                let midY = size.height / 2
                let center = size.width / 2

                if isShuttling {
                    let fraction = Double(shuttleLevel) / Double(FinalCutShuttle.maxLevel)
                    let barWidth = max(8.0, (center - 6.0) * fraction)
                    let barX = activeShuttleKey == .forward ? center : center - barWidth
                    let barHeight = min(size.height * 0.44, 28.0)
                    let barRect = CGRect(x: barX, y: midY - barHeight / 2, width: barWidth, height: barHeight)
                    context.fill(
                        Path(roundedRect: barRect, cornerRadius: 6),
                        with: .color(DeckStyle.accent.opacity(0.24))
                    )
                }

                let step = isShuttling ? 12.0 : max(10.0, 12.0 * precisionScale)
                let offset = isShuttling ? 0.0 : Double(phase).truncatingRemainder(dividingBy: step)
                let firstIndex = Int(floor((-center - offset) / step)) - 1
                let lastIndex = Int(ceil((center - offset) / step)) + 1

                for idx in firstIndex...lastIndex {
                    let x = center + offset + Double(idx) * step
                    guard x >= 4, x <= size.width - 4 else { continue }
                    let edgeFade = min(1.0, min(x, size.width - x) / 20.0)
                    let isMajor = idx.quotientAndRemainder(dividingBy: 5).remainder == 0
                    let tickHeight = min(size.height * (isMajor ? 0.46 : 0.26), isMajor ? 32.0 : 18.0)
                    let rect = CGRect(x: x - 0.75, y: midY - tickHeight / 2, width: 1.5, height: tickHeight)
                    context.fill(
                        Path(roundedRect: rect, cornerRadius: 0.75),
                        with: .color(DeckStyle.secondaryText.opacity((isMajor ? 0.55 : 0.30) * edgeFade))
                    )
                }
            }
            .allowsHitTesting(false)

            // Magnetic center playhead
            Capsule()
                .fill(DeckStyle.accent)
                .frame(width: 2.5, height: min(max(20, activeHeight * 0.48), 48))
                .allowsHitTesting(false)

            VStack {
                HStack(spacing: 4) {
                    Text(statusText)
                        .font(.caption2.weight(.semibold))
                        .monospacedDigit()
                        .foregroundStyle(isAccentStatus ? DeckStyle.accent : DeckStyle.secondaryText)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 2)
                        .background(DeckStyle.surface.opacity(0.85), in: Capsule())
                }
                .padding(.top, 5)
                Spacer(minLength: 0)
            }
            .allowsHitTesting(false)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .contentShape(Rectangle())
        .highPriorityGesture(jogGesture, including: enabled ? .all : .none)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Jog strip")
        .accessibilityValue(statusText)
        .accessibilityHint("Drag sideways to jog. Pull up for finer steps.")
        .accessibilityAdjustableAction { direction in
            guard enabled else { return }
            switch direction {
            case .increment: tap(.nextFrame)
            case .decrement: tap(.previousFrame)
            @unknown default: break
            }
        }
    }

    private var isAccentStatus: Bool {
        isShuttling || isFine
    }

    private var shuttleSpeedLabel: String {
        if shuttleHalfSpeed { return "0.5×" }
        return "\(FinalCutShuttle.speedMultiplier(forLevel: shuttleLevel))×"
    }

    private var statusText: String {
        if activeShuttleKey != nil, shuttleLevel > 0 {
            return activeShuttleKey == .forward ? "→ \(shuttleSpeedLabel)" : "← \(shuttleSpeedLabel)"
        }
        if isFine {
            return String(format: "1 frame · %.1f×", precisionScale)
        }
        return dragging ? "10 frames" : "Jog · 10 frames"
    }

    private func shuttleKey(_ key: FinalCutKey, symbol: String) -> some View {
        let isActive = activeShuttleKey == key && shuttleLevel > 0
        let jump = key == .forward ? nextJump : previousJump
        return VStack(spacing: 4) {
            if isActive {
                Text(shuttleSpeedLabel)
                    .font(.caption2.weight(.semibold))
                    .monospacedDigit()
            }
            Image(systemName: symbol)
                .font((wide ? Font.body : .subheadline).weight(.semibold))
        }
        .foregroundStyle(isActive ? DeckStyle.accent : DeckStyle.secondaryText)
        .frame(width: wide ? 64 : 52)
        .frame(maxHeight: .infinity)
        .background(
            isActive ? DeckStyle.accent.opacity(0.18) : DeckStyle.well,
            in: RoundedRectangle(cornerRadius: 14, style: .continuous)
        )
        .contentShape(Rectangle())
        .opacity(enabled ? 1 : 0.45)
        .highPriorityGesture(shuttleGesture(for: key), including: enabled ? .all : .none)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(jump.title)
        .accessibilityAddTraits(.isButton)
        .accessibilityHint(supportsShuttle
            ? "Hold and slide to shuttle. Release to stop."
            : "Jumps to the previous or next edit or clip.")
        .accessibilityAction {
            if enabled { tap(jump) }
        }
        .accessibilityAction(named: key.title) {
            if enabled { tap(key) }
        }
    }

    private func engageShuttle(for key: FinalCutKey, startY: CGFloat, currentY: CGFloat, now: TimeInterval) {
        shuttleHoldTask?.cancel()
        shuttleHoldTask = nil
        pendingShuttleKey = nil
        let direction: FinalCutShuttle.Direction = key == .forward ? .forward : .reverse
        var active = FinalCutShuttle(direction: direction, anchorY: Double(startY),
                                     supportsHalfSpeed: supportsHalfSpeed,
                                     allowHalfSpeedSelection: true)
        let keys = active.move(y: Double(currentY), now: now)
        activeShuttleKey = key
        shuttle = active
        shuttleLevel = active.level
        shuttleHalfSpeed = active.isHalfSpeed
        sendShuttleKeys(keys)
    }

    private func shuttleGesture(for key: FinalCutKey) -> some Gesture {
        DragGesture(minimumDistance: 0, coordinateSpace: .named(coordinateSpace))
            .updating($shuttleDragging) { _, state, _ in state = true }
            .onChanged { value in
                onDrag(true)
                let now = ProcessInfo.processInfo.systemUptime
                if pendingShuttleKey != key && activeShuttleKey != key {
                    stopShuttleIfNeeded()
                    let startY = value.location.y
                    anchorY = startY
                    stripHeight = baseHeight
                    pendingShuttleKey = key
                    if supportsShuttle {
                        shuttleHoldTask = Task { @MainActor in
                            try? await Task.sleep(for: .milliseconds(180))
                            guard !Task.isCancelled, pendingShuttleKey == key, shuttle == nil else { return }
                            let currentY = anchorY ?? startY
                            engageShuttle(for: key, startY: startY, currentY: currentY,
                                          now: ProcessInfo.processInfo.systemUptime)
                        }
                    }
                    return
                }

                guard supportsShuttle else { return }

                let startY = anchorY ?? value.location.y
                if anchorY == nil { anchorY = startY }

                if shuttle == nil {
                    guard abs(value.location.y - startY) >= 10 else { return }
                    engageShuttle(for: key, startY: startY, currentY: value.location.y, now: now)
                }

                stripHeight = CGFloat(FinalCutJogStrip.expandedHeight(
                    baseHeight: Double(baseHeight),
                    maxHeight: Double(maxHeight),
                    startY: Double(startY),
                    currentY: Double(value.location.y)
                ))

                guard var active = shuttle else { return }
                let keys = active.move(y: Double(value.location.y), now: now)
                // Keep the current speed when an older host lacks the half-speed shortcuts.
                guard keys.first != .stop else { return }
                shuttle = active
                shuttleLevel = active.level
                shuttleHalfSpeed = active.isHalfSpeed
                sendShuttleKeys(keys)
            }
            .onEnded { _ in
                if shuttle == nil, let pending = pendingShuttleKey {
                    shuttleHoldTask?.cancel()
                    shuttleHoldTask = nil
                    pendingShuttleKey = nil
                    jogTick &+= 1
                    tap(pending == .forward ? nextJump : previousJump)
                } else {
                    stopShuttleIfNeeded()
                }
            }
    }

    private var jogGesture: some Gesture {
        DragGesture(minimumDistance: 0, coordinateSpace: .named(coordinateSpace))
            .updating($dragging) { _, state, _ in state = true }
            .onChanged { value in
                onDrag(true)
                let now = value.time.timeIntervalSinceReferenceDate
                let startY = anchorY ?? value.location.y
                if anchorY == nil { anchorY = startY }

                let nextHeight = CGFloat(FinalCutJogStrip.expandedHeight(
                    baseHeight: Double(baseHeight),
                    maxHeight: Double(maxHeight),
                    startY: Double(startY),
                    currentY: Double(value.location.y)
                ))
                stripHeight = nextHeight

                let scale = FinalCutJogStrip.precisionScale(
                    height: Double(nextHeight),
                    baseHeight: Double(baseHeight)
                )

                if let previousX = lastX {
                    phase += value.location.x - previousX
                }
                lastX = value.location.x

                guard var sample = motion else {
                    motion = FinalCutJogStrip(x: Double(value.location.x), now: now)
                    return
                }
                if let key = sample.move(x: Double(value.location.x), now: now, precisionScale: scale) {
                    jogTick &+= 1
                    tap(key)
                }
                motion = sample
            }
    }
}
