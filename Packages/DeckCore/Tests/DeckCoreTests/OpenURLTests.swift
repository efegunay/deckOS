import XCTest
@testable import DeckCore

/// `url.open` address rule (security.md 5.19).
final class OpenURLTests: XCTestCase {
    func testWebAndAppLinksAreAllowed() {
        for text in ["https://www.youtube.com/watch?v=dQw4w9WgXcQ", "http://example.com",
                     "HTTPS://Example.com/a", "mailto:a@example.com", "spotify:track:abc",
                     "x-apple.systempreferences:com.apple.preference.security"] {
            XCTAssertNotNil(Action.openableURL(text), text)
        }
    }

    func testFileAndMalformedAddressesAreRefused() {
        for text in ["", "file:///etc/passwd", "FILE:///Users", "youtube.com", "https://a b.com",
                     "https://a.com\n", "1http://a.com", "ht tp://a.com", "https:", ":foo",
                     "https://a.com/\u{7F}"] {
            XCTAssertNil(Action.openableURL(text), text)
        }
        XCTAssertNil(Action.openableURL("https://a.com/" + String(repeating: "a", count: 2048)))
        for text in ["https://a.com/\u{202E}gpj.exe", "https://a.com/\u{85}", "https://\u{200B}a.com",
                     "https://a.com/\u{A0}", "https://a.com/\u{FEFF}", "https://a.com/\u{AD}",
                     "https://a.com/\u{61C}", "https://a.com/\u{2060}"] {
            XCTAssertNil(Action.openableURL(text), text.debugDescription)
        }
    }

    func testImportAsksBeforeAppLinksOnly() {
        func control(_ id: String, _ url: String) -> ControlConfig {
            ControlConfig(controlID: id, kind: .key, col: 0, row: 0, action: .openURL(url))
        }
        let config = HostConfig(pages: [PageConfig(pageID: "p", title: "Home", controls: [
            control("web", "https://example.com"), control("mail", "mailto:a@b.c"),
            control("smb", "smb://host/share"), control("app", "vscode://x")])])
        let imported = config.preparedForImport().pages[0].controls
        XCTAssertEqual(imported.map(\.confirmOnMac), [false, false, true, true])
        XCTAssertTrue(imported.allSatisfy(\.enabled))
    }
}
