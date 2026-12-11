import AppKit
import DeckCore
import SwiftUI

/// The "Otomatik sayfalar" window (config.md "Otomatik sayfa", protocol.md 7.3): the rules that
/// move the iPad to a page when something happens on the Mac, in config order (the first rule
/// that holds wins), and the idle return to the first page. Every change is written to
/// `config.json` at once through `HostController.editAutoPages`; the rules stay on the Mac (K2).
struct AutoPagesView: View {
    @ObservedObject var controller: HostController

    @State private var when = AutoPageTrigger.claudeWaiting
    @State private var page = ""
    /// Bundle ID for `app.front`: picked from the running apps or typed.
    @State private var app = ""
    @State private var runningApps: [AppChoice] = []

    struct AppChoice: Hashable {
        let name: String
        let bundleID: String
    }

    var body: some View {
        Form {
            Section {
                if controller.autoPageRules.isEmpty {
                    Text("Kural yok. Aşağıdan ekle.").foregroundStyle(.secondary)
                }
                ForEach(Array(controller.autoPageRules.enumerated()), id: \.offset) { i, rule in
                    ruleRow(rule, index: i)
                }
            } header: {
                Text("Kurallar")
            } footer: {
                Text("Aynı anda birden fazla kural geçerliyse listede üstteki kazanır. Son 15 saniyede "
                     + "dokunulan iPad beklenir; kural bitince iPad önceki sayfasına döner.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Section("Kural ekle") {
                Picker("Ne zaman", selection: $when) {
                    ForEach(AutoPageTrigger.allCases, id: \.self) { Text(Self.name(of: $0)).tag($0) }
                }
                if when == .appFront {
                    Picker("Uygulama", selection: $app) {
                        Text("Seç…").tag("")
                        ForEach(runningApps, id: \.self) { Text($0.name).tag($0.bundleID) }
                        if !app.isEmpty, !runningApps.contains(where: { $0.bundleID == app }) {
                            Text(app).tag(app)
                        }
                    }
                    TextField("Paket kimliği", text: $app, prompt: Text("ör. us.zoom.xos"))
                        .textFieldStyle(.roundedBorder)
                        .autocorrectionDisabled()
                }
                Picker("Sayfa", selection: $page) {
                    Text("Seç…").tag("")
                    ForEach(controller.autoPageTargets, id: \.pageID) { Text($0.title).tag($0.pageID) }
                }
                HStack {
                    if let error = controller.autoPageError {
                        Text(error).font(.caption).foregroundStyle(.red)
                    }
                    Spacer()
                    Button("Ekle") {
                        controller.editAutoPages(.add(AutoPageRule(when: when,
                                                                   app: when == .appFront ? app : nil,
                                                                   page: page)))
                        if controller.autoPageError == nil { app = "" }
                    }
                    .disabled(page.isEmpty || (when == .appFront && app.isEmpty)
                              || controller.autoPageRules.count >= AutoPages.maxRules)
                    .keyboardShortcut(.defaultAction)
                }
            }

            Section("Boşta") {
                Picker("İlk sayfaya dön", selection: Binding(
                    get: { min(controller.idleHomeMinutes, AutoPages.maxIdleHomeMinutes) },
                    set: { controller.editAutoPages(.idleHome(minutes: $0)) })) {
                    ForEach(idleChoices, id: \.self) { m in
                        Text(m == 0 ? "Kapalı" : "\(m) dk dokunulmazsa").tag(m)
                    }
                }
            }
        }
        .formStyle(.grouped)
        .frame(width: 460)
        .frame(minHeight: 420)
        .onAppear {
            controller.autoPageError = nil
            controller.updateAutoPages()
            runningApps = Self.regularApps()
        }
    }

    /// The fixed choices, plus the file's value if it was typed by hand.
    private var idleChoices: [Int] {
        let current = min(controller.idleHomeMinutes, AutoPages.maxIdleHomeMinutes)
        return AutoPages.idleHomeChoices.contains(current)
            ? AutoPages.idleHomeChoices : (AutoPages.idleHomeChoices + [current]).sorted()
    }

    private func ruleRow(_ rule: AutoPageRule, index i: Int) -> some View {
        let count = controller.autoPageRules.count
        return HStack(spacing: 8) {
            Text("\(i + 1).").foregroundStyle(.secondary).monospacedDigit()
            VStack(alignment: .leading, spacing: 1) {
                Text(condition(rule))
                Text("→ " + pageTitle(rule.page)).font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            Button { controller.editAutoPages(.move(index: i, by: -1)) } label: {
                Image(systemName: "chevron.up")
            }
            .disabled(i == 0)
            .accessibilityLabel("Yukarı taşı")
            Button { controller.editAutoPages(.move(index: i, by: 1)) } label: {
                Image(systemName: "chevron.down")
            }
            .disabled(i == count - 1)
            .accessibilityLabel("Aşağı taşı")
            Button(role: .destructive) { controller.editAutoPages(.remove(index: i)) } label: {
                Image(systemName: "trash")
            }
            .accessibilityLabel("Sil")
        }
        .buttonStyle(.borderless)
    }

    private func condition(_ rule: AutoPageRule) -> String {
        guard rule.when == .appFront, let id = rule.app else { return Self.name(of: rule.when) }
        let name = runningApps.first { $0.bundleID == id }?.name
            ?? NSWorkspace.shared.urlForApplication(withBundleIdentifier: id)
                .map { FileManager.default.displayName(atPath: $0.path) }
            ?? id
        return "\(name) öndeyken"
    }

    private func pageTitle(_ id: String) -> String {
        controller.autoPageTargets.first { $0.pageID == id }?.title ?? id
    }

    private static func name(of trigger: AutoPageTrigger) -> String {
        switch trigger {
        case .claudeWaiting: return "Claude seni beklerken"
        case .mediaPlaying: return "Müzik çalarken"
        case .appFront: return "Bir uygulama öndeyken"
        }
    }

    /// Apps with a Dock icon, by name; only their bundle IDs are stored.
    private static func regularApps() -> [AppChoice] {
        var seen = Set<String>()
        return NSWorkspace.shared.runningApplications
            .filter { $0.activationPolicy == .regular }
            .compactMap { app -> AppChoice? in
                guard let id = app.bundleIdentifier, seen.insert(id).inserted else { return nil }
                return AppChoice(name: app.localizedName ?? id, bundleID: id)
            }
            .sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }
}
