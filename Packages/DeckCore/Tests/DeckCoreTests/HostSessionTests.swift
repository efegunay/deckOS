import XCTest
@testable import DeckCore

/// End-to-end handshake between `RemoteSession` and `HostConnection` without a network:
/// pairing, auth, one key press (protocol.md 5-6, security.md 4, K1, K6, K7).
final class HostSessionTests: XCTestCase {
    let app = AppInfo(name: "DeckHost", version: "0.1.0", build: "1")
    let remoteApp = AppInfo(name: "DeckRemote", version: "0.1.0", build: "1")
    let device = DeviceInfo(kind: "ipad", name: "Efe's iPad")
    let keyID = "6F1C0000-0000-0000-0000-000000000001"
    let offID = "6F1C0000-0000-0000-0000-000000000002"

    func makeCore(devices: [PairedDevice] = []) -> HostCore {
        let config = HostConfig(pages: [PageConfig(pageID: "p1", title: "Main", controls: [
            ControlConfig(controlID: keyID, kind: .key, col: 0, row: 0, title: "Calculator",
                          action: .openApp(bundleID: "com.apple.calculator")),
            ControlConfig(controlID: offID, kind: .key, col: 1, row: 0, title: "Script",
                          action: .shell(command: "true")),
        ])])
        return HostCore(hostID: DeckCrypto.newHostID(), registry: DeviceRegistry(devices: devices),
                        config: config, grid: Grid(columns: 5, rows: 3), app: app)
    }

    /// Delivers frames both ways until neither side has anything to send. Returns every
    /// non-send output of each side.
    @discardableResult
    func pump(_ host: HostConnection, _ remote: RemoteSession, start: [RemoteOutput], now: Double = 0)
        -> (host: [HostOutput], remote: [RemoteOutput]) {
        var toHost: [Data] = []
        var toRemote: [Data] = []
        var hostOut: [HostOutput] = []
        var remoteOut: [RemoteOutput] = []
        func takeRemote(_ outs: [RemoteOutput]) {
            for o in outs { if case .send(let d) = o { toHost.append(d) } else { remoteOut.append(o) } }
        }
        func takeHost(_ outs: [HostOutput]) {
            for o in outs { if case .send(let d) = o { toRemote.append(d) } else { hostOut.append(o) } }
        }
        takeRemote(start)
        while !toHost.isEmpty || !toRemote.isEmpty {
            if !toHost.isEmpty { takeHost(host.receive(toHost.removeFirst(), now: now)) }
            if !toRemote.isEmpty { takeRemote(remote.receive(toRemote.removeFirst(), now: now)) }
        }
        return (hostOut, remoteOut)
    }

    func frame(_ message: Message, id: Int? = nil) -> Data {
        try! WireCoding.encode(Envelope(id: id, message))
    }

    func errorCodes(_ outs: [HostOutput]) -> [ErrorCode] {
        outs.compactMap {
            guard case .send(let d) = $0, case .error(let e)? = try? WireCoding.decode(d).message else { return nil }
            return e.code
        }
    }

    func authed(_ core: HostCore, signer: SoftwareDeviceSigner, cb: Data = DeckCrypto.randomBytes(32))
        -> (HostConnection, RemoteSession) {
        let host = HostConnection(core: core, channelBinding: cb, address: "10.0.0.2", now: 0)
        let remote = RemoteSession(mode: .connect(hostID: core.hostID), signer: signer, channelBinding: cb,
                                   app: remoteApp, device: device, now: 0)
        let r = pump(host, remote, start: remote.start())
        XCTAssertTrue(remote.isAuthenticated, "\(r)")
        return (host, remote)
    }

    func paired(_ core: HostCore) -> SoftwareDeviceSigner {
        let signer = SoftwareDeviceSigner()
        core.registryAddForTests(signer)
        return signer
    }

    // MARK: Pairing

    func testPairThenAuthThenPressRunsAction() throws {
        let core = makeCore()
        let window = core.openPairing(now: 0)
        let fp = Base64URL.encode(Data(repeating: 1, count: 32))
        let invite = PairingInvite(hostID: core.hostID, fingerprint: fp, secret: window.secret,
                                   expires: 2_000_000_000, hostName: "Mac")
        let cb = DeckCrypto.randomBytes(32)
        let signer = SoftwareDeviceSigner()
        let host = HostConnection(core: core, channelBinding: cb, address: "10.0.0.2", now: 0)
        let remote = RemoteSession(mode: .pair(invite, deviceName: "Efe's iPad"), signer: signer,
                                   channelBinding: cb, app: remoteApp, device: device, now: 0)

        let r = pump(host, remote, start: remote.start())
        guard case .pairingPending(let pending)? = r.host.first else { return XCTFail("\(r)") }
        XCTAssertEqual(pending.deviceName, "Efe's iPad")
        XCTAssertEqual(pending.deviceID, DeckCrypto.deviceID(publicKey: signer.publicKey))
        // Both screens show the same code (security.md 4.2 step 7).
        XCTAssertEqual(r.remote, [.showPairingCode(pending.sas)])
        XCTAssertEqual(host.phase, .pairing(deviceID: pending.deviceID))

        let device = try XCTUnwrap(core.confirmPairing(deviceID: pending.deviceID, now: 5))
        XCTAssertNil(core.pairing, "one-use window closes")
        XCTAssertEqual(core.registry.devices, [device])
        var toRemote = host.pairingResolved(deviceID: device.deviceID, accepted: true)
        XCTAssertEqual(toRemote.count, 2)
        var remoteOuts: [RemoteOutput] = []
        var toHost: [Data] = []
        for case .send(let d) in toRemote {
            for o in remote.receive(d, now: 5) {
                if case .send(let x) = o { toHost.append(x) } else { remoteOuts.append(o) }
            }
        }
        XCTAssertEqual(remoteOuts, [.paired(deviceID: device.deviceID)])
        toRemote = toHost.flatMap { host.receive($0, now: 5) }
        XCTAssertTrue(toRemote.contains(.authenticated(deviceID: device.deviceID)))
        for case .send(let d) in toRemote { _ = remote.receive(d, now: 5) }
        XCTAssertTrue(remote.isAuthenticated)
        XCTAssertEqual(remote.view?.layout.pages.first?.controls.count, 2)
        XCTAssertEqual(remote.view?.states[keyID]?.enabled, true)
        // Script actions are never runnable here (K4); they show disabled.
        XCTAssertEqual(remote.view?.states[offID]?.enabled, false)

        // Press: down runs the action once, up runs nothing.
        let down = remote.press(controlID: keyID, event: .down, t: 1)
        guard case .send(let d)? = down.first else { return XCTFail() }
        XCTAssertEqual(host.receive(d, now: 6), [.runAction(controlID: keyID, inputID: 4)])
        guard case .send(let u)? = remote.press(controlID: keyID, event: .up, t: 1.1).first else { return XCTFail() }
        XCTAssertEqual(host.receive(u, now: 6), [])
    }

    func testWrongSecretIsRejectedAndAddressBlockedAfterThree() {
        let core = makeCore()
        core.openPairing(now: 0)
        for attempt in 1...4 {
            let invite = PairingInvite(hostID: core.hostID, fingerprint: "x", secret: DeckCrypto.randomBytes(32),
                                       expires: 0, hostName: "")
            let cb = DeckCrypto.randomBytes(32)
            let host = HostConnection(core: core, channelBinding: cb, address: "10.0.0.9", now: 0)
            let remote = RemoteSession(mode: .pair(invite, deviceName: "x"), signer: SoftwareDeviceSigner(),
                                       channelBinding: cb, app: remoteApp, device: device, now: 0)
            let r = pump(host, remote, start: remote.start())
            XCTAssertEqual(r.remote.last, .close(.pairingRejected), "attempt \(attempt)")
            XCTAssertEqual(host.phase, .closed)
        }
        // The right secret from the blocked address is now refused too.
        let w = core.pairing!
        let invite = PairingInvite(hostID: core.hostID, fingerprint: "x", secret: w.secret, expires: 0, hostName: "")
        let cb = DeckCrypto.randomBytes(32)
        let host = HostConnection(core: core, channelBinding: cb, address: "10.0.0.9", now: 0)
        let remote = RemoteSession(mode: .pair(invite, deviceName: "x"), signer: SoftwareDeviceSigner(),
                                   channelBinding: cb, app: remoteApp, device: device, now: 0)
        XCTAssertEqual(pump(host, remote, start: remote.start()).remote.last, .close(.pairingRejected))
    }

    func testTenBadProofsCloseTheWindow() {
        var w = PairingWindow(now: 0)
        let signer = SoftwareDeviceSigner()
        let hostID = DeckCrypto.newHostID()
        let cb = DeckCrypto.randomBytes(32)
        func request(secret: Data) -> PairRequestBody {
            let t = Transcript.pair(hostID: hostID, publicKey: signer.publicKey, channelBinding: cb)
            return PairRequestBody(hostID: hostID, deviceName: "d", publicKey: Base64URL.encode(signer.publicKey),
                                   proof: Base64URL.encode(DeckCrypto.pairingProof(secret: secret, transcript: t)),
                                   signature: Base64URL.encode(try! signer.sign(t)))
        }
        for i in 0..<10 {
            XCTAssertEqual(w.evaluate(request(secret: Data(count: 32)), hostID: hostID, channelBinding: cb,
                                      address: "a\(i)", now: 1), .rejected)
        }
        XCTAssertFalse(w.isOpen(now: 1))
        XCTAssertEqual(w.evaluate(request(secret: w.secret), hostID: hostID, channelBinding: cb,
                                  address: "z", now: 1), .closed)
    }

    func testPairingWindowRules() {
        var w = PairingWindow(now: 0)
        let hostID = DeckCrypto.newHostID()
        let cb = DeckCrypto.randomBytes(32)
        func request(_ signer: SoftwareDeviceSigner, hostID: String? = nil, cbForSig: Data? = nil) -> PairRequestBody {
            let t = Transcript.pair(hostID: hostID ?? "", publicKey: signer.publicKey, channelBinding: cb)
            let tSig = Transcript.pair(hostID: hostID ?? "", publicKey: signer.publicKey,
                                       channelBinding: cbForSig ?? cb)
            return PairRequestBody(hostID: hostID ?? "", deviceName: "d\u{202E}x",
                                   publicKey: Base64URL.encode(signer.publicKey),
                                   proof: Base64URL.encode(DeckCrypto.pairingProof(secret: w.secret, transcript: t)),
                                   signature: Base64URL.encode(try! signer.sign(tSig)))
        }
        let a = SoftwareDeviceSigner(), b = SoftwareDeviceSigner()
        // Wrong host ID, and a signature over another channel binding, are rejected.
        XCTAssertEqual(w.evaluate(request(a, hostID: DeckCrypto.newHostID()), hostID: hostID, channelBinding: cb,
                                  address: "x", now: 1), .rejected)
        XCTAssertEqual(w.evaluate(request(a, hostID: hostID, cbForSig: DeckCrypto.randomBytes(32)), hostID: hostID,
                                  channelBinding: cb, address: "x", now: 1), .rejected)
        guard case .awaitingConfirmation(let p) = w.evaluate(request(a, hostID: hostID), hostID: hostID,
                                                             channelBinding: cb, address: "x", now: 1) else {
            return XCTFail()
        }
        XCTAssertEqual(p.deviceName, "dx", "control/format characters are stripped")
        // One request at a time.
        XCTAssertEqual(w.evaluate(request(b, hostID: hostID), hostID: hostID, channelBinding: cb,
                                  address: "y", now: 2), .busy)
        // Confirm only within 60 s.
        var late = w
        XCTAssertNil(late.confirm(deviceID: p.deviceID, now: 61))
        XCTAssertNil(w.confirm(deviceID: "other", now: 2))
        XCTAssertEqual(w.confirm(deviceID: p.deviceID, now: 2), p)
        XCTAssertFalse(w.isOpen(now: 2), "one use")
        // Expiry after 120 s.
        let w2 = PairingWindow(now: 0)
        XCTAssertTrue(w2.isOpen(now: 119.9))
        XCTAssertFalse(w2.isOpen(now: 120))
    }

    func testPairRequestWithoutWindowIsClosed() {
        let core = makeCore()
        let invite = PairingInvite(hostID: core.hostID, fingerprint: "x", secret: DeckCrypto.randomBytes(32),
                                   expires: 0, hostName: "")
        let cb = DeckCrypto.randomBytes(32)
        let host = HostConnection(core: core, channelBinding: cb, address: "a", now: 0)
        let remote = RemoteSession(mode: .pair(invite, deviceName: "x"), signer: SoftwareDeviceSigner(),
                                   channelBinding: cb, app: remoteApp, device: device, now: 0)
        XCTAssertEqual(pump(host, remote, start: remote.start()).remote.last, .close(.pairingClosed))
    }

    func testPairingConfirmTimeoutRejects() {
        let core = makeCore()
        let w = core.openPairing(now: 0)
        let invite = PairingInvite(hostID: core.hostID, fingerprint: "x", secret: w.secret, expires: 0, hostName: "")
        let cb = DeckCrypto.randomBytes(32)
        let host = HostConnection(core: core, channelBinding: cb, address: "a", now: 0)
        let remote = RemoteSession(mode: .pair(invite, deviceName: "x"), signer: SoftwareDeviceSigner(),
                                   channelBinding: cb, app: remoteApp, device: device, now: 0)
        pump(host, remote, start: remote.start())
        XCTAssertEqual(host.tick(now: 30), [])
        let out = host.tick(now: 61)
        XCTAssertEqual(errorCodes(out), [.pairingRejected])
        XCTAssertEqual(out.last, .close)
        XCTAssertNil(core.pairing?.pending)
    }

    // MARK: Auth (security.md 4.3)

    func testReconnectAuthAndReplayOnOtherSessionFails() {
        let core = makeCore()
        let signer = paired(core)
        let (host, _) = authed(core, signer: signer)
        XCTAssertEqual(host.deviceID, DeckCrypto.deviceID(publicKey: signer.publicKey))
        XCTAssertEqual(core.authenticatedConnections, 1)
        host.transportClosed()
        XCTAssertEqual(core.authenticatedConnections, 0)

        // A signature made on one TLS session (cb) does not work on another.
        let cbA = DeckCrypto.randomBytes(32), cbB = DeckCrypto.randomBytes(32)
        let hostB = HostConnection(core: core, channelBinding: cbB, address: "a", now: 0)
        let remoteA = RemoteSession(mode: .connect(hostID: core.hostID), signer: signer, channelBinding: cbA,
                                    app: remoteApp, device: device, now: 0)
        let r = pump(hostB, remoteA, start: remoteA.start())
        XCTAssertEqual(r.remote.last, .close(.authFailed))
        XCTAssertEqual(hostB.phase, .closed)
    }

    func testUnknownDeviceAndBadSignatureGetSameError() {
        let core = makeCore()
        _ = paired(core)
        let stranger = SoftwareDeviceSigner()
        let cb = DeckCrypto.randomBytes(32)
        let host = HostConnection(core: core, channelBinding: cb, address: "a", now: 0)
        let remote = RemoteSession(mode: .connect(hostID: core.hostID), signer: stranger, channelBinding: cb,
                                   app: remoteApp, device: device, now: 0)
        XCTAssertEqual(pump(host, remote, start: remote.start()).remote.last, .close(.authFailed))
    }

    func testAuthThrottleBlocksAfterFiveFailures() {
        var t = AuthThrottle()
        for i in 0..<4 { t.recordFailure("a", now: Double(i)) }
        XCTAssertFalse(t.isBlocked("a", now: 4))
        t.recordFailure("a", now: 4)
        XCTAssertTrue(t.isBlocked("a", now: 5))
        XCTAssertFalse(t.isBlocked("b", now: 5))
        XCTAssertFalse(t.isBlocked("a", now: 64.1))
        // Failures spread over more than a minute do not block.
        var u = AuthThrottle()
        for i in 0..<10 { u.recordFailure("a", now: Double(i) * 20) }
        XCTAssertFalse(u.isBlocked("a", now: 200))
    }

    func testBlockedAddressFailsEvenWithRightKey() {
        let core = makeCore()
        let signer = paired(core)
        for i in 0..<5 { core.authThrottle.recordFailure("10.0.0.2", now: Double(i) / 10) }
        let cb = DeckCrypto.randomBytes(32)
        let host = HostConnection(core: core, channelBinding: cb, address: "10.0.0.2", now: 0)
        let remote = RemoteSession(mode: .connect(hostID: core.hostID), signer: signer, channelBinding: cb,
                                   app: remoteApp, device: device, now: 0)
        XCTAssertEqual(pump(host, remote, start: remote.start()).remote.last, .close(.authFailed))
    }

    func testRemoteRefusesOtherHostID() {
        let core = makeCore()
        let signer = paired(core)
        let cb = DeckCrypto.randomBytes(32)
        let host = HostConnection(core: core, channelBinding: cb, address: "a", now: 0)
        let remote = RemoteSession(mode: .connect(hostID: DeckCrypto.newHostID()), signer: signer,
                                   channelBinding: cb, app: remoteApp, device: device, now: 0)
        XCTAssertEqual(pump(host, remote, start: remote.start()).remote.last, .close(.hostMismatch))
    }

    func testAtMostFourAuthenticatedConnections() {
        let core = makeCore()
        let signer = paired(core)
        var conns: [HostConnection] = []
        for _ in 0..<4 { conns.append(authed(core, signer: signer).0) }
        let cb = DeckCrypto.randomBytes(32)
        let host = HostConnection(core: core, channelBinding: cb, address: "a", now: 0)
        let remote = RemoteSession(mode: .connect(hostID: core.hostID), signer: signer, channelBinding: cb,
                                   app: remoteApp, device: device, now: 0)
        XCTAssertEqual(pump(host, remote, start: remote.start()).remote.last, .close(.busy))
        XCTAssertEqual(core.authenticatedConnections, 4)
    }

    // MARK: Before auth (K6)

    func testPreAuthOnlyHandshake() {
        let core = makeCore()
        let host = HostConnection(core: core, channelBinding: Data(count: 32), address: "a", now: 0)
        let input = frame(.input(InputBody(layoutRevision: 1, controlID: keyID, event: .key(.down), t: 0)))
        XCTAssertEqual(host.receive(input, now: 0), [.close])
        // Oversized and non-JSON frames close before auth.
        let h2 = HostConnection(core: core, channelBinding: Data(count: 32), address: "a", now: 0)
        XCTAssertEqual(h2.receive(Data(repeating: 0x20, count: Limits.frameBytesBeforeAuth + 1), now: 0), [.close])
        let h3 = HostConnection(core: core, channelBinding: Data(count: 32), address: "a", now: 0)
        XCTAssertEqual(h3.receive(Data("nope".utf8), now: 0), [.close])
        // auth.response before hello closes.
        let h4 = HostConnection(core: core, channelBinding: Data(count: 32), address: "a", now: 0)
        XCTAssertEqual(h4.receive(frame(.authResponse(AuthResponseBody(deviceID: "x", signature: "x"))), now: 0),
                       [.close])
    }

    func testAuthTimeout() {
        let core = makeCore()
        let host = HostConnection(core: core, channelBinding: Data(count: 32), address: "a", now: 0)
        XCTAssertEqual(host.tick(now: 9.9), [])
        XCTAssertEqual(host.tick(now: 10), [.close])
    }

    func testVersionMismatch() {
        let core = makeCore()
        let host = HostConnection(core: core, channelBinding: Data(count: 32), address: "a", now: 0)
        let hello = HelloBody(protocol: VersionRange(min: 2, max: 3), app: remoteApp, role: .remote)
        let out = host.receive(frame(.hello(hello), id: 1), now: 0)
        XCTAssertEqual(errorCodes(out), [.versionUnsupported])
        XCTAssertEqual(out.last, .close)
    }

    // MARK: After auth (K1, K7)

    func testInputRules() {
        let core = makeCore()
        let signer = paired(core)
        let (host, _) = authed(core, signer: signer)
        func input(_ id: String, _ e: KeyEvent, rev: Int = 1) -> Data {
            frame(.input(InputBody(layoutRevision: rev, controlID: id, event: .key(e), t: 0)), id: 9)
        }
        // Unknown type after auth: error, connection stays.
        XCTAssertEqual(errorCodes(host.receive(Data(#"{"type":"x.y","body":{}}"#.utf8), now: 1)), [.unknownType])
        // A host-only type from the remote is a bad message.
        XCTAssertEqual(errorCodes(host.receive(frame(.authOK), now: 1)), [.badMessage])
        XCTAssertEqual(errorCodes(host.receive(input("nope", .down), now: 1)), [.unknownControl])
        // Stale layout: error and a fresh snapshot.
        let stale = host.receive(input(keyID, .down, rev: 99), now: 1)
        XCTAssertEqual(errorCodes(stale), [.staleLayout])
        XCTAssertEqual(stale.count, 2)
        // Disabled (script) control never runs.
        XCTAssertEqual(errorCodes(host.receive(input(offID, .down), now: 1)), [.actionFailed])
        // down runs; a second down without up does not run again; up ends it.
        XCTAssertEqual(host.receive(input(keyID, .down), now: 1), [.runAction(controlID: keyID, inputID: 9)])
        XCTAssertEqual(host.receive(input(keyID, .down), now: 1), [])
        XCTAssertEqual(host.receive(input(keyID, .up, rev: 99), now: 1), [], "finishing events skip revision check")
        XCTAssertEqual(host.receive(input(keyID, .down), now: 1), [.runAction(controlID: keyID, inputID: 9)])
        XCTAssertEqual(host.transportClosed(), [keyID], "pressed key is cancelled on disconnect")
        XCTAssertEqual(host.phase, .closed)
    }

    func testKeyDownRateLimit() {
        let core = makeCore()
        let (host, _) = authed(core, signer: paired(core))
        var limited = 0
        for i in 0..<70 {
            let f = frame(.input(InputBody(layoutRevision: 1, controlID: keyID, event: .key(.down), t: 0)), id: i)
            limited += errorCodes(host.receive(f, now: 1)).filter { $0 == .rateLimited }.count
            _ = host.receive(frame(.input(InputBody(layoutRevision: 1, controlID: keyID, event: .key(.up), t: 0))),
                             now: 1)
        }
        XCTAssertEqual(limited, 10)
        // A second later the budget is back.
        let f = frame(.input(InputBody(layoutRevision: 1, controlID: keyID, event: .key(.down), t: 0)), id: 1)
        XCTAssertEqual(host.receive(f, now: 2.01), [.runAction(controlID: keyID, inputID: 1)])
    }

    func testRemovedDeviceIsDisconnectedAndCannotReauth() {
        let core = makeCore()
        let signer = paired(core)
        let (host, _) = authed(core, signer: signer)
        let id = host.deviceID!
        core.removeDevice(id: id)
        XCTAssertEqual(host.deviceRemoved(id), [.close])
        let cb = DeckCrypto.randomBytes(32)
        let h2 = HostConnection(core: core, channelBinding: cb, address: "a", now: 0)
        let r2 = RemoteSession(mode: .connect(hostID: core.hostID), signer: signer, channelBinding: cb,
                               app: remoteApp, device: device, now: 0)
        XCTAssertEqual(pump(h2, r2, start: r2.start()).remote.last, .close(.authFailed))
    }

    func testLiveness() {
        let core = makeCore()
        let (host, remote) = authed(core, signer: paired(core))
        let ping = host.tick(now: 15)
        guard case .send(let p)? = ping.first, case .ping = try! WireCoding.decode(p).message else {
            return XCTFail("\(ping)")
        }
        guard case .send(let pong)? = remote.receive(p, now: 15).first else { return XCTFail() }
        XCTAssertEqual(host.receive(pong, now: 15), [])
        XCTAssertEqual(host.tick(now: 16), [])
        XCTAssertEqual(host.tick(now: 60), [.close])
        // The remote's own liveness is faster (protocol.md 5.3): 10 s without any frame.
        XCTAssertEqual(remote.tick(now: 17.9), [])
        XCTAssertEqual(remote.tick(now: 25), [.close(.timeout)])
    }

    func testListenOnlyWhenPairedOrPairing() {
        let core = makeCore()
        XCTAssertFalse(core.shouldListen(now: 0))
        core.openPairing(now: 0)
        XCTAssertTrue(core.shouldListen(now: 100))
        XCTAssertFalse(core.shouldListen(now: 121))
        XCTAssertTrue(core.expirePairing(now: 121))
        _ = paired(core)
        XCTAssertTrue(core.shouldListen(now: 200))
    }

    func testDeviceRegistryCoding() throws {
        var r = DeviceRegistry()
        let d = PairedDevice(deviceID: "a", name: "iPad", publicKey: "k", pairedAt: Date(timeIntervalSince1970: 0))
        r.add(d)
        r.add(d)
        XCTAssertEqual(r.devices.count, 1)
        r.touch(id: "a", at: Date(timeIntervalSince1970: 10))
        XCTAssertEqual(try DeviceRegistry.decode(r.encoded()), r)
        r.remove(id: "a")
        XCTAssertTrue(r.devices.isEmpty)
    }
}

extension HostCore {
    /// Pairs a device directly, as if the Mac had confirmed it.
    func registryAddForTests(_ signer: SoftwareDeviceSigner) {
        let w = openPairing(now: 0)
        let cb = Data(count: 32)
        let t = Transcript.pair(hostID: hostID, publicKey: signer.publicKey, channelBinding: cb)
        let req = PairRequestBody(hostID: hostID, deviceName: "iPad", publicKey: Base64URL.encode(signer.publicKey),
                                  proof: Base64URL.encode(DeckCrypto.pairingProof(secret: w.secret, transcript: t)),
                                  signature: Base64URL.encode(try! signer.sign(t)))
        guard case .awaitingConfirmation(let p) = evaluatePairing(req, channelBinding: cb, address: "setup", now: 0)
        else { fatalError("pairing setup failed") }
        _ = confirmPairing(deviceID: p.deviceID, now: 0)
    }
}
