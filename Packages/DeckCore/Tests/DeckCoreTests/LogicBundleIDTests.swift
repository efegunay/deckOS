import XCTest
@testable import DeckCore

/// The newer Logic Pro app (Creator Studio) has its own bundle ID; the page opens for either one.
final class LogicBundleIDTests: XCTestCase {
    let grid = Grid(columns: 5, rows: 3)

    private func core() throws -> HostCore {
        let base = HostConfig(pages: [PageConfig(pageID: "home", title: "Home", controls: []),
                                      PageConfig(pageID: "deck", title: "Deck", controls: [])])
        return HostCore(hostID: "h", registry: DeviceRegistry(),
                        config: try base.applying(.addTemplate(.logicMixer), grid: grid), grid: grid,
                        app: AppInfo(name: "t", version: "1", build: "1"), supportedActions: [.midiCC])
    }

    func testBothBundleIDsOpenTheAppTab() throws {
        XCTAssertEqual(DynamicPageKind.logic.appBundleIDs, ["com.apple.logic10", "com.apple.mobilelogic"])
        XCTAssertEqual(DynamicPageKind.ableton.appBundleIDs, [AbletonLive.bundleID])
        XCTAssertEqual(DynamicPageKind.apps.appBundleIDs, [])
        for id in LogicPro.bundleIDs {
            let core = try core()
            let page = core.config.pages[2].pageID
            XCTAssertNil(core.appTabPageID)
            core.frontmostBundleID = id
            XCTAssertEqual(core.appTabPageID, page, id)
            XCTAssertTrue(core.appsMissingIcons.isSuperset(of: LogicPro.bundleIDs))
        }
    }

    func testNewLogicKeepsTheStateWhileRunning() throws {
        let core = try core()
        _ = core.receiveLogic(MIDIPackets.packets([0xD0, 0x05]).flatMap { $0 }, now: 1)
        XCTAssertTrue(core.logic.connected)
        let app = RunningApp(pid: 1, bundleID: "com.apple.mobilelogic", name: "Logic Pro")
        core.desktop = DesktopState(apps: [app])
        XCTAssertFalse(core.expireLogic())
        core.desktop = DesktopState(apps: [RunningApp(pid: 2, bundleID: "com.apple.finder", name: "Finder")])
        XCTAssertTrue(core.expireLogic())
    }
}
