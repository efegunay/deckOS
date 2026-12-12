import XCTest
@testable import DeckCore

/// Claude and Codex page themes (protocol.md 7.6 "Page themes").
final class PageThemeTests: XCTestCase {
    func testThemeFromPageID() {
        XCTAssertEqual(PageTheme(pageID: "claude"), .claude)
        XCTAssertEqual(PageTheme(pageID: CodexPage.pageID), .codex)
        XCTAssertNil(PageTheme(pageID: "pano"))
        XCTAssertNil(PageTheme(pageID: "Claude"))
        XCTAssertNil(PageTheme(pageID: ""))
    }

    func testContrastFormula() {
        XCTAssertEqual(ThemePalette.contrast(0x000000, 0xFFFFFF), 21, accuracy: 0.01)
        XCTAssertEqual(ThemePalette.contrast(0x777777, 0x777777), 1, accuracy: 0.001)
        XCTAssertEqual(ThemePalette.contrast(0x767676, 0xFFFFFF), 4.54, accuracy: 0.01)
    }

    func testEveryRingHasColours() {
        for theme in PageTheme.allCases {
            for dark in [false, true] {
                let p = theme.palette(dark: dark)
                XCTAssertEqual(p.rings.count, TileRing.maxRings, "\(theme) dark=\(dark)")
                XCTAssertEqual(p.ringText.count, TileRing.maxRings, "\(theme) dark=\(dark)")
            }
        }
    }

    /// WCAG AA: text 4.5:1 on the card, rings, chart and dots 3:1 (1.4.3, 1.4.11).
    func testContrastOnCards() {
        for theme in PageTheme.allCases {
            for dark in [false, true] {
                let p = theme.palette(dark: dark)
                let card = dark ? ThemePalette.darkSurface : ThemePalette.lightSurface
                let name = "\(theme) dark=\(dark)"
                for c in p.ringText {
                    XCTAssertGreaterThanOrEqual(ThemePalette.contrast(c, card), 4.5, "\(name) \(String(c, radix: 16))")
                }
                for c in p.rings + [p.chart, p.running] {
                    XCTAssertGreaterThanOrEqual(ThemePalette.contrast(c, card), 3, "\(name) \(String(c, radix: 16))")
                }
                XCTAssertGreaterThanOrEqual(ThemePalette.contrast(p.keyText, p.keyFill), 4.5, name)
                // Keys sit on the page background (systemGroupedBackground).
                let page: UInt32 = dark ? 0x000000 : 0xF2F2F7
                XCTAssertGreaterThanOrEqual(ThemePalette.contrast(p.keyFill, page), 3, name)
            }
        }
    }

    func testPalettesDiffer() {
        XCTAssertNotEqual(PageTheme.claude.palette(dark: true), PageTheme.codex.palette(dark: true))
        XCTAssertNotEqual(PageTheme.claude.palette(dark: true), PageTheme.claude.palette(dark: false))
    }
}
