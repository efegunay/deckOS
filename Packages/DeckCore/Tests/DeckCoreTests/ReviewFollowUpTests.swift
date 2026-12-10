import XCTest
@testable import DeckCore

final class ReviewFollowUpTests: XCTestCase {
    // protocol.md 3: a bad body still lets the host answer with `re`.
    func testHeaderSurvivesBadBody() throws {
        let data = Data(#"{"type":"input","id":5,"body":{}}"#.utf8)
        XCTAssertThrowsError(try WireCoding.decode(data))
        let header = try EnvelopeHeader.decode(data)
        XCTAssertEqual(header.id, 5)
        XCTAssertEqual(header.messageType, .input)
    }

    // K8: an imported file cannot turn off "confirm on Mac" for irreversible actions.
    func testImportRestoresConfirmForIrreversibleActions() throws {
        let config = try HostConfig.decode(Data("""
        {"schemaVersion":1,"pages":[{"pageID":"p","title":"A","controls":[
          {"controlID":"s","kind":"key","col":0,"row":0,"confirmOnMac":false,
           "action":{"type":"system","action":"shutDown"}},
          {"controlID":"l","kind":"key","col":1,"row":0,"confirmOnMac":false,
           "action":{"type":"system","action":"lockScreen"}}]}]}
        """.utf8))
        XCTAssertEqual(config.control(id: "s")?.confirmOnMac, false)
        let imported = config.preparedForImport()
        XCTAssertEqual(imported.control(id: "s")?.confirmOnMac, true)
        XCTAssertEqual(imported.control(id: "l")?.confirmOnMac, false)
    }
}
