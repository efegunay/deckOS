import XCTest
@testable import DeckCore

/// Swipe and page dots: `page.request` (protocol.md 7.3, security.md K1).
extension DynamicPagesTests {
    private func swipe(_ d: PageDirection, _ host: HostConnection, _ remote: RemoteSession)
        -> (host: [HostOutput], sent: [Message]) {
        deliver(remote.requestPage(PageRequestBody(direction: d)), host, remote)
    }

    private func pageShows(_ sent: [Message]) -> [String] {
        sent.compactMap { if case .pageShow(let b) = $0 { return b.pageID }; return nil }
    }

    private func raw(_ body: PageRequestBody, _ host: HostConnection) -> [HostOutput] {
        let frame = try! WireCoding.encode(Envelope(id: 900, .pageRequest(body)))
        return host.receive(frame, now: 1)
    }

    private func errors(_ outs: [HostOutput]) -> [ErrorCode] {
        outs.compactMap {
            guard case .send(let d) = $0, case .error(let e)? = try? WireCoding.decode(d).message else { return nil }
            return e.code
        }
    }

    func testHostDeclaresPageRequestAndOnlyAcceptsItAfterAuth() {
        let (_, remote) = connected(makeCore())
        XCTAssertTrue(remote.hostSupportsPageRequest)
        XCTAssertEqual(MessageType(rawValue: "page.request"), .pageRequest)
        XCTAssertEqual(MessageType.pageRequest.hostHandlingFromRemote(authenticated: false), .close)
        XCTAssertEqual(MessageType.pageRequest.hostHandlingFromRemote(authenticated: true), .accept)
    }

    func testSwipeWalksVisiblePagesWithoutWrapping() {
        let (host, remote) = connected(makeCore())
        XCTAssertEqual(remote.view?.layout.currentPageID, "main")
        XCTAssertEqual(pageShows(swipe(.previous, host, remote).sent), [], "no wrap at the first page")
        let first = swipe(.next, host, remote)
        XCTAssertEqual(pageShows(first.sent), ["apps"])
        XCTAssertEqual(first.host, [], "nothing runs on the Mac")
        XCTAssertEqual(pageShows(swipe(.next, host, remote).sent), ["audio"])
        XCTAssertEqual(pageShows(swipe(.next, host, remote).sent), [], "no wrap at the last page")
        XCTAssertEqual(pageShows(swipe(.previous, host, remote).sent), ["apps"])
        XCTAssertEqual(remote.view?.layout.currentPageID, "apps")
        // A menu's "‹ Back" still works after a swipe (config back keys: DynamicLayoutGridTests).
        tap(DynamicSlot.app(0).controlID, host, remote)
        XCTAssertEqual(remote.view?.layout.currentPageID, DynamicLayout.appMenuPageID)
        tap(DynamicSlot.appMenuBack.controlID, host, remote)
        XCTAssertEqual(remote.view?.layout.currentPageID, "apps")
    }

    func testSwipeIsIgnoredOnAMenuPage() {
        let (host, remote) = connected(makeCore())
        tap("toApps", host, remote)
        tap(DynamicSlot.app(0).controlID, host, remote)
        XCTAssertEqual(remote.view?.layout.currentPageID, DynamicLayout.appMenuPageID)
        XCTAssertEqual(pageShows(swipe(.next, host, remote).sent), [])
        XCTAssertEqual(pageShows(swipe(.previous, host, remote).sent), [])
        let dot = deliver(remote.requestPage(PageRequestBody(pageID: "main")), host, remote)
        XCTAssertEqual(pageShows(dot.sent), [], "a dot does not leave a menu either")
        XCTAssertEqual(remote.view?.layout.currentPageID, DynamicLayout.appMenuPageID)
    }

    func testOversizedRequestIsDropped() {
        let (host, _) = connected(makeCore())
        // Valid apart from its size (unknown fields are ignored): without the limit it would move.
        let pad = String(repeating: "x", count: PageRequest.maxBytes)
        let frame = Data(#"{"type":"page.request","id":7,"body":{"direction":"next","pad":"\#(pad)"}}"#.utf8)
        XCTAssertEqual(host.receive(frame, now: 1), [])
        let small = Data(#"{"type":"page.request","id":8,"body":{"direction":"next","pad":"x"}}"#.utf8)
        XCTAssertEqual(host.receive(small, now: 1).count, 1, "the same request under the limit moves")
    }

    func testPageDotGoesOnlyToVisiblePages() {
        let (host, remote) = connected(makeCore())
        let dot = deliver(remote.requestPage(PageRequestBody(pageID: "audio")), host, remote)
        XCTAssertEqual(pageShows(dot.sent), ["audio"])
        XCTAssertEqual(pageShows(deliver(remote.requestPage(PageRequestBody(pageID: "audio")), host, remote).sent), [],
                       "the page shown already sends nothing")
        for hidden in [DynamicLayout.appMenuPageID, DynamicLayout.audioMenuPageID, "nope"] {
            let outs = raw(PageRequestBody(pageID: hidden), host)
            XCTAssertEqual(outs.count, 0, "\(hidden): ignored, no page.show, no error")
        }
        XCTAssertEqual(remote.view?.layout.currentPageID, "audio")
    }

    func testMalformedBodyIsBadMessage() {
        let (host, _) = connected(makeCore())
        XCTAssertEqual(errors(raw(PageRequestBody(direction: .next, pageID: "apps"), host)), [.badMessage])
        XCTAssertEqual(errors(raw(PageRequestBody(direction: nil, pageID: nil), host)), [.badMessage])
        let frame = Data(#"{"type":"page.request","id":5,"body":{"direction":"up"}}"#.utf8)
        XCTAssertEqual(errors(host.receive(frame, now: 1)), [.badMessage])
    }

    func testNoPageChangeWhileAFaderIsDragged() {
        let core = makeCore()
        core.mixr = mixr([MixrApp(appID: "com.apple.Music", name: "Music", bundleID: "com.apple.Music",
                                  volume: 0.3, muted: false)])
        let (host, remote) = connected(core)
        tap("toAudio", host, remote)
        let id = DynamicSlot.audioVolume(0).controlID
        deliver(remote.fader(controlID: id, phase: .begin, value: 0.5, t: 2), host, remote)
        XCTAssertEqual(pageShows(swipe(.previous, host, remote).sent), [], "K7: not under a finger")
        deliver(remote.fader(controlID: id, phase: .end, value: 0.6, t: 2.1), host, remote)
        XCTAssertEqual(pageShows(swipe(.previous, host, remote).sent), ["apps"])
    }

    func testRateLimitDropsExtraRequests() {
        let (host, _) = connected(makeCore())
        var shows = 0
        for i in 0..<(PageRequest.perSecond + 5) {
            let outs = raw(PageRequestBody(direction: i % 2 == 0 ? .next : .previous), host)
            shows += outs.filter {
                guard case .send(let d) = $0, case .pageShow? = try? WireCoding.decode(d).message else { return false }
                return true
            }.count
        }
        XCTAssertEqual(shows, PageRequest.perSecond)
    }
}
