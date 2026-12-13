import DeckCore
import SwiftUI

/// Where each tappable session row is, so a stacked tile can route a classified tap to it
/// (protocol.md 7.6 "Stack"), like `MediaPartFramesKey` for Now Playing buttons.
struct InfoRowFramesKey: PreferenceKey {
    static let defaultValue: [Int: InfoRowAnchor] = [:]
    static func reduce(value: inout [Int: InfoRowAnchor], nextValue: () -> [Int: InfoRowAnchor]) {
        value.merge(nextValue()) { $1 }
    }
}

/// One tappable row: where it is and what it shows.
struct InfoRowAnchor {
    let bounds: Anchor<CGRect>
    let row: TileRow
}

/// A row's frame in a stack's coordinates.
struct InfoRowFrame: Equatable {
    let frame: CGRect
    let row: TileRow
}

/// The row a sheet shows; a new value for each tap.
struct SessionDetailItem: Identifiable {
    let id = UUID()
    let row: TileRow
    let info: TileRowInfo

    /// Nil for a row without `info`: such a row is not tappable (protocol.md 7.6).
    init?(row: TileRow) {
        guard let info = row.info else { return nil }
        self.row = row
        // Host data, but the remote still applies the protocol limits.
        self.info = info.checked
    }
}

/// Detail of one Claude Code session, opened by a tap on its row on a `claude.sessionList` tile
/// (protocol.md 7.6 `TileRow.info`). Only shows what the row carries. Times come from the Mac's
/// clock and read relative to the iPad's ("3h ago"). "Write to Claude" appears when the Mac
/// named the session's channel (`info.channel`): it opens the "Write…" sheet for this session
/// (protocol.md 7.8 "From a session"); the Mac checks the session again.
struct SessionDetailSheet: View {
    let item: SessionDetailItem
    /// Shown only when the Mac takes "Write" from a session.
    var canWrite = false
    var onWrite: (Int) -> Void = { _ in }
    @Environment(\.dismiss) private var dismiss

    private var info: TileRowInfo { item.info }

    var body: some View {
        NavigationStack {
            TimelineView(.periodic(from: .now, by: 30)) { context in
                let now = context.date.timeIntervalSince1970
                List {
                    if canWrite, let channel = info.channel {
                        Section {
                            Button {
                                onWrite(channel)
                            } label: {
                                Label("Write to Claude", systemImage: "square.and.pencil")
                            }
                        } footer: {
                            Text("Type or dictate a message to this session. It goes after Face ID.")
                        }
                    }
                    Section {
                        LabeledContent("Status") {
                            HStack(spacing: 6) {
                                Circle().fill(statusColor).frame(width: 9, height: 9)
                                Text(verbatim: statusText)
                            }
                        }
                        if let started = info.started {
                            LabeledContent("Started", value: Self.ago(started, now: now))
                        }
                        if let active = info.active {
                            LabeledContent("Last activity", value: Self.ago(active, now: now))
                        }
                    }
                    if info.model != nil || info.context != nil || info.cost != nil {
                        Section {
                            if let model = info.model {
                                LabeledContent("Model") { Text(verbatim: model) }
                            }
                            if let context = info.context {
                                LabeledContent("Context") {
                                    HStack(spacing: 10) {
                                        Gauge(value: context) { EmptyView() }
                                            .gaugeStyle(.accessoryLinearCapacity)
                                            .tint(context >= 0.8 ? DeckStyle.warn : DeckStyle.accent)
                                            .frame(width: 90)
                                        Text(verbatim: Self.percent(context))
                                            .monospacedDigit()
                                    }
                                }
                            }
                            if let cost = info.cost {
                                LabeledContent("Estimated cost", value: Self.dollars(cost))
                            }
                        } footer: {
                            if info.cost != nil {
                                Text("The amount Claude Code computes at list price.")
                            }
                        }
                    }
                    if info.tokensIn != nil || info.tokensCached != nil || info.tokensOut != nil {
                        Section {
                            if let v = info.tokensIn { LabeledContent("Input", value: Self.tokens(v)) }
                            if let v = info.tokensCached { LabeledContent("Cache", value: Self.tokens(v)) }
                            if let v = info.tokensOut { LabeledContent("Output", value: Self.tokens(v)) }
                        } header: {
                            Text("Tokens")
                        } footer: {
                            Text("""
                                Since DeckHost first saw this session. Input also counts what was written to \
                                the cache.
                                """)
                        }
                    }
                }
                .listStyle(.insetGrouped)
                .monospacedDigit()
            }
            .navigationTitle(Text(verbatim: item.row.label))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
            }
        }
        .presentationDetents([.medium, .large])
    }

    private var statusText: String {
        let word = switch item.row.status {
        case "waiting": "Waiting"
        case "running": "Running"
        default: "Idle"
        }
        return item.row.detail.map { "\(word) · \($0)" } ?? word
    }

    private var statusColor: Color {
        switch item.row.status {
        case "waiting": DeckStyle.danger
        case "running": DeckStyle.warn
        default: DeckStyle.neutral
        }
    }

    /// "just now", "12 min ago", "3h ago", "2d ago". A Mac clock a little ahead of the iPad
    /// reads "just now".
    static func ago(_ time: Double, now: Double) -> String {
        let minutes = Int(max(now - time, 0) / 60)
        if minutes < 1 { return "just now" }
        if minutes < 60 { return "\(minutes) min ago" }
        if minutes < 24 * 60 { return "\(minutes / 60)h ago" }
        return "\(minutes / (24 * 60))d ago"
    }

    /// "41%".
    static func percent(_ value: Double) -> String {
        "\(Int((min(max(value, 0), 1) * 100).rounded()))%"
    }

    /// "$3.46" (like the tiles).
    static func dollars(_ value: Double) -> String {
        "$" + String(format: "%.2f", value)
    }

    /// "30,000" (English grouping).
    static func tokens(_ value: Double) -> String {
        Int64(value.rounded()).formatted(.number.locale(Locale(identifier: "en_US")))
    }
}
