import XCTest
@testable import DeckCore

/// Without Mixr on the Mac the audio page and Mixr controls are left out (protocol.md 7.5, 9.1).
extension DynamicPagesTests {
    private func pageIDs(_ remote: RemoteSession) -> [String] {
        remote.view?.layout.pages.map(\.pageID) ?? []
    }

    private func hostChanged(_ core: HostCore, _ host: HostConnection, _ remote: RemoteSession) {
        for case .send(let d) in host.hostChanged(previous: core.config) { _ = remote.receive(d, now: 1) }
    }

    func testNoMixrLeavesOutTheAudioPageAndItsMenu() {
        let core = makeCore()
        let withMixr = core.layout().pages.map(\.pageID)
        XCTAssertTrue(withMixr.contains("audio"))
        XCTAssertTrue(withMixr.contains(DynamicLayout.menuPage(.audio, grid: grid).pageID))
        let revision = core.layoutRevision
        core.mixrInstalled = false
        XCTAssertEqual(core.layoutRevision, revision + 1)
        let without = core.layout().pages.map(\.pageID)
        XCTAssertFalse(without.contains("audio"))
        XCTAssertFalse(without.contains(DynamicLayout.menuPage(.audio, grid: grid).pageID))
        XCTAssertTrue(without.contains("apps"), "other dynamic pages stay")
        // Setting the same value again changes nothing.
        core.mixrInstalled = false
        XCTAssertEqual(core.layoutRevision, revision + 1)
        // The config itself keeps the page: it comes back with Mixr.
        XCTAssertTrue(core.config.pages.contains { $0.pageID == "audio" })
        core.mixrInstalled = true
        XCTAssertEqual(core.layout().pages.map(\.pageID), withMixr)
    }

    func testRemoteOnTheAudioPageFallsBackWhenMixrGoes() {
        let core = makeCore()
        let (host, remote) = connected(core)
        tap("toAudio", host, remote)
        XCTAssertEqual(remote.view?.layout.currentPageID, "audio")
        core.mixrInstalled = false
        hostChanged(core, host, remote)
        XCTAssertFalse(pageIDs(remote).contains("audio"))
        XCTAssertEqual(remote.view?.layout.currentPageID, "main")
        // A page key or a dot to it does nothing now.
        tap("toAudio", host, remote)
        XCTAssertEqual(remote.view?.layout.currentPageID, "main")
        deliver(remote.requestPage(PageRequestBody(pageID: "audio")), host, remote)
        XCTAssertEqual(remote.view?.layout.currentPageID, "main")
        core.mixrInstalled = true
        hostChanged(core, host, remote)
        XCTAssertTrue(pageIDs(remote).contains("audio"))
    }

    func testNoMixrHidesMixrControls() throws {
        var config = config()
        config.pages[0].controls.append(ControlConfig(controlID: "vol", kind: .fader, col: 2, row: 0,
                                                      action: .mixrOutputVolume(step: nil)))
        let core = makeCore()
        core.replaceConfig(config)
        XCTAssertNotEqual(core.controlStates()["vol"]?.hidden, true)
        core.mixrInstalled = false
        XCTAssertEqual(core.controlStates()["vol"]?.hidden, true)
        XCTAssertEqual(core.controlStates()["vol"]?.enabled, false, "old remotes grey it out")
        XCTAssertNotEqual(core.controlStates()["toApps"]?.hidden, true, "other keys stay")
    }

    func testAutoPageRuleToTheAudioPageWaitsForMixr() {
        var config = config()
        config.autoPages = [AutoPageRule(when: .appFront, app: "us.zoom.xos", page: "audio")]
        let core = makeCore()
        core.replaceConfig(config)
        core.frontmostBundleID = "us.zoom.xos"
        XCTAssertEqual(core.autoPageTarget, "audio")
        core.mixrInstalled = false
        XCTAssertNil(core.autoPageTarget)
    }

    func testNextKeySkipsTheLeftOutAudioPage() {
        let pages = [
            PageConfig(pageID: "main", title: "Home", controls: [
                ControlConfig(controlID: "next", kind: .key, col: 0, row: 0, action: .page(.next)),
                ControlConfig(controlID: "prev", kind: .key, col: 1, row: 0, action: .page(.previous)),
            ]),
            PageConfig(pageID: "audio", title: "Audio", controls: [], dynamic: .audio),
            PageConfig(pageID: "last", title: "Last", controls: [
                ControlConfig(controlID: "back", kind: .key, col: 0, row: 0, action: .page(.previous)),
            ]),
        ]
        let core = makeCore()
        core.replaceConfig(HostConfig(pages: pages))
        core.mixrInstalled = false
        let (host, remote) = connected(core)
        tap("next", host, remote)
        XCTAssertEqual(remote.view?.layout.currentPageID, "last")
        tap("back", host, remote)
        XCTAssertEqual(remote.view?.layout.currentPageID, "main")
        // With Mixr the walk includes it again.
        core.mixrInstalled = true
        hostChanged(core, host, remote)
        tap("next", host, remote)
        XCTAssertEqual(remote.view?.layout.currentPageID, "audio")
    }

    func testReloadWithoutMixrKeepsTheRevisionWhenNothingChanged() {
        let core = makeCore()
        core.mixrInstalled = false
        let revision = core.layoutRevision
        core.replaceConfig(core.config)
        XCTAssertEqual(core.layoutRevision, revision)
    }
}
