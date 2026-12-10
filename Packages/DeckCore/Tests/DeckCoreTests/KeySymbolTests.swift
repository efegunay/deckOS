import XCTest
@testable import DeckCore

final class KeySymbolTests: XCTestCase {
    private let png = Data([0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, 1, 2, 3])

    func testEveryActionKindButAppOpenHasASymbolFromTheFixedSet() {
        let actions: [Action] = [
            .openURL("https://example.com"), .appleShortcut(name: "x"), .mediaKey(.playPause),
            .systemMute, .systemVolume(step: 0.1), .mixrAppMute(appID: "a"), .mixrOutputVolume(step: nil),
            .mixrAppOutput(appID: "a", outputUID: nil), .page(.go(pageID: "p")), .page(.back),
            .system(.lockScreen), .system(.shutDown), .shell(command: "true"), .appleScript(source: "x"),
        ]
        for action in actions {
            let symbol = KeySymbols.symbol(for: action)
            XCTAssertNotNil(symbol, "\(action)")
            XCTAssertTrue(KeySymbols.all.contains(symbol!), "\(action)")
        }
        XCTAssertNil(KeySymbols.symbol(for: .openApp(bundleID: "com.apple.Safari")))
        XCTAssertNotEqual(KeySymbols.symbol(for: .mixrOutputMute, muted: true),
                          KeySymbols.symbol(for: .mixrOutputMute, muted: false))
    }

    func testStoreKeepsOnlyKnownSymbolsWithinTheSizeLimit() {
        var store = IconStore()
        XCTAssertFalse(store.setSymbolIcon(KeySymbol("trash", .red), png: png))
        XCTAssertFalse(store.setSymbolIcon(KeySymbols.lock, png: Data()))
        XCTAssertFalse(store.setSymbolIcon(KeySymbols.lock, png: Data(count: Limits.iconMaxBytes + 1)))
        XCTAssertTrue(store.setSymbolIcon(KeySymbols.lock, png: png))
        let hash = store.iconHash(symbol: KeySymbols.lock)
        XCTAssertEqual(hash, IconStore.hash(png))
        XCTAssertEqual(store.data(hash!), png)
        XCTAssertNil(store.iconHash(symbol: KeySymbols.sleep))
    }

    func testAppIconChangeKeepsBytesSharedWithASymbol() {
        var store = IconStore()
        store.setSymbolIcon(KeySymbols.lock, png: png)
        store.setAppIcon(bundleID: "a", png: png)
        store.setAppIcon(bundleID: "a", png: png + Data([9]))
        XCTAssertNotNil(store.data(IconStore.hash(png)))
    }

    func testConfigAndDynamicKeysCarryTheirSymbolOnceRendered() {
        let config = HostConfig(pages: [
            PageConfig(pageID: "main", title: "Ana", controls: [
                ControlConfig(controlID: "lock", kind: .key, col: 0, row: 0, title: "Kilit",
                              action: .system(.lockScreen)),
                ControlConfig(controlID: "safari", kind: .key, col: 1, row: 0, title: "Safari",
                              action: .openApp(bundleID: "com.apple.Safari")),
            ]),
            PageConfig(pageID: "apps", title: "Uygulamalar", controls: [], dynamic: .apps),
        ])
        let core = HostCore(hostID: DeckCrypto.newHostID(), registry: DeviceRegistry(), config: config,
                            grid: Grid(columns: 5, rows: 3),
                            app: AppInfo(name: "DeckHost", version: "0", build: "0"),
                            supportedActions: [.openApp, .system])
        XCTAssertNil(core.controlStates()["lock"]?.iconHash)
        for symbol in KeySymbols.all {
            XCTAssertTrue(core.icons.setSymbolIcon(symbol, png: png + Data(symbol.name.utf8)))
        }
        let states = core.controlStates()
        XCTAssertEqual(states["lock"]?.iconHash, core.icons.iconHash(symbol: KeySymbols.lock))
        // An app key without a rendered app icon does not fall back to a symbol.
        XCTAssertNil(states["safari"]?.iconHash)
        XCTAssertEqual(states[DynamicSlot.appsBack.controlID]?.iconHash,
                       core.icons.iconHash(symbol: KeySymbols.back))
    }

    func testMixrMuteKeyShowsMutedSymbolWhileMuted() {
        let config = HostConfig(pages: [
            PageConfig(pageID: "main", title: "Ana", controls: [
                ControlConfig(controlID: "mute", kind: .key, col: 0, row: 0, title: "Müzik sessiz",
                              action: .mixrAppMute(appID: "m")),
            ]),
        ])
        let core = HostCore(hostID: DeckCrypto.newHostID(), registry: DeviceRegistry(), config: config,
                            grid: Grid(columns: 5, rows: 3),
                            app: AppInfo(name: "DeckHost", version: "0", build: "0"),
                            supportedActions: [.mixrAppMute])
        for symbol in KeySymbols.all {
            core.icons.setSymbolIcon(symbol, png: png + Data(symbol.name.utf8))
        }
        core.mixr = MixrState(connected: true, apps: [MixrApp(appID: "m", name: "M", volume: 1, muted: false)])
        XCTAssertEqual(core.controlStates()["mute"]?.iconHash, core.icons.iconHash(symbol: KeySymbols.speaker))
        core.mixr = MixrState(connected: true, apps: [MixrApp(appID: "m", name: "M", volume: 1, muted: true)])
        XCTAssertEqual(core.controlStates()["mute"]?.iconHash,
                       core.icons.iconHash(symbol: KeySymbols.speakerMuted))
    }
}
