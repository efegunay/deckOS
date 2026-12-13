import DeckCore
import SwiftUI

/// The "Write…" sheet of a `claude.compose` key or of "Write to Claude" in a session's detail
/// (protocol.md 7.8, security.md 5.16 "Typed text"), styled like Claude Code in a terminal:
/// black, monospaced, a framed "> " input. The target is the one the key shows, or the session
/// the Mac made the target; the text goes only after Face ID or the passcode.
struct ComposeSheet: View {
    @ObservedObject var controller: RemoteController
    @FocusState private var focused: Bool

    private static let accent = Color(rgb: PageTheme.claude.palette(.dark).chart)
    private static let dim = Color(white: 0.48)

    private var state: ControlState? {
        controller.composeControlID.flatMap { controller.view?.states[$0] }
    }

    private var counts: (scalars: Int, lines: Int) {
        let scalars = controller.composeDraft.unicodeScalars
        return (scalars.count, scalars.filter { $0 == "\n" }.count + 1)
    }

    private var canSend: Bool {
        controller.connected && !controller.composeStatus.busy
            && (controller.composeFromSession || state?.enabled == true)
            && ClaudeReplyText.isValid(controller.composeDraft)
    }

    var body: some View {
        VStack(spacing: 0) {
            header
            Divider().overlay(Color(white: 0.16))
            ScrollViewReader { proxy in
                ScrollView {
                    VStack(alignment: .leading, spacing: 12) {
                        chatLog
                        statusLine.id("bottom")
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(16)
                }
                .defaultScrollAnchor(.bottom)
                .onChange(of: controller.chat) { _, _ in
                    withAnimation { proxy.scrollTo("bottom", anchor: .bottom) }
                }
            }
            // Chips press the fixed reply keys; their text stays on the Mac.
            if let chips = state?.compose, !chips.isEmpty { chipRow(chips).padding(.horizontal, 16) }
            input
        }
        .background(Color(white: 0.05).ignoresSafeArea())
        .preferredColorScheme(.dark)
        .presentationDetents([.large])
        .onAppear { focused = true }
    }

    private var header: some View {
        HStack {
            Button("Close") { controller.closeCompose() }
            Spacer()
            VStack(spacing: 3) {
                Text("Claude").font(.headline).foregroundStyle(.white)
                Text(target)
                    .font(.system(.caption, design: .monospaced))
                    .foregroundStyle(Self.accent)
                    .padding(.horizontal, 10).padding(.vertical, 2)
                    .background(Capsule().fill(Self.accent.opacity(0.15)))
            }
            Spacer()
            // Balances "Close" so the title stays centred.
            Button("Close") {}.hidden()
        }
        .padding(.horizontal, 16).padding(.vertical, 12)
    }

    /// The key's subtitle: `→ deckOS`, or why nothing can go (`No open session`). From a
    /// session: the target the Mac's chat names.
    private var target: String {
        if controller.composeFromSession { return controller.chat.target }
        return (state?.subtitle ?? "").components(separatedBy: "\n").first ?? ""
    }

    /// Like Claude Code in the terminal: prompts as `> ` in a grey band (with where they came
    /// from), answers after `⏺`. Plain text; nothing in it is a link or runs (5.16 "Chat view").
    @ViewBuilder private var chatLog: some View {
        let chat = controller.chat
        if chat.target.isEmpty || chat.target != target {
            if controller.connected, controller.composeFromSession || state?.enabled == true {
                Text("Claude's answers show here when this device may type to Claude.")
                    .font(.footnote).foregroundStyle(Self.dim)
            }
        } else {
            VStack(alignment: .leading, spacing: 10) {
                ForEach(Array(chat.entries.enumerated()), id: \.offset) { _, entry in
                    if entry.kind == "prompt" {
                        HStack(alignment: .top, spacing: 6) {
                            Text(">").foregroundStyle(Self.dim)
                            Text(entry.text).foregroundStyle(Color(white: 0.7))
                                .frame(maxWidth: .infinity, alignment: .leading)
                            if let source = entry.source {
                                Text(source).font(.caption2).foregroundStyle(Color(white: 0.4))
                            }
                        }
                        .padding(.horizontal, 10).padding(.vertical, 6)
                        .background(Color(white: 0.11))
                        .overlay(alignment: .leading) { Rectangle().fill(Color(white: 0.33)).frame(width: 2) }
                    } else {
                        HStack(alignment: .top, spacing: 8) {
                            Text("⏺").foregroundStyle(.white)
                            Text(entry.text).foregroundStyle(Color(white: 0.9))
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                    }
                }
                if chat.running {
                    HStack(spacing: 8) {
                        Text("✻").foregroundStyle(Self.accent)
                        Text("Working… the answer shows here when the turn ends").foregroundStyle(Self.accent)
                    }
                }
            }
            .font(.system(.callout, design: .monospaced))
            .textSelection(.enabled)
        }
    }

    @ViewBuilder private var statusLine: some View {
        switch controller.composeStatus {
        case .editing:
            Text(controller.connected ? "Type or dictate. Claude reads it as your next message."
                 : "Not connected to the Mac.")
                .foregroundStyle(Self.dim)
        case .checking:
            Text("Confirm with Face ID or your passcode…").foregroundStyle(Self.dim)
        case .sending:
            HStack(spacing: 8) {
                Text("✻").foregroundStyle(Self.accent)
                Text("Sending… if the Mac asks, confirm there.").foregroundStyle(Self.accent)
            }
        case .sent(let text):
            HStack(spacing: 8) {
                Image(systemName: "checkmark").foregroundStyle(DeckStyle.ok)
                Text(text).foregroundStyle(.white)
            }
        case .failed(let text):
            Text(text).foregroundStyle(DeckStyle.danger)
        }
    }

    private func chipRow(_ ids: [String]) -> some View {
        ScrollView(.horizontal) {
            HStack(spacing: 8) {
                ForEach(ids, id: \.self) { id in
                    let chip = controller.view?.states[id]
                    Button {
                        controller.press(id, .down)
                        controller.press(id, .up)
                    } label: {
                        Text(chip?.title ?? id)
                            .font(.subheadline)
                            .padding(.horizontal, 12).padding(.vertical, 6)
                            .background(Capsule().fill(Color(white: 0.12)))
                            .overlay(Capsule().stroke(Color(white: 0.22)))
                    }
                    .foregroundStyle(Color(white: 0.85))
                    .disabled(!controller.connected || chip?.enabled != true)
                }
            }
        }
        .scrollIndicators(.hidden)
    }

    private var input: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .top, spacing: 8) {
                Text(">").foregroundStyle(Self.dim).padding(.top, 8)
                TextField("", text: $controller.composeDraft, axis: .vertical)
                    .lineLimit(1 ... 6)
                    .accessibilityLabel("Message to Claude")
                    .focused($focused)
                    .foregroundStyle(.white)
                    .tint(Self.accent)
                    .padding(.vertical, 8)
                    .disabled(controller.composeStatus.busy)
                    // Typing again after a result clears it.
                    .onChange(of: controller.composeDraft) { _, _ in controller.composeEdited() }
                Button {
                    controller.sendCompose()
                } label: {
                    Image(systemName: "arrow.up")
                        // Fixed size: the circle around it does not grow with Dynamic Type.
                        .font(.system(size: 15, weight: .bold))
                        .foregroundStyle(.black)
                        .frame(width: 32, height: 32)
                        .background(Circle().fill(canSend ? Self.accent : Color(white: 0.3)))
                        // A 44 pt touch area around the 32 pt circle, without moving the row.
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                        .padding(-6)
                }
                .accessibilityLabel("Send")
                .disabled(!canSend)
                .padding(.top, 2)
            }
            .font(.system(.body, design: .monospaced))
            .padding(.horizontal, 12).padding(.vertical, 4)
            .background(RoundedRectangle(cornerRadius: 10).stroke(Color(white: 0.35)))
            HStack {
                Text("If Claude is busy, it reads this when the turn ends · Face ID to send")
                Spacer()
                Text("\(counts.scalars) / \(ClaudeReplyText.maxScalars)")
                    .foregroundStyle(counts.scalars > ClaudeReplyText.maxScalars
                                     || counts.lines > ClaudeReplyText.maxLines ? DeckStyle.danger : Self.dim)
            }
            .font(.caption2)
            .foregroundStyle(Self.dim)
            .padding(.horizontal, 4)
        }
        .padding(16)
    }
}
