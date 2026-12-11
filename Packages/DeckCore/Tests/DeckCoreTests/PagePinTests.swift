import XCTest
@testable import DeckCore

/// "Stay on this page" from the iPad: `page.request { "pin": … }` (protocol.md 7.3 "Sabitleme",
/// security.md K1). The host stops its own moves for that connection; nothing runs on the Mac.
extension AutoPagesTests {
    private func pin(_ link: Link, _ on: Bool) {
        link.deliver(link.remote.requestPage(PageRequestBody(pin: on)))
    }

    func testPagePin_HostDeclaresPinAndRemoteSendsIt() {
        let link = Link(core(rules: []), app: app)
        XCTAssertTrue(link.remote.hostSupportsPagePin)
        pin(link, true)
        XCTAssertTrue(link.host.pinned)
        XCTAssertEqual(link.shown, [String](), "pinning changes no page")
        pin(link, false)
        XCTAssertFalse(link.host.pinned)
    }

    func testPagePin_PinnedConnectionIsNotMovedByRulesOrIdle() {
        let c = core(rules: [AutoPageRule(when: .appFront, app: "us.zoom.xos", page: "media")], idle: 1)
        let link = Link(c, app: app)
        link.tap("toHome")
        pin(link, true)
        c.frontmostBundleID = "us.zoom.xos"
        link.advance(to: 200)
        XCTAssertEqual(link.shown, ["home"], "no rule move, no idle return while pinned")
        XCTAssertEqual(link.host.shownPageID, "home")
        // The user can still change pages by hand.
        link.tap("toMain")
        XCTAssertEqual(link.shown, ["home", "main"])
        // Unpinned: the rule that holds moves the iPad once it is quiet.
        pin(link, false)
        link.advance(to: 210)
        XCTAssertEqual(link.shown, ["home", "main"], "the unpin counts as a touch")
        link.advance(to: 230)
        XCTAssertEqual(link.shown, ["home", "main", "media"])
    }

    func testPagePin_PinIsPerConnection() {
        let c = core(rules: [AutoPageRule(when: .appFront, app: "us.zoom.xos", page: "media")])
        let a = Link(c, app: app)
        let b = Link(c, app: app)
        pin(a, true)
        c.frontmostBundleID = "us.zoom.xos"
        a.advance(to: 30)
        b.advance(to: 30)
        XCTAssertEqual(a.shown, [String]())
        XCTAssertEqual(b.shown, ["media"])
    }

    func testPagePin_BodyNeedsExactlyOneField() {
        XCTAssertTrue(PageRequestBody(pin: true).isWellFormed)
        XCTAssertTrue(PageRequestBody(pin: false).isWellFormed)
        XCTAssertFalse(PageRequestBody(direction: .next, pageID: nil, pin: true).isWellFormed)
        XCTAssertFalse(PageRequestBody(direction: nil, pageID: "main", pin: false).isWellFormed)
        let c = core(rules: [])
        let link = Link(c, app: app)
        let frame = Data(#"{"type":"page.request","id":5,"body":{"pin":"yes"}}"#.utf8)
        let codes = link.host.receive(frame, now: 1).compactMap { out -> ErrorCode? in
            guard case .send(let d) = out, case .error(let e)? = try? WireCoding.decode(d).message else { return nil }
            return e.code
        }
        XCTAssertEqual(codes, [ErrorCode.badMessage])
        XCTAssertFalse(link.host.pinned)
    }

    func testPagePin_PinRoundTripsOnTheWire() throws {
        let env = Envelope(id: 3, .pageRequest(PageRequestBody(pin: true)))
        let json = String(decoding: try WireCoding.encode(env), as: UTF8.self)
        XCTAssertEqual(json, #"{"body":{"pin":true},"id":3,"type":"page.request"}"#)
        XCTAssertEqual(try WireCoding.decode(Data(json.utf8)).message, .pageRequest(PageRequestBody(pin: true)))
    }

    func testPagePin_OlderHostNeverGetsAPin() {
        func supportsPin(_ caps: [String]) -> Bool {
            let hostID = DeckCrypto.newHostID()
            let remote = RemoteSession(mode: .connect(hostID: hostID), signer: SoftwareDeviceSigner(),
                                       channelBinding: DeckCrypto.randomBytes(32), app: app,
                                       device: DeviceInfo(kind: "ipad", name: "iPad"), now: 0)
            _ = remote.start()
            let hello = HelloBody(selected: 1, hostID: hostID,
                                  app: AppInfo(name: "DeckHost", version: "0", build: "0"),
                                  role: .host, capabilities: caps)
            _ = remote.receive(try! WireCoding.encode(Envelope(re: 1, .hello(hello))), now: 0)
            XCTAssertFalse(remote.requestPage(PageRequestBody(pin: true)).contains { _ in true },
                           "nothing goes out before auth")
            return remote.hostSupportsPagePin
        }
        XCTAssertTrue(supportsPin([PageRequest.capability, PageRequest.pinCapability]))
        XCTAssertFalse(supportsPin([PageRequest.capability]))
        XCTAssertFalse(supportsPin([PageRequest.pinCapability]), "pin needs page.request")
    }

    func testPagePin_RepeatedPinKeepsTheWayBack() {
        let c = core(rules: [AutoPageRule(when: .appFront, app: "us.zoom.xos", page: "media")])
        let link = Link(c, app: app)
        link.tap("toHome")
        link.advance(to: 20)
        c.frontmostBundleID = "us.zoom.xos"
        link.advance(to: 21)
        XCTAssertEqual(link.shown, ["home", "media"])
        pin(link, false)  // already unpinned: changes nothing
        link.advance(to: 40)
        c.frontmostBundleID = nil
        link.advance(to: 41)
        XCTAssertEqual(link.shown, ["home", "media", "home"], "back to the page before the rule")
    }
}
