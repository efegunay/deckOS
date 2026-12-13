import DeckCore
import SwiftUI

/// The Claude Code permission card (protocol.md 7.7, security.md 5.5). Opens over any page and
/// blocks the keys below: on an iPhone held upright as a sheet from the bottom edge, elsewhere as
/// a centred form sheet, like iOS (HIG: Sheets). No grabber: it closes only by an answer. Shows folder and tool, a countdown, the
/// `summary` as plain monospaced text in forced left-to-right direction (no Markdown, links or
/// data detection; long lines wrap, never clip; the card scrolls), and "Deny" always. "Allow"
/// only when the card may offer it, and only 0.5 s after the card shows another prompt;
/// otherwise the reason line says to answer on the Mac.
struct PromptOverlay: View {
    @ObservedObject var controller: RemoteController
    @Environment(\.verticalSizeClass) private var heightClass
    @Environment(\.horizontalSizeClass) private var widthClass
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// An iPhone held upright, or a narrow iPad window: a bottom sheet with stacked buttons.
    private var bottomSheet: Bool { heightClass != .compact && (DeckStyle.isPhone || widthClass == .compact) }

    var body: some View {
        if let item = controller.prompts.current {
            ZStack(alignment: bottomSheet ? .bottom : .center) {
                // Swallows every touch, so nothing below can be pressed while the card is up.
                Color.black.opacity(0.6)
                    .ignoresSafeArea()
                    .contentShape(Rectangle())
                    .onTapGesture {}
                    .accessibilityHidden(true)
                // Inactive (app switcher, Control Center): the text is not on screen (7.7).
                if !controller.promptsCovered {
                    PromptCard(item: item, position: controller.prompts.position, queue: controller.prompts,
                               stacked: bottomSheet,
                               onAllow: { controller.answerPrompt(allow: true) },
                               onDeny: { controller.answerPrompt(allow: false) })
                        .padding(bottomSheet ? 0 : DeckStyle.isPhone ? 12 : 32)
                        .id(item.body.promptID)
                        .transition(reduceMotion ? .opacity
                                    : .move(edge: bottomSheet ? .bottom : .top).combined(with: .opacity))
                }
            }
            // VoiceOver stays on the card too: the keys below cannot be reached (security.md 5.5).
            .accessibilityAddTraits(.isModal)
            .transition(.opacity)
        }
    }
}

private struct PromptCard: View {
    let item: PromptQueue.Item
    let position: String?
    let queue: PromptQueue
    /// Bottom sheet: full width, top corners only, Allow and Deny stacked full width.
    var stacked = false
    let onAllow: () -> Void
    let onDeny: () -> Void

    var body: some View {
        let text = Self.displayText(item.body)
        VStack(alignment: .leading, spacing: 16) {
            // Re-evaluated often enough for the countdown and the 0.5 s "Allow" delay; the
            // summary below is not redrawn with them.
            TimelineView(.periodic(from: .now, by: 0.1)) { _ in
                header(now: ProcessInfo.processInfo.systemUptime)
            }
            ScrollView {
                Text(verbatim: text)
                    .font(.body.monospaced())
                    .foregroundStyle(DeckStyle.text)
                    .multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(14)
            }
            .frame(maxHeight: stacked ? 260 : 360)
            .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(DeckStyle.well))
            .environment(\.layoutDirection, .leftToRight)
            if !item.allowShown {
                Text(verbatim: item.body.reason?.message ?? "Answer on Mac")
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(DeckStyle.warn)
                    .lineLimit(2)
            }
            TimelineView(.periodic(from: .now, by: 0.1)) { _ in
                buttons(now: ProcessInfo.processInfo.systemUptime)
            }
        }
        .padding(22)
        .padding(.bottom, stacked ? 12 : 0)
        .frame(maxWidth: stacked ? .infinity : 560)
        .background(sheetShape.fill(DeckStyle.surface).ignoresSafeArea(edges: stacked ? .bottom : []))
    }

    /// Sheet corners: all four on a form sheet, the top two on a bottom sheet.
    private var sheetShape: UnevenRoundedRectangle {
        let r: CGFloat = stacked ? 38 : 16
        return UnevenRoundedRectangle(topLeadingRadius: r, bottomLeadingRadius: stacked ? 0 : r,
                                      bottomTrailingRadius: stacked ? 0 : r, topTrailingRadius: r,
                                      style: .continuous)
    }

    private func header(now: Double) -> some View {
        HStack(spacing: 12) {
            Image(systemName: "terminal.fill")
                .font(.title3)
                .foregroundStyle(.white)
                .frame(width: 44, height: 44)
                .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(DeckStyle.warn))
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(item.allowShown ? "Allow in Claude Code?" : "Claude Code Request")
                    .font(.headline)
                    .foregroundStyle(DeckStyle.text)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                // Folder and tool are host-marked text too; shown verbatim, left to right.
                Text(verbatim: [item.body.folder, item.body.tool].compactMap { $0 }.joined(separator: " · "))
                    .font(.subheadline)
                    .foregroundStyle(DeckStyle.secondaryText)
                    .lineLimit(1)
                    .environment(\.layoutDirection, .leftToRight)
            }
            Spacer(minLength: 8)
            if let position {
                Text(verbatim: position)
                    .font(.subheadline.weight(.medium).monospacedDigit())
                    .foregroundStyle(DeckStyle.secondaryText)
            }
            Text(verbatim: "\(queue.secondsLeft(now: now)) s")
                .font(.subheadline.weight(.semibold).monospacedDigit())
                .foregroundStyle(DeckStyle.secondaryText)
        }
    }

    /// Full-size buttons (HIG: Buttons): on a form sheet Deny leading and Allow, the prominent
    /// one, trailing; on a bottom sheet Allow on top and Deny under it.
    private func buttons(now: Double) -> some View {
        let layout = stacked ? AnyLayout(VStackLayout(spacing: 10)) : AnyLayout(HStackLayout(spacing: 12))
        return layout {
            if !stacked { deny }
            if item.allowShown {
                Button(action: onAllow) {
                    Text("Allow")
                        .font(.headline)
                        .frame(maxWidth: .infinity, minHeight: 34)
                }
                .buttonStyle(.borderedProminent)
                .disabled(!queue.allowEnabled(now: now))
            }
            if stacked { deny }
        }
        .controlSize(.large)
    }

    /// Always offered (protocol.md 7.7).
    private var deny: some View {
        Button(role: .destructive, action: onDeny) {
            Text("Deny")
                .font(.headline)
                .frame(maxWidth: .infinity, minHeight: 34)
        }
        .buttonStyle(.bordered)
    }

    /// Plain text, every line forced left to right (a leading U+200E per line; the host already
    /// marked any bidi control characters), with "… (cut)" when the host cut it.
    static func displayText(_ body: PromptShowBody) -> String {
        let lines = body.summary.split(separator: "\n", omittingEmptySubsequences: false)
        let text = lines.map { "\u{200E}" + $0 }.joined(separator: "\n")
        return body.truncated ? text + "… (cut)" : text
    }
}
