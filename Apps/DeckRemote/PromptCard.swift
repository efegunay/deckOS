import DeckCore
import SwiftUI

/// The Claude Code permission card (protocol.md 7.7, security.md 5.5). Opens in the middle of
/// the screen over any page and blocks the keys below. Shows folder and tool, a countdown, the
/// `summary` as plain monospaced text in forced left-to-right direction (no Markdown, links or
/// data detection; long lines wrap, never clip; the card scrolls), and "Deny" always. "Allow"
/// only when the card may offer it, and only 0.5 s after the card shows another prompt;
/// otherwise the reason line says to answer on the Mac.
struct PromptOverlay: View {
    @ObservedObject var controller: RemoteController

    var body: some View {
        if let item = controller.prompts.current {
            ZStack {
                // Swallows every touch, so nothing below can be pressed while the card is up.
                Color.black.opacity(0.6)
                    .ignoresSafeArea()
                    .contentShape(Rectangle())
                    .onTapGesture {}
                // Inactive (app switcher, Control Center): the text is not on screen (7.7).
                if !controller.promptsCovered {
                    PromptCard(item: item, position: controller.prompts.position, queue: controller.prompts,
                               onAllow: { controller.answerPrompt(allow: true) },
                               onDeny: { controller.answerPrompt(allow: false) })
                        .padding(32)
                        .id(item.body.promptID)
                }
            }
            .transition(.opacity)
        }
    }
}

private struct PromptCard: View {
    let item: PromptQueue.Item
    let position: String?
    let queue: PromptQueue
    let onAllow: () -> Void
    let onDeny: () -> Void

    var body: some View {
        // Re-evaluated often enough for the countdown and the 0.5 s "Allow" delay.
        TimelineView(.periodic(from: .now, by: 0.1)) { _ in
            let now = ProcessInfo.processInfo.systemUptime
            VStack(alignment: .leading, spacing: 16) {
                header(now: now)
                ScrollView {
                    Text(verbatim: Self.displayText(item.body))
                        .font(.system(size: 17, design: .monospaced))
                        .foregroundStyle(DeckStyle.text)
                        .multilineTextAlignment(.leading)
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(14)
                }
                .frame(maxHeight: 360)
                .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(DeckStyle.well))
                .environment(\.layoutDirection, .leftToRight)
                if !item.allowShown {
                    Text(verbatim: item.body.reason?.message ?? "Mac'te cevapla")
                        .font(.system(size: 15, weight: .medium))
                        .foregroundStyle(DeckStyle.warn)
                        .lineLimit(1)
                }
                buttons(now: now)
            }
            .padding(22)
            .frame(maxWidth: 680)
            .background(RoundedRectangle(cornerRadius: DeckStyle.keyRadius, style: .continuous)
                .fill(DeckStyle.surface))
            .overlay(RoundedRectangle(cornerRadius: DeckStyle.keyRadius, style: .continuous)
                .strokeBorder(DeckStyle.separator))
        }
    }

    private func header(now: Double) -> some View {
        HStack(spacing: 10) {
            Image(systemName: "terminal")
                .foregroundStyle(DeckStyle.accent)
            // Folder and tool are host-marked text too; shown verbatim, left to right.
            Text(verbatim: [item.body.folder, item.body.tool].compactMap { $0 }.joined(separator: " · "))
                .font(.system(size: 17, weight: .semibold))
                .foregroundStyle(DeckStyle.text)
                .lineLimit(1)
                .environment(\.layoutDirection, .leftToRight)
            Spacer(minLength: 8)
            if let position {
                Text(verbatim: position)
                    .font(.system(size: 14, weight: .medium).monospacedDigit())
                    .foregroundStyle(DeckStyle.secondaryText)
            }
            Text(verbatim: "\(queue.secondsLeft(now: now)) s")
                .font(.system(size: 15, weight: .semibold).monospacedDigit())
                .foregroundStyle(DeckStyle.secondaryText)
        }
    }

    private func buttons(now: Double) -> some View {
        HStack(spacing: 14) {
            Spacer()
            Button(role: .destructive, action: onDeny) {
                Text("Reddet")
                    .font(.headline)
                    .frame(minWidth: 120)
                    .padding(.vertical, 6)
            }
            .buttonStyle(.bordered)
            if item.allowShown {
                Button(action: onAllow) {
                    Text("İzin ver")
                        .font(.headline)
                        .frame(minWidth: 120)
                        .padding(.vertical, 6)
                }
                .buttonStyle(.borderedProminent)
                .foregroundStyle(.black)
                .disabled(!queue.allowEnabled(now: now))
            }
        }
    }

    /// Plain text, every line forced left to right (a leading U+200E per line; the host already
    /// marked any bidi control characters), with "… (kesildi)" when the host cut it.
    static func displayText(_ body: PromptShowBody) -> String {
        let lines = body.summary.split(separator: "\n", omittingEmptySubsequences: false)
        let text = lines.map { "\u{200E}" + $0 }.joined(separator: "\n")
        return body.truncated ? text + "… (kesildi)" : text
    }
}
