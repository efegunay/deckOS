import XCTest
@testable import DeckCore

final class MessageCodingTests: XCTestCase {
    private func decode(_ json: String) throws -> Envelope {
        try WireCoding.decode(Data(json.utf8))
    }

    private func roundTrip(_ envelope: Envelope, file: StaticString = #filePath, line: UInt = #line) throws {
        let data = try WireCoding.encode(envelope)
        XCTAssertEqual(try WireCoding.decode(data), envelope, file: file, line: line)
    }

    // protocol.md 5.1 example, remote side.
    func testDecodesRemoteHelloFromProtocolDoc() throws {
        let env = try decode("""
        { "type": "hello", "id": 1, "body": {
          "protocol": { "min": 1, "max": 1 },
          "app": { "name": "DeckRemote", "version": "0.1.0", "build": "12" },
          "role": "remote",
          "device": { "kind": "ipad", "name": "Efe'nin iPad'i",
                      "screen": { "width": 1180, "height": 820, "scale": 2 } },
          "capabilities": ["fader", "rotary", "icons.v1"]
        } }
        """)
        XCTAssertEqual(env.id, 1)
        guard case .hello(let hello) = env.message else { return XCTFail("not hello") }
        XCTAssertEqual(hello.protocol, VersionRange(min: 1, max: 1))
        XCTAssertEqual(hello.role, .remote)
        XCTAssertEqual(hello.device?.screen?.width, 1180)
        XCTAssertEqual(hello.capabilities, ["fader", "rotary", "icons.v1"])
    }

    func testHostHelloRoundTrip() throws {
        try roundTrip(Envelope(re: 1, .hello(HelloBody(
            selected: 1, hostID: "abc", app: AppInfo(name: "DeckHost", version: "0.1.0", build: "1"),
            role: .host, capabilities: ["icons.v1"]))))
    }

    func testUnknownFieldsAreIgnored() throws {
        let env = try decode(#"{"type":"ping","id":3,"future":true,"body":{"x":1}}"#)
        XCTAssertEqual(env.message, .ping)
        XCTAssertEqual(env.id, 3)
    }

    func testUnknownTypeDecodesAsUnknown() throws {
        let env = try decode(#"{"type":"config.edit","id":9,"body":{"command":"rm -rf"}}"#)
        XCTAssertEqual(env.message, .unknown(type: "config.edit"))
        XCTAssertEqual(env.type.hostHandlingFromRemote(authenticated: true), .reject(.unknownType))
        XCTAssertEqual(env.type.hostHandlingFromRemote(authenticated: false), .close)
    }

    func testMissingBodyIsRejected() {
        XCTAssertThrowsError(try decode(#"{"type":"ping","id":1}"#))
    }

    func testErrorBodyKeepsUnknownCodes() throws {
        let env = try decode(#"{"type":"error","re":42,"body":{"code":"brand_new","message":"x"}}"#)
        guard case .error(let body) = env.message else { return XCTFail("not error") }
        XCTAssertEqual(body.code.rawValue, "brand_new")
        XCTAssertEqual(env.re, 42)
        try roundTrip(Envelope(re: 1, .error(ErrorBody(code: .versionUnsupported,
                                                       host: VersionRange(min: 2, max: 3)))))
    }

    func testEmptyBodyMessagesEncodeEmptyObject() throws {
        let json = String(decoding: try WireCoding.encode(Envelope(id: 5, .authOK)), as: UTF8.self)
        XCTAssertEqual(json, #"{"body":{},"id":5,"type":"auth.ok"}"#)
    }

    func testAllBodiesRoundTrip() throws {
        let layout = Layout(grid: Grid(columns: 5, rows: 3),
                            pages: [PageLayout(pageID: "p1", title: "Ana", controls: [
                                ControlLayout(controlID: "c1", kind: .key, col: 0, row: 0)])],
                            currentPageID: "p1")
        let messages: [Message] = [
            .pairRequest(PairRequestBody(hostID: "h", deviceName: "iPad", publicKey: "pk",
                                         proof: "pr", signature: "sig")),
            .pairAccept(PairAcceptBody(deviceID: "d")),
            .authChallenge(AuthChallengeBody(nonce: "n")),
            .authResponse(AuthResponseBody(deviceID: "d", signature: "s")),
            .snapshot(SnapshotBody(epoch: "e", layoutRevision: 7, layout: layout,
                                   states: ["c1": ControlState(title: "Spotify", value: 0.4, enabled: true)])),
            .statePatch(StatePatchBody(epoch: "e", revision: 2,
                                       changes: ["c1": ControlStatePatch(value: .set(0.55), badge: .delete)])),
            .pageShow(PageShowBody(pageID: "p1", revision: 3)),
            .input(InputBody(layoutRevision: 7, controlID: "c1", event: .key(.down), t: 1.5)),
            .input(InputBody(layoutRevision: 7, controlID: "f1", event: .fader(phase: .change, value: 0.25), t: 2)),
            .input(InputBody(layoutRevision: 7, controlID: "r1", event: .rotary(delta: -3), t: 3)),
            .iconRequest(IconRequestBody(hashes: ["ab12"])),
            .iconData(IconDataBody(hash: "ab12", mime: "image/png", data: "AAAA")),
            .resync(ResyncBody(lastRevision: 4)),
            .ping, .pong, .authOK,
        ]
        for (i, m) in messages.enumerated() {
            try roundTrip(Envelope(id: i, m))
        }
    }

    // protocol.md 6 example.
    func testDecodesInputFromProtocolDoc() throws {
        let env = try decode("""
        { "type": "input", "id": 57, "body": {
          "layoutRevision": 7, "controlID": "6F1C", "kind": "key", "event": "down", "t": 12345.678 } }
        """)
        XCTAssertEqual(env.message, .input(InputBody(layoutRevision: 7, controlID: "6F1C",
                                                     event: .key(.down), t: 12345.678)))
    }

    func testFaderInputWithoutValueIsRejected() {
        XCTAssertThrowsError(try decode("""
        {"type":"input","body":{"layoutRevision":1,"controlID":"f","kind":"fader","phase":"change","t":0}}
        """))
    }

    func testNonNumberFaderValueIsRejected() {
        XCTAssertThrowsError(try decode("""
        {"type":"input","body":{"layoutRevision":1,"controlID":"f","kind":"fader","phase":"change","value":"NaN","t":0}}
        """))
    }

    func testNaNCannotBeEncoded() {
        let env = Envelope(.input(InputBody(layoutRevision: 1, controlID: "f",
                                            event: .fader(phase: .change, value: .nan), t: 0)))
        XCTAssertThrowsError(try WireCoding.encode(env))
    }

    func testSnapshotFromProtocolDocDecodes() throws {
        let env = try decode("""
        { "type": "snapshot", "body": {
          "epoch": "k3j9", "revision": 1, "layoutRevision": 7,
          "layout": { "grid": { "columns": 5, "rows": 3 },
            "pages": [ { "pageID": "p", "title": "Ana",
              "controls": [ { "controlID": "c", "kind": "key", "col": 0, "row": 0, "colSpan": 1, "rowSpan": 1 } ] } ],
            "currentPageID": "p" },
          "states": { "c": { "title": "Spotify", "iconHash": "ab12", "value": 0.4, "badge": null, "enabled": true } }
        } }
        """)
        guard case .snapshot(let s) = env.message else { return XCTFail("not snapshot") }
        XCTAssertEqual(s.layout.controlKinds, ["c": .key])
        XCTAssertEqual(s.states["c"], ControlState(title: "Spotify", iconHash: "ab12", value: 0.4, enabled: true))
    }

    func testVersionNegotiation() {
        XCTAssertEqual(DeckProtocol.negotiate(local: .init(min: 1, max: 2), remote: .init(min: 1, max: 1)), 1)
        XCTAssertEqual(DeckProtocol.negotiate(local: .init(min: 1, max: 3), remote: .init(min: 2, max: 5)), 3)
        XCTAssertNil(DeckProtocol.negotiate(local: .init(min: 1, max: 1), remote: .init(min: 2, max: 2)))
    }
}
