import DeckCore
import SwiftUI

/// Mac host skeleton: a menu bar item only. Listener, pairing and action execution come later.
@main
struct DeckHostApp: App {
    var body: some Scene {
        MenuBarExtra("deckOS", systemImage: "square.grid.3x3") {
            Text("deckOS protocol v\(DeckProtocol.version)")
            Divider()
            Button("Quit deckOS") { NSApplication.shared.terminate(nil) }
                .keyboardShortcut("q")
        }
    }
}
