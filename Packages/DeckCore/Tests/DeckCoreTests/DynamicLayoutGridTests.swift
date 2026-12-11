import XCTest
@testable import DeckCore

/// Dynamic page layouts without "‹ Back" (protocol.md 7.5): every spanned cell inside the grid,
/// no two controls on one cell, on every grid size the host supports.
final class DynamicLayoutGridTests: XCTestCase {
    func testLayoutsFillTheGridWithoutOverlapOnSupportedSizes() {
        for (cols, rows) in [(3, 3), (4, 3), (5, 3), (4, 4), (6, 4)] {
            let grid = Grid(columns: cols, rows: rows)
            XCTAssertTrue(DynamicLayout.supports(grid))
            for kind in [DynamicPageKind.apps, .audio] {
                for menu in [false, true] {
                    var cells = Set<Int>()
                    for (_, c) in DynamicLayout.slots(kind, menu: menu, grid: grid) {
                        XCTAssertTrue(c.col >= 0 && c.row >= 0 && c.col + c.colSpan <= cols
                                          && c.row + c.rowSpan <= rows, "\(cols)x\(rows) \(c.controlID)")
                        for r in c.row..<(c.row + c.rowSpan) {
                            for col in c.col..<(c.col + c.colSpan) {
                                XCTAssertTrue(cells.insert(r * cols + col).inserted,
                                              "\(cols)x\(rows) overlap at \(c.controlID)")
                            }
                        }
                    }
                }
            }
        }
    }

    func testOnlyMenusHaveABackKey() {
        let grid = Grid(columns: 5, rows: 3)
        let ids = { (kind: DynamicPageKind, menu: Bool) in
            DynamicLayout.slots(kind, menu: menu, grid: grid).map(\.1.controlID)
        }
        XCTAssertFalse(ids(.apps, false).contains { $0.hasSuffix(".back") })
        XCTAssertFalse(ids(.audio, false).contains { $0.hasSuffix(".back") })
        XCTAssertEqual(ids(.apps, true).last, DynamicSlot.appMenuBack.controlID)
        XCTAssertEqual(ids(.audio, true).last, DynamicSlot.audioMenuBack.controlID)
        let apps = DynamicLayout.slots(.apps, menu: false, grid: grid)
        XCTAssertEqual(apps.filter { if case .app = $0.0 { return true }; return false }.count, 14)
        let master = DynamicLayout.slots(.audio, menu: false, grid: grid).first { $0.0 == .audioMaster }?.1
        XCTAssertEqual(master?.col, 4)
        XCTAssertEqual(master?.rowSpan, 2)
    }
}

/// A config "‹ Back" key after swipes returns to the page swiped from (protocol.md 7.3, config.md).
extension DynamicPagesTests {
    func testConfigBackKeyAfterSwipeReturnsToTheSwipedFromPage() {
        let config = HostConfig(pages: [
            PageConfig(pageID: "main", title: "Home", controls: []),
            PageConfig(pageID: "apps", title: "Apps", controls: [], dynamic: .apps),
            PageConfig(pageID: "extra", title: "Extra", controls: [
                ControlConfig(controlID: "extraBack", kind: .key, col: 0, row: 0, action: .page(.back)),
            ]),
        ])
        let core = HostCore(hostID: DeckCrypto.newHostID(), registry: DeviceRegistry(), config: config, grid: grid,
                            app: AppInfo(name: "DeckHost", version: "0", build: "0"),
                            supportedActions: HostCore.mixrActions.union([.openApp]))
        let (host, remote) = connected(core)
        deliver(remote.requestPage(PageRequestBody(direction: .next)), host, remote)
        deliver(remote.requestPage(PageRequestBody(direction: .next)), host, remote)
        XCTAssertEqual(remote.view?.layout.currentPageID, "extra")
        tap("extraBack", host, remote)
        XCTAssertEqual(remote.view?.layout.currentPageID, "apps", "history has the swiped pages")
    }
}
