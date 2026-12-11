import DeckCore
import SwiftUI

/// Where each tappable session row is, so a stacked tile can route a classified tap to it
/// (protocol.md 7.6 "Yığın"), like `MediaPartFramesKey` for Now Playing buttons.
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
/// (protocol.md 7.6 `TileRow.info`). Only shows what the row carries; nothing goes to the Mac
/// (K1). Times come from the Mac's clock and read relative to the iPad's ("3 sa önce").
struct SessionDetailSheet: View {
    let item: SessionDetailItem
    @Environment(\.dismiss) private var dismiss

    private var info: TileRowInfo { item.info }

    var body: some View {
        NavigationStack {
            TimelineView(.periodic(from: .now, by: 30)) { context in
                let now = context.date.timeIntervalSince1970
                List {
                    Section {
                        LabeledContent("Durum") {
                            HStack(spacing: 6) {
                                Circle().fill(statusColor).frame(width: 9, height: 9)
                                Text(verbatim: statusText)
                            }
                        }
                        if let started = info.started {
                            LabeledContent("Başladı", value: Self.ago(started, now: now))
                        }
                        if let active = info.active {
                            LabeledContent("Son etkinlik", value: Self.ago(active, now: now))
                        }
                    }
                    if info.model != nil || info.context != nil || info.cost != nil {
                        Section {
                            if let model = info.model {
                                LabeledContent("Model") { Text(verbatim: model) }
                            }
                            if let context = info.context {
                                LabeledContent("Bağlam") {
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
                                LabeledContent("Tahmini maliyet", value: Self.dollars(cost))
                            }
                        } footer: {
                            if info.cost != nil {
                                Text("Claude Code'un liste fiyatıyla hesapladığı tutar.")
                            }
                        }
                    }
                    if info.tokensIn != nil || info.tokensCached != nil || info.tokensOut != nil {
                        Section {
                            if let v = info.tokensIn { LabeledContent("Giriş", value: Self.tokens(v)) }
                            if let v = info.tokensCached { LabeledContent("Önbellek", value: Self.tokens(v)) }
                            if let v = info.tokensOut { LabeledContent("Çıkış", value: Self.tokens(v)) }
                        } header: {
                            Text("Token")
                        } footer: {
                            Text("DeckHost bu oturumu ilk gördüğünden beri. Giriş, önbelleğe "
                                 + "yazılanları da sayar.")
                        }
                    }
                }
                .listStyle(.insetGrouped)
                .monospacedDigit()
            }
            .navigationTitle(Text(verbatim: item.row.label))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Bitti") { dismiss() } }
            }
        }
        .presentationDetents([.medium, .large])
    }

    private var statusText: String {
        let word = switch item.row.status {
        case "waiting": "Bekliyor"
        case "running": "Çalışıyor"
        default: "Boşta"
        }
        return item.row.detail.map { "\(word) · \($0)" } ?? word
    }

    private var statusColor: Color {
        switch item.row.status {
        case "waiting": DeckStyle.danger
        case "running": DeckStyle.warn
        default: Color(uiColor: .systemGray)
        }
    }

    /// "az önce", "12 dk önce", "3 sa önce", "2 g önce". A Mac clock a little ahead of the iPad
    /// reads "az önce".
    static func ago(_ time: Double, now: Double) -> String {
        let minutes = Int(max(now - time, 0) / 60)
        if minutes < 1 { return "az önce" }
        if minutes < 60 { return "\(minutes) dk önce" }
        if minutes < 24 * 60 { return "\(minutes / 60) sa önce" }
        return "\(minutes / (24 * 60)) g önce"
    }

    /// "%41".
    static func percent(_ value: Double) -> String {
        "%\(Int((min(max(value, 0), 1) * 100).rounded()))"
    }

    /// "$3,46" (Turkish decimal comma, like the tiles).
    static func dollars(_ value: Double) -> String {
        "$" + String(format: "%.2f", value).replacingOccurrences(of: ".", with: ",")
    }

    /// "30.000" (Turkish grouping).
    static func tokens(_ value: Double) -> String {
        Int64(value.rounded()).formatted(.number.locale(Locale(identifier: "tr_TR")))
    }
}
