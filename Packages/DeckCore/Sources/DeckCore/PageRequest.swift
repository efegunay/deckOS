import Foundation

/// Swipe and page-dot taps on the iPad (protocol.md 7.3). A request, not an action: nothing
/// runs on the Mac and the host decides which page is shown (security.md K1).
public enum PageRequest {
    /// Declared by a host that accepts `page.request` (protocol.md 5.1).
    public static let capability = "pageRequest.v1"
    /// At most this many requests per second per connection; extra ones are dropped (protocol.md 2).
    public static let perSecond = 10
    public static let maxBytes = Limits.inputMessageBytes
}

public enum PageDirection: String, Codable, Sendable {
    case next, previous
}

/// Exactly one of `direction` or `pageID` (protocol.md 7.3).
public struct PageRequestBody: Codable, Equatable, Sendable {
    public var direction: PageDirection?
    public var pageID: String?

    public init(direction: PageDirection) {
        self.direction = direction
        self.pageID = nil
    }

    public init(pageID: String) {
        self.direction = nil
        self.pageID = pageID
    }

    /// Wire form, kept for tests of malformed bodies.
    init(direction: PageDirection?, pageID: String?) {
        self.direction = direction
        self.pageID = pageID
    }

    public var isWellFormed: Bool { (direction == nil) != (pageID == nil) }
}
