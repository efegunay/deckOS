import XCTest
@testable import DeckCore

/// `ControlState.theme` (protocol.md 7.6 "Page themes"): the AI ring tiles carry their AI's theme
/// so a remote draws them in its colours on any page, Home too.
final class TileThemeTests: XCTestCase {
    private func state(_ source: DashboardSource) -> ControlState {
        DashboardState(now: 1_000).state(for: source, title: nil, overVPN: false, pairedDevices: 0)
    }

    func testRingTilesNameTheirAI() {
        XCTAssertEqual(state(.claudeRings).theme, "claude")
        XCTAssertEqual(state(.codexRings).theme, "codex")
        XCTAssertNotNil(state(.claudeRings).theme.flatMap(PageTheme.init(rawValue:)))
        XCTAssertNil(state(.homeNeedsYou).theme)
        XCTAssertNil(state(.weather).theme)
    }

    func testThemeTravelsInSnapshotsAndPatches() throws {
        let themed = ControlState(title: "Claude", subtitle: "Waiting for data", theme: "claude")
        let data = try JSONEncoder().encode(themed)
        XCTAssertTrue(String(decoding: data, as: UTF8.self).contains(#""theme":"claude""#))
        XCTAssertEqual(try JSONDecoder().decode(ControlState.self, from: data), themed)

        let plain = ControlState(title: "Claude", subtitle: "Waiting for data")
        let patch = ControlStatePatch(diff: plain, themed)
        XCTAssertEqual(plain.applying(patch), themed)
        let wire = try JSONDecoder().decode(ControlStatePatch.self, from: JSONEncoder().encode(patch))
        XCTAssertEqual(plain.applying(wire), themed)
        // A state without a theme sends no key: older remotes see nothing new.
        XCTAssertFalse(String(decoding: try JSONEncoder().encode(plain), as: UTF8.self).contains("theme"))
    }

    func testHostSendsTheThemeForRingsOnHome() {
        let core = HostCore(hostID: DeckCrypto.newHostID(), registry: DeviceRegistry(), config: HostConfig(pages: [
            PageConfig(pageID: "ana", title: "Home", controls: [
                ControlConfig(controlID: "rings", kind: .key, col: 0, row: 0, colSpan: 2, show: .claudeRings),
                ControlConfig(controlID: "codex", kind: .key, col: 2, row: 0, colSpan: 2, show: .codexRings),
                ControlConfig(controlID: "cpu", kind: .key, col: 4, row: 0, show: .macCPU),
            ]),
        ]), grid: Grid(columns: 5, rows: 3), app: AppInfo(name: "DeckHost", version: "0", build: "0"))
        let states = core.controlStates()
        XCTAssertEqual(states["rings"]?.theme, "claude")
        XCTAssertEqual(states["codex"]?.theme, "codex")
        XCTAssertNil(states["cpu"]?.theme)
    }
}
