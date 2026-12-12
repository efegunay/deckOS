import XCTest
@testable import DeckCore

/// A keyboard shortcut sent to a chosen app shows that app's icon (protocol.md 7.4).
final class ShortcutIconTests: XCTestCase {
    let png = Data([0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A]) + Data("iterm-png".utf8)

    func makeCore() -> HostCore {
        let config = HostConfig(pages: [PageConfig(pageID: "main", title: "Home", controls: [
            ControlConfig(controlID: "newWindow", kind: .key, col: 0, row: 0, title: "New Window",
                          action: .keyboardShortcut(KeyboardShortcut(keyCode: 45, modifiers: [.command],
                                                                     bundleID: "com.googlecode.iterm2"))),
            ControlConfig(controlID: "copy", kind: .key, col: 1, row: 0, title: "Copy",
                          action: .keyboardShortcut(KeyboardShortcut(keyCode: 8, modifiers: [.command]))),
        ])])
        return HostCore(hostID: DeckCrypto.newHostID(), registry: DeviceRegistry(), config: config,
                        grid: Grid(columns: 5, rows: 3), app: AppInfo(name: "DeckHost", version: "0", build: "0"),
                        supportedActions: [.keyboardShortcut])
    }

    func testTargetAppIconReplacesTheCommandSymbol() {
        let core = makeCore()
        XCTAssertTrue(core.appsMissingIcons.contains("com.googlecode.iterm2"))
        let command = core.icons.iconHash(symbol: KeySymbols.command)
        // Until the app's icon is rendered, the key keeps the command symbol.
        XCTAssertEqual(core.controlStates()["newWindow"]?.iconHash, command)
        core.icons.setAppIcon(bundleID: "com.googlecode.iterm2", png: png)
        XCTAssertFalse(core.appsMissingIcons.contains("com.googlecode.iterm2"))
        let states = core.controlStates()
        XCTAssertEqual(states["newWindow"]?.iconHash, IconStore.hash(png))
        XCTAssertEqual(states["copy"]?.iconHash, command)
    }
}
