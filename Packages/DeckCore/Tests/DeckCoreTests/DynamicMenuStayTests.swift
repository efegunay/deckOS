import XCTest
@testable import DeckCore

/// Menus stay open after an action; only "Kapat" goes back (protocol.md 7.5).
extension DynamicPagesTests {
    func testAppMenuStaysOpenAfterFrontAndMove() {
        let core = makeCore()
        let (host, remote) = connected(core)
        tap("toApps", host, remote)
        tap(DynamicSlot.app(3).controlID, host, remote)
        XCTAssertEqual(remote.view?.layout.currentPageID, DynamicLayout.appMenuPageID)

        let front = tap(DynamicSlot.appMenuFront.controlID, host, remote)
        guard case .runDynamic(.app(.activate(chrome)), _)? = front.host.first else { return XCTFail("\(front.host)") }
        XCTAssertFalse(front.sent.contains { if case .pageShow = $0 { return true }; return false })
        XCTAssertEqual(remote.view?.layout.currentPageID, DynamicLayout.appMenuPageID, "front stays")

        let move = tap(DynamicSlot.appMenuDisplay(0).controlID, host, remote)
        guard case .runDynamic(.app(.moveWindows(chrome, to: lg)), _)? = move.host.first else {
            return XCTFail("\(move.host)")
        }
        XCTAssertEqual(remote.view?.layout.currentPageID, DynamicLayout.appMenuPageID, "move stays")

        // A second move from the same menu still acts on the same app.
        let again = tap(DynamicSlot.appMenuDisplay(1).controlID, host, remote)
        guard case .runDynamic(.app(.moveWindows(chrome, to: builtin)), _)? = again.host.first else {
            return XCTFail("\(again.host)")
        }
        XCTAssertEqual(state(remote, .appMenuTitle)?.title, "Chrome")

        // "‹ Geri" still returns to the apps page.
        tap(DynamicSlot.appMenuBack.controlID, host, remote)
        XCTAssertEqual(remote.view?.layout.currentPageID, "apps")
    }

    func testQuitStillGoesBack() {
        let core = makeCore()
        let (host, remote) = connected(core)
        tap("toApps", host, remote)
        tap(DynamicSlot.app(3).controlID, host, remote)
        let quit = tap(DynamicSlot.appMenuQuit.controlID, host, remote)
        guard case .runDynamic(.app(.quit(chrome)), _)? = quit.host.first else { return XCTFail("\(quit.host)") }
        XCTAssertEqual(remote.view?.layout.currentPageID, "apps", "quit closes the menu")
    }

    func testAudioMenuStaysOpenAfterOutputPick() {
        let core = makeCore()
        core.mixr = mixr([MixrApp(appID: "com.apple.Music", name: "Müzik", bundleID: "com.apple.Music",
                                  volume: 0.3, muted: false)])
        let (host, remote) = connected(core)
        tap("toAudio", host, remote)
        tap(DynamicSlot.audioMenu(0).controlID, host, remote)
        let pick = tap(DynamicSlot.audioMenuDevice(2).controlID, host, remote)
        guard case .runDynamic(.mixr(.mixrAppOutput("com.apple.Music", "hp"), _), _)? = pick.host.first
        else { return XCTFail("\(pick.host)") }
        XCTAssertEqual(remote.view?.layout.currentPageID, DynamicLayout.audioMenuPageID, "output pick stays")
    }
}
