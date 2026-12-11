import XCTest
@testable import DeckCore

/// Push-to-talk press id (`holdID`, protocol.md 9.2, security.md 8): a renewal names its press so
/// Mixr never reopens the microphone for a press it already ended (review B2).
final class MixrHoldIDTests: XCTestCase {
    private func text(_ request: MixrRequest, id: Int = 1) -> String {
        String(decoding: request.line(id: id), as: UTF8.self)
    }

    func testLeaseCarriesThePressID() {
        XCTAssertEqual(text(.inputSetMuted(muted: false, holdSeconds: 3, holdID: 7), id: 5),
                       #"{"body":{"holdID":7,"holdSeconds":3,"muted":false},"id":5,"type":"input.setMuted"}"# + "\n")
    }

    func testPressIDOnlyGoesWithALease() {
        XCTAssertEqual(text(.inputSetMuted(muted: true, holdSeconds: 3, holdID: 7)),
                       #"{"body":{"muted":true},"id":1,"type":"input.setMuted"}"# + "\n")
        XCTAssertEqual(text(.inputSetMuted(muted: false, holdSeconds: nil, holdID: 7)),
                       #"{"body":{"muted":false},"id":1,"type":"input.setMuted"}"# + "\n")
    }

    func testPressIDIsNeverNegative() {
        XCTAssertTrue(text(.inputSetMuted(muted: false, holdSeconds: 3, holdID: -4)).contains(#""holdID":0"#))
    }

    func testWithoutPressIDTheLineIsUnchanged() {
        XCTAssertEqual(MixrRequest.inputSetMuted(muted: false, holdSeconds: 3),
                       .inputSetMuted(muted: false, holdSeconds: 3, holdID: nil))
        XCTAssertFalse(text(.inputSetMuted(muted: false, holdSeconds: 3)).contains("holdID"))
    }
}
