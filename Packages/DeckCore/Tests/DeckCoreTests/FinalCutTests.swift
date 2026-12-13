import XCTest
@testable import DeckCore

final class FinalCutTests: XCTestCase {
    let grid = Grid(columns: 5, rows: 3)
    let app = AppInfo(name: "DeckHost", version: "0.1.0", build: "1")

    func testPageRecognizesBothFinalCutEditionsAndNoOtherApp() throws {
        let base = HostConfig(pages: [PageConfig(pageID: "home", title: "Home", controls: [])])
        let config = try base.applying(.addTemplate(.finalCut), grid: grid)
        XCTAssertThrowsError(try config.applying(.addTemplate(.finalCut), grid: grid))
        XCTAssertEqual(try HostConfig.decode(config.encoded()), config)
        let page = try XCTUnwrap(config.layout(grid: grid).pages.last)
        XCTAssertEqual(page.app, true)
        XCTAssertEqual(Set(page.controls.map(\.controlID)),
                       Set(FinalCutKey.allCases.map { DynamicSlot.finalCut($0).controlID }))
        let core = HostCore(hostID: DeckCrypto.newHostID(), registry: DeviceRegistry(), config: config, grid: grid,
                            app: app, supportedActions: [.keyboardShortcut])
        for bundle in ["com.apple.FinalCut", "com.apple.FinalCutApp"] {
            core.frontmostBundleID = bundle
            XCTAssertEqual(core.appTabPageID, page.pageID)
            XCTAssertTrue(core.dynamicControl(.finalCut(.blade), view: DynamicView()).isRunnable)
        }
        core.grantedPermissions.remove(.accessibility)
        XCTAssertFalse(core.dynamicControl(.finalCut(.blade), view: DynamicView()).isRunnable)
        core.grantedPermissions.insert(.accessibility)
        core.frontmostBundleID = "com.apple.TextEdit"
        XCTAssertNil(core.appTabPageID)
        XCTAssertFalse(core.dynamicControl(.finalCut(.blade), view: DynamicView()).isRunnable)
    }

    func testJogUsesOneOrTenFramesWithAWrapAndRateLimit() {
        var jog = FinalCutJog(angle: 3.10, now: 5)
        XCTAssertEqual(jog.move(angle: -3.02, now: 5.14), .nextFrame)
        XCTAssertNil(jog.move(angle: -2.95, now: 5.15))
        XCTAssertNil(jog.move(angle: -2.88, now: 5.16))
        XCTAssertEqual(jog.move(angle: -2.86, now: 5.25), .nextFrame)
        XCTAssertEqual(jog.move(angle: -2.25, now: 5.28), nil)
        XCTAssertEqual(jog.move(angle: -1.45, now: 5.32), .forwardTen)
        var backward = FinalCutJog(angle: -3.1, now: 10)
        XCTAssertEqual(backward.move(angle: 2.8, now: 10.01), .backTen)
        XCTAssertNil(backward.move(angle: .nan, now: 11))
    }

    func testFixedFrameAndEditBindings() {
        XCTAssertEqual(FinalCutKey.nextFrame.shortcut, KeyboardShortcut(keyCode: 124, modifiers: []))
        XCTAssertEqual(FinalCutKey.backTen.shortcut, KeyboardShortcut(keyCode: 123, modifiers: [.shift]))
        XCTAssertEqual(FinalCutKey.blade.shortcut, KeyboardShortcut(keyCode: 11, modifiers: [.command]))
        XCTAssertEqual(FinalCutKey.previousMarker.shortcut, KeyboardShortcut(keyCode: 41, modifiers: [.control]))
    }
}

extension DynamicPagesTests {
    func testFinalCutCommandRequiresTheShownPageAndFrontmostFinalCut() throws {
        let config = try config().applying(.addTemplate(.finalCut), grid: grid)
        let core = HostCore(hostID: DeckCrypto.newHostID(), registry: DeviceRegistry(), config: config, grid: grid,
                            app: remoteApp, supportedActions: [.keyboardShortcut])
        core.frontmostBundleID = "com.apple.FinalCutApp"
        let (host, remote) = connected(core)
        let control = DynamicSlot.finalCut(.blade).controlID
        let frame = try WireCoding.encode(Envelope(id: 22, .input(InputBody(
            layoutRevision: core.layoutRevision, controlID: control, event: .key(.down), t: 1))))
        func accepts(_ output: [HostOutput]) -> Bool {
            output.contains { if case .runDynamic(.finalCut(.blade), inputID: 22) = $0 { return true }; return false }
        }
        XCTAssertFalse(accepts(host.receive(frame, now: 1)))
        let pageID = try XCTUnwrap(core.appTabPageID)
        _ = deliver(remote.requestPage(PageRequestBody(pageID: pageID)), host, remote)
        XCTAssertEqual(remote.view?.layout.currentPageID, pageID)
        XCTAssertTrue(accepts(host.receive(frame, now: 1.1)))
        core.frontmostBundleID = "com.apple.TextEdit"
        XCTAssertFalse(accepts(host.receive(frame, now: 1.2)))
        core.frontmostBundleID = "com.apple.FinalCut"
        core.grantedPermissions.remove(.accessibility)
        XCTAssertFalse(accepts(host.receive(frame, now: 1.3)))
    }
}
