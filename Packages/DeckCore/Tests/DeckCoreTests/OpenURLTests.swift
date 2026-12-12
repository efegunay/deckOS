import XCTest
@testable import DeckCore

/// `url.open` address rule (security.md 5.18).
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
    }
}
