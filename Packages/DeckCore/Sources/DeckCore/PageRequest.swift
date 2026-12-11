import Foundation

/// Swipe and page-dot taps on the iPad (protocol.md 7.3). A request, not an action: nothing
/// runs on the Mac and the host decides which page is shown (security.md K1).
public enum PageRequest {
    /// Declared by a host that accepts `page.request` (protocol.md 5.1).
    public static let capability = "pageRequest.v1"
    /// Declared by a host that accepts `page.request { "pin": … }` (protocol.md 7.3 "Sabitleme").
    public static let pinCapability = "pagePin.v1"
    /// At most this many requests per second per connection; extra ones are dropped (protocol.md 2).
    public static let perSecond = 10
    public static let maxBytes = Limits.inputMessageBytes
}

public enum PageDirection: String, Codable, Sendable {
    case next, previous
}

/// Exactly one of `direction`, `pageID` or `pin` (protocol.md 7.3).
public struct PageRequestBody: Codable, Equatable, Sendable {
    public var direction: PageDirection?
    public var pageID: String?
    /// `true`: the host stops moving this connection by itself (automatic pages, idle return)
    /// until `false` or the connection ends. Changes no page (protocol.md 7.3 "Sabitleme").
    public var pin: Bool?

    public init(direction: PageDirection) {
        self.direction = direction
    }

    public init(pageID: String) {
        self.pageID = pageID
    }

    public init(pin: Bool) {
        self.pin = pin
    }

    /// Wire form, kept for tests of malformed bodies.
    init(direction: PageDirection?, pageID: String?, pin: Bool? = nil) {
        self.direction = direction
        self.pageID = pageID
        self.pin = pin
    }

    public var isWellFormed: Bool {
        [direction != nil, pageID != nil, pin != nil].filter { $0 }.count == 1
    }
}
