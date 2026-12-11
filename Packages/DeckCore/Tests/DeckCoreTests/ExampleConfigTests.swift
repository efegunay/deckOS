import XCTest
@testable import DeckCore

/// docs/examples/phonebox-config.json is what scripts/pano-layout.py writes (docs/config.md
/// "Phonebox layout"). The host must load it as it is, and each data source has one place.
final class ExampleConfigTests: XCTestCase {
    private func load() throws -> HostConfig {
        let url = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("docs/examples/phonebox-config.json")
        // The file is outside the package: CI has the whole checkout, a package-only mount does not.
        guard FileManager.default.fileExists(atPath: url.path) else {
            throw XCTSkip("\(url.path) not found: run from a full repo checkout (CI does)")
        }
        let config = try HostConfig.decode(try Data(contentsOf: url))
        try config.validate(grid: Grid(columns: 5, rows: 3))
        return config
    }

    func testPhoneboxExampleLoadsOnTheHostGrid() throws {
        let config = try load()
        XCTAssertEqual(config.pages.map(\.title), ["Home", "Claude", "Mac", "Music", "Deck", "Apps", "Audio"])
    }

    func testEachTileSourceHasOnePlaceExceptStackCards() throws {
        let config = try load()
        var count: [DashboardSource: Int] = [:]
        for page in config.pages {
            for control in page.controls {
                if let show = control.show { count[show, default: 0] += 1 }
            }
        }
        // Home's Smart Stack raises Now Playing and a waiting session (protocol.md 7.6 "Stack"); the
        // Music and Claude pages show them in full. Everything else has one place.
        let stackCards: Set<DashboardSource> = [.mediaNowPlaying, .claudeSessionList]
        for source in stackCards { XCTAssertEqual(count[source], 2, "\(source)") }
        XCTAssertEqual(count.filter { !stackCards.contains($0.key) && $0.value > 1 }.map(\.key), [])
        XCTAssertNil(count[.deckosConnection], "the top bar already shows the connection")
    }

    func testDeckHasNoPageKeys() throws {
        let config = try load()
        let deck = try XCTUnwrap(config.pages.first { $0.title == "Deck" })
        for control in deck.controls {
            if case .page? = control.action { XCTFail("page key on Deck: \(control.controlID)") }
        }
    }
}
