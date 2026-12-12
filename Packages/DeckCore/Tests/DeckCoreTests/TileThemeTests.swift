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
}
