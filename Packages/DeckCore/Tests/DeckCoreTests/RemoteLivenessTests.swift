import XCTest
@testable import DeckCore

/// The remote's own liveness (protocol.md 5.3): ping after 3 s of silence, dead after 10 s, and a
/// key press after silence probes the line at once. Nothing is queued (K7).
extension HostSessionTests {
    private func messages(_ outs: [RemoteOutput]) -> [Message] {
        outs.compactMap { out in
            guard case .send(let d) = out else { return nil }
            return try? WireCoding.decode(d).message
        }
    }

    func testRemoteLiveness_PingsAfterThreeSecondsAndHostAnswers() {
        let core = makeCore()
        let (host, remote) = authed(core, signer: paired(core))
        XCTAssertEqual(remote.tick(now: 2.9), [])
        let out = remote.tick(now: 3)
        XCTAssertEqual(messages(out), [.ping])
        XCTAssertEqual(remote.tick(now: 4), [], "one ping per silence period")
        // The host answers `pong`; the answer keeps the connection alive.
        guard case .send(let p)? = out.first, case .send(let pong)? = host.receive(p, now: 3.1).first else {
            return XCTFail()
        }
        XCTAssertEqual(try WireCoding.decode(pong).message, .pong)
        XCTAssertEqual(remote.receive(pong, now: 3.1), [])
        XCTAssertEqual(messages(remote.tick(now: 13)), [.ping], "10 s count from the pong")
        XCTAssertEqual(remote.tick(now: 13.2), [.close(.timeout)])
        XCTAssertEqual(remote.tick(now: 14), [], "closed once")
    }

    func testRemoteLiveness_PingDoesNotCountAsInputOnTheHost() {
        let core = makeCore()
        let (host, remote) = authed(core, signer: paired(core))
        guard case .send(let p)? = remote.tick(now: 3).first else { return XCTFail() }
        let out = host.receive(p, now: 3)
        XCTAssertEqual(out.count, 1, "only the pong: \(out)")
        XCTAssertTrue(errorCodes(out).isEmpty)
    }

    func testRemoteLiveness_PressAfterSilenceProbes() {
        let core = makeCore()
        let (_, remote) = authed(core, signer: paired(core))
        _ = remote.receive(frame(.pong), now: 1)
        // Within a second of the last frame no probe is needed.
        XCTAssertEqual(remote.probe(now: 1.5), [])
        XCTAssertEqual(remote.tick(now: 3.9), [], "no probe deadline was set")
        // A second later it is: ping now, dead 4 s on if nothing comes.
        XCTAssertEqual(messages(remote.probe(now: 4)), [.ping])
        XCTAssertEqual(remote.tick(now: 8), [.close(.timeout)])
    }

    func testRemoteLiveness_ProbeWithoutAnswerClosesWithinFourSeconds() {
        let core = makeCore()
        let (_, remote) = authed(core, signer: paired(core))
        _ = remote.receive(frame(.pong), now: 1)
        XCTAssertEqual(messages(remote.probe(now: 2.5)), [.ping])
        XCTAssertEqual(remote.probe(now: 3), [], "one probe open at a time")
        XCTAssertNotEqual(remote.tick(now: 6.4), [.close(.timeout)])
        XCTAssertEqual(remote.tick(now: 6.5), [.close(.timeout)])
    }

    func testRemoteLiveness_AnyFrameEndsTheProbe() {
        let core = makeCore()
        let (_, remote) = authed(core, signer: paired(core))
        _ = remote.receive(frame(.pong), now: 1)
        XCTAssertEqual(messages(remote.probe(now: 2.5)), [.ping])
        _ = remote.receive(frame(.pong), now: 3)
        XCTAssertNotEqual(remote.tick(now: 7), [.close(.timeout)])
        XCTAssertNotEqual(remote.tick(now: 12.9), [.close(.timeout)])
        XCTAssertEqual(remote.tick(now: 13), [.close(.timeout)], "back to the 10 s rule")
    }

    func testRemoteLiveness_ProbeRightAfterAPingSendsNoSecondPing() {
        let core = makeCore()
        let (_, remote) = authed(core, signer: paired(core))
        XCTAssertEqual(messages(remote.tick(now: 3)), [.ping])
        XCTAssertEqual(remote.probe(now: 3.5), [], "the ping just sent is the probe")
        XCTAssertEqual(remote.tick(now: 7.5), [.close(.timeout)])
    }

    func testRemoteLiveness_NoProbeBeforeAuthOrAfterClose() {
        let core = makeCore()
        let remote = RemoteSession(mode: .connect(hostID: core.hostID), signer: SoftwareDeviceSigner(),
                                   channelBinding: DeckCrypto.randomBytes(32), app: remoteApp,
                                   device: device, now: 0)
        _ = remote.start()
        XCTAssertEqual(remote.probe(now: 5), [])
        XCTAssertEqual(remote.tick(now: 5), [], "no ping before the host's hello")
        XCTAssertEqual(remote.tick(now: 10), [.close(.timeout)])
        XCTAssertEqual(remote.probe(now: 11), [])
    }

    func testRemoteLiveness_PairingWaitStaysAliveOnPongs() {
        // While the Mac asks "Add?" (up to 60 s) the host sends nothing; pongs keep it alive.
        let core = makeCore()
        let window = core.openPairing(now: 0)
        let fp = Base64URL.encode(Data(repeating: 1, count: 32))
        let invite = PairingInvite(hostID: core.hostID, fingerprint: fp,
                                   secret: window.secret, expires: 2_000_000_000, hostName: "Mac")
        let cb = DeckCrypto.randomBytes(32)
        let host = HostConnection(core: core, channelBinding: cb, address: "10.0.0.2", now: 0)
        let remote = RemoteSession(mode: .pair(invite, deviceName: "iPad"), signer: SoftwareDeviceSigner(),
                                   channelBinding: cb, app: remoteApp, device: device, now: 0)
        _ = pump(host, remote, start: remote.start())
        guard case .pairing = host.phase else { return XCTFail("\(host.phase)") }
        var t = 0.0
        while t < 30 {
            t += 1
            _ = pump(host, remote, start: remote.tick(now: t), now: t)
            XCTAssertFalse(remote.isClosed, "t=\(t)")
        }
    }
}

/// The card is covered while the app is inactive and back on return (protocol.md 7.7): Allow waits
/// the 0.5 s again, so a stray tap cannot land on it (security.md 5.5).
extension ClaudePermissionTests {
    func testCardUncoveredRestartsAllowDelay() {
        var q = PromptQueue()
        XCTAssertTrue(q.show(body(), now: 10))
        XCTAssertTrue(q.allowEnabled(now: 20))
        q.uncovered(now: 30)
        XCTAssertFalse(q.allowEnabled(now: 30.4))
        XCTAssertTrue(q.allowEnabled(now: 30.5))
        var empty = PromptQueue()
        empty.uncovered(now: 1)
        XCTAssertNil(empty.current)
    }
}
