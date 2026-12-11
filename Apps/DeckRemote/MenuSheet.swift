import DeckCore
import SwiftUI
import UIKit

/// The host's app and audio menus (protocol.md 7.5, `deckos.appMenu`, `deckos.audioMenu`) drawn
/// as an iOS sheet over the page they came from, like a context menu's actions (HIG: Sheets),
/// instead of a grid page. Display only: every row is the same control the grid would show and
/// sends the same `down`/`up` (K1); the Mac still decides what it does. "Done" and a swipe down
/// press the menu's own "‹ Back" key; after "Quit" the Mac leaves the menu and the sheet closes.
struct MenuSheet: View {
    @ObservedObject var controller: RemoteController
    let page: PageLayout
    let onDone: () -> Void

    /// The host's two menu pages (protocol.md 7.5). Other hidden pages stay grid pages.
    static func isMenu(_ page: PageLayout) -> Bool {
        page.hidden == true
            && (page.pageID == DynamicLayout.appMenuPageID || page.pageID == DynamicLayout.audioMenuPageID)
    }

    /// The menu's "‹ Back" key (`deckos.appMenu.back`, `deckos.audioMenu.back`).
    static func backControl(_ page: PageLayout) -> ControlLayout? {
        page.controls.first { $0.kind == .key && $0.controlID == page.pageID + ".back" }
    }

    var body: some View {
        let states = controller.view?.states ?? [:]
        let titleID = page.pageID + ".title"
        let header = states[titleID]
        let rows = page.controls.filter { c in
            c.kind == .key && c.controlID != titleID && c.controlID != page.pageID + ".back"
                && states[c.controlID]?.hidden != true
        }
        let places = rows.filter { Self.isPlace($0.controlID) }
        let quit = rows.filter { $0.controlID.hasSuffix(".quit") }
        let actions = rows.filter { !Self.isPlace($0.controlID) && !$0.controlID.hasSuffix(".quit") }
        NavigationStack {
            List {
                Section {
                    headerRow(header)
                }
                if !actions.isEmpty {
                    Section { ForEach(actions, id: \.controlID) { row($0, states) } }
                }
                if !places.isEmpty {
                    Section(page.pageID == DynamicLayout.appMenuPageID ? "Move to Display" : "Output") {
                        ForEach(places, id: \.controlID) { row($0, states) }
                    }
                }
                if !quit.isEmpty {
                    Section { ForEach(quit, id: \.controlID) { row($0, states, destructive: true) } }
                }
            }
            .navigationTitle(page.title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done", action: onDone)
                }
            }
        }
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
    }

    /// The app's icon and name, with the Mac's badge ("Not playing", "Closed").
    private func headerRow(_ state: ControlState?) -> some View {
        HStack(spacing: 14) {
            if let image = state?.iconHash.flatMap({ controller.icons[$0] }) {
                Image(uiImage: image)
                    .resizable()
                    .frame(width: 44, height: 44)
                    .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                    .accessibilityHidden(true)
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(state?.title ?? "—").font(.headline)
                if let badge = state?.badge {
                    Text(badge).font(.subheadline).foregroundStyle(.secondary)
                }
            }
        }
        .accessibilityElement(children: .combine)
    }

    private func row(_ control: ControlLayout, _ states: [String: ControlState],
                     destructive: Bool = false) -> some View {
        let state = states[control.controlID]
        let enabled = controller.connected && (state?.enabled ?? false)
        let title = Self.plainTitle(state?.title ?? "")
        let badge = state?.badge
        return Button(role: destructive ? .destructive : nil) {
            controller.press(control.controlID, .down)
            controller.press(control.controlID, .up)
        } label: {
            HStack {
                Label(title, systemImage: Self.symbol(control.controlID, title: title))
                Spacer(minLength: 8)
                if badge == DynamicText.selected {
                    Image(systemName: "checkmark")
                        .font(.body.weight(.semibold))
                        .foregroundStyle(.tint)
                        .accessibilityLabel("Selected")
                } else if let badge {
                    Text(badge).foregroundStyle(.secondary)
                }
            }
        }
        .disabled(!enabled)
    }

    /// Displays (app menu) and outputs (audio menu): the second section.
    private static func isPlace(_ id: String) -> Bool {
        id.contains(".display.") || id.contains(".device.")
    }

    /// "→ LG UltraFine" reads "LG UltraFine" under the "Move to Display" header.
    static func plainTitle(_ title: String) -> String {
        title.hasPrefix("→ ") ? String(title.dropFirst(2)) : title
    }

    /// A system symbol for each fixed menu slot (protocol.md 7.5); the grid draws the Mac's own icon.
    static func symbol(_ id: String, title: String) -> String {
        if id.hasSuffix(".front") { return "macwindow" }
        if id.hasSuffix(".quit") { return "xmark.circle" }
        if id.contains(".display.") { return "display" }
        if id.hasSuffix(".playPause") { return "playpause" }
        if id.hasSuffix(".mute") { return title == DynamicText.unmute ? "speaker.wave.2" : "speaker.slash" }
        if id.contains(".device.") { return "hifispeaker" }
        return "circle"
    }
}
