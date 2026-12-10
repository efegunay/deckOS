import DeckCore
import SwiftUI

/// iPad remote skeleton. Discovery, pairing and the grid come later.
@main
struct DeckRemoteApp: App {
    var body: some Scene {
        WindowGroup {
            ContentView()
        }
    }
}

struct ContentView: View {
    var body: some View {
        VStack(spacing: 12) {
            Image(systemName: "square.grid.3x3")
                .font(.system(size: 48))
            Text("deckOS")
                .font(.largeTitle)
            Text("Protocol v\(DeckProtocol.version)")
                .foregroundStyle(.secondary)
        }
    }
}
