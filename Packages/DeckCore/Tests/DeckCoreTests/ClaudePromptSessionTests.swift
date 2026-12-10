import XCTest
@testable import DeckCore

/// Prompts over a connection (protocol.md 7.7, security.md 5.5, K1): who sees them, who may
/// answer, single use, binding to the showing connection, VPN refusal, capability, limits.
final class ClaudePromptSessionTests: XCTestCase {
    let app = AppInfo(name: "DeckHost", version: "0.1.0", build: "1")
    let remoteApp = AppInfo(name: "DeckRemote", version: "0.1.0", build: "1")
    let device = DeviceInfo(kind: "ipad", name: "Efe's iPad")
    let request = ClaudePermissionRequest(tool: "Bash", folder: "deckOS", summary: "npm test", truncated: false,
                                          canAllow: true, reason: nil)

    func makeCore(approvals: Bool = true) -> HostCore {
        let config = HostConfig(pages: [PageConfig(pageID: "p1", title: "Main", controls: [
            ControlConfig(controlID: "k", kind: .key, col: 0, row: 0, title: "Calc",
                          action: .openApp(bundleID: "com.apple.calculator")),
        ])], settings: HostSettings(claudeApprovals: approvals))
        return HostCore(hostID: DeckCrypto.newHostID(), registry: DeviceRegistry(), config: config,
                        grid: Grid(columns: 5, rows: 3), app: app)
    }

    func paired(_ core: HostCore, flagged: Bool = true) -> SoftwareDeviceSigner {
        let signer = SoftwareDeviceSigner()
        core.registryAddForTests(signer)
        if flagged { core.setClaudeApprovals(deviceID: DeckCrypto.deviceID(publicKey: signer.publicKey), true) }
        return signer
    }

    @discardableResult
    func pump(_ host: HostConnection, _ remote: RemoteSession, start: [RemoteOutput], now: Double = 0)
        -> (host: [HostOutput], remote: [RemoteOutput]) {
        var toHost: [Data] = [], toRemote: [Data] = []
        var hostOut: [HostOutput] = [], remoteOut: [RemoteOutput] = []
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

    func connect(_ core: HostCore, _ signer: SoftwareDeviceSigner, overVPN: Bool = false, now: Double = 0)
        -> (HostConnection, RemoteSession, [RemoteOutput]) {
        let cb = DeckCrypto.randomBytes(32)
        let host = HostConnection(core: core, channelBinding: cb, address: "10.0.0.2", now: now, overVPN: overVPN)
        let remote = RemoteSession(mode: .connect(hostID: core.hostID), signer: signer, channelBinding: cb,
                                   app: remoteApp, device: device, now: now)
        let r = pump(host, remote, start: remote.start(), now: now)
        XCTAssertTrue(remote.isAuthenticated)
        return (host, remote, r.remote)
    }

    /// Delivers host frames to the remote; returns the remote's non-send outputs.
    func deliver(_ outs: [HostOutput], to remote: RemoteSession, now: Double = 0) -> [RemoteOutput] {
        outs.flatMap { o -> [RemoteOutput] in
            guard case .send(let d) = o else { return [] }
            return remote.receive(d, now: now).filter { if case .send = $0 { return false } else { return true } }
        }
    }

    /// Sends the remote's frames to the host; returns the host's outputs.
    func answer(_ remote: RemoteSession, _ host: HostConnection, _ id: String, allow: Bool, now: Double = 1)
        -> [HostOutput] {
        remote.answerPrompt(promptID: id, allow: allow).flatMap { o -> [HostOutput] in
            guard case .send(let d) = o else { return [] }
            return host.receive(d, now: now)
        }
    }

    func frame(_ message: Message, id: Int? = nil) -> Data { try! WireCoding.encode(Envelope(id: id, message)) }

    func sentMessages(_ outs: [HostOutput]) -> [Message] {
        outs.compactMap { if case .send(let d) = $0 { return try? WireCoding.decode(d).message } else { return nil } }
    }

    func open(_ core: HostCore, now: Double = 0) -> ClaudeOpenPrompt {
        core.openClaudePrompt(request, now: now)!
    }

    // MARK: Showing and answering

    func testCapabilityIsDeclaredByBothSides() {
        let core = makeCore()
        let (host, remote, _) = connect(core, paired(core))
        XCTAssertTrue(host.remoteCapabilities.contains(ClaudePermission.capability))
        XCTAssertTrue(remote.hostSupportsPrompts)
    }

    func testAllowFromTheShowingIPad() throws {
        let core = makeCore()
        let (host, remote, _) = connect(core, paired(core))
        XCTAssertTrue(host.canShowPrompts)
        let p = open(core)
        let shown = deliver(host.showPrompt(p, now: 0), to: remote)
        guard case .promptShow(let body)? = shown.first else { return XCTFail("\(shown)") }
        XCTAssertEqual(body.promptID, p.promptID)
        XCTAssertEqual(body.summary, "npm test")
        XCTAssertEqual(body.expiresIn, 60)
        let out = answer(remote, host, p.promptID, allow: true)
        XCTAssertEqual(out, [.promptAnswered(promptID: p.promptID, answer: .allow,
                                             deviceID: try XCTUnwrap(host.deviceID))])
        XCTAssertTrue(core.claudePrompts.open.isEmpty)
        // Single use: the same answer again does nothing.
        XCTAssertEqual(answer(remote, host, p.promptID, allow: true), [])
    }

    func testDeny() throws {
        let core = makeCore()
        let (host, remote, _) = connect(core, paired(core))
        let p = open(core)
        _ = host.showPrompt(p, now: 0)
        XCTAssertEqual(answer(remote, host, p.promptID, allow: false),
                       [.promptAnswered(promptID: p.promptID, answer: .deny, deviceID: try XCTUnwrap(host.deviceID))])
    }

    func testAllowIgnoredWhenCanAllowIsFalseButDenyWorks() throws {
        let core = makeCore()
        let (host, remote, _) = connect(core, paired(core))
        var r = request
        r.canAllow = false
        r.reason = .file
        let p = try XCTUnwrap(core.openClaudePrompt(r, now: 0))
        _ = host.showPrompt(p, now: 0)
        XCTAssertEqual(answer(remote, host, p.promptID, allow: true), [])
        XCTAssertEqual(core.claudePrompts.open.count, 1)
        XCTAssertEqual(answer(remote, host, p.promptID, allow: false).count, 1)
    }

    func testExpiredPromptCannotBeAnswered() {
        let core = makeCore()
        let (host, remote, _) = connect(core, paired(core))
        let p = open(core)
        _ = host.showPrompt(p, now: 0)
        XCTAssertEqual(answer(remote, host, p.promptID, allow: true, now: 60), [])
        XCTAssertEqual(core.expireClaudePrompts(now: 60).map(\.promptID), [p.promptID])
        let clear = sentMessages(host.clearPrompt(p.promptID, reason: .expired))
        XCTAssertEqual(clear, [.promptClear(PromptClearBody(promptID: p.promptID, reason: .expired))])
    }

    func testOnlyTheShowingConnectionMayAnswer() {
        let core = makeCore()
        let signer = paired(core)
        let (a, _, _) = connect(core, signer)
        let (b, remoteB, _) = connect(core, signer)
        let p = open(core)
        _ = a.showPrompt(p, now: 0)
        // B is eligible but was never shown this prompt.
        XCTAssertTrue(b.canShowPrompts)
        XCTAssertEqual(answer(remoteB, b, p.promptID, allow: true), [])
        XCTAssertEqual(core.claudePrompts.open.count, 1)
    }

    func testFirstAnswerWinsAndOthersAreCleared() {
        let core = makeCore()
        let signer = paired(core)
        let (a, remoteA, _) = connect(core, signer)
        let (b, remoteB, _) = connect(core, signer)
        let p = open(core)
        _ = a.showPrompt(p, now: 0)
        _ = deliver(b.showPrompt(p, now: 0), to: remoteB)
        XCTAssertEqual(answer(remoteA, a, p.promptID, allow: false).count, 1)
        // DeckHost then clears the prompt everywhere; the answering connection gets nothing.
        XCTAssertEqual(a.clearPrompt(p.promptID, reason: .answered), [])
        let cleared = deliver(b.clearPrompt(p.promptID, reason: .answered), to: remoteB)
        XCTAssertEqual(cleared, [.promptClear(PromptClearBody(promptID: p.promptID, reason: .answered))])
        XCTAssertEqual(answer(remoteB, b, p.promptID, allow: true), [])
    }

    func testMalformedOrUnknownIDsAreSilentlyIgnored() throws {
        let core = makeCore()
        let (host, _, _) = connect(core, paired(core))
        let p = open(core)
        _ = host.showPrompt(p, now: 0)
        for id in [p.promptID.uppercased(), "", "x", ClaudePromptRegistry.newPromptID()] {
            XCTAssertEqual(host.receive(frame(.promptAnswer(PromptAnswerBody(promptID: id, allow: true)), id: 50),
                                        now: 1), [], id)
        }
        let numeric = Data(#"{"type":"prompt.answer","id":51,"body":{"promptID":7,"allow":true}}"#.utf8)
        XCTAssertEqual(host.receive(numeric, now: 1), [])
        // `allow` that is not a boolean is `bad_message`.
        let bad = Data(#"{"type":"prompt.answer","id":52,"body":{"promptID":"\#(p.promptID)","allow":"yes"}}"#.utf8)
        XCTAssertEqual(sentMessages(host.receive(bad, now: 1)), [.error(ErrorBody(code: .badMessage))])
        XCTAssertEqual(core.claudePrompts.open.count, 1)
    }

    // MARK: Which devices (security.md 5.5)

    func testUnmarkedDeviceSeesNothingAndCannotAnswer() {
        let core = makeCore()
        let (host, remote, _) = connect(core, paired(core, flagged: false))
        XCTAssertFalse(host.canShowPrompts)
        let p = open(core)
        XCTAssertEqual(host.showPrompt(p, now: 0), [])
        XCTAssertEqual(answer(remote, host, p.promptID, allow: true), [])
    }

    func testVPNConnectionNeverSeesOrAnswersPrompts() {
        let core = makeCore()
        let signer = paired(core)
        let (vpn, remote, _) = connect(core, signer, overVPN: true)
        XCTAssertFalse(vpn.canShowPrompts)
        let p = open(core)
        XCTAssertEqual(vpn.showPrompt(p, now: 0), [])
        XCTAssertEqual(vpn.syncPrompts(now: 0), [])
        XCTAssertEqual(answer(remote, vpn, p.promptID, allow: true), [])
        // Even if the host had shown it, a VPN connection's answer is not accepted.
        XCTAssertEqual(core.claudePrompts.open.count, 1)
    }

    func testSettingOffShowsNothingAndIgnoresAnswers() {
        let core = makeCore(approvals: false)
        let (host, _, _) = connect(core, paired(core))
        XCTAssertFalse(host.canShowPrompts)
        XCTAssertNil(core.openClaudePrompt(request, now: 0))

        let on = makeCore()
        let (h2, r2, _) = connect(on, paired(on))
        let p = open(on)
        _ = h2.showPrompt(p, now: 0)
        var config = on.config
        config.settings.claudeApprovals = false
        on.replaceConfig(config)
        XCTAssertEqual(answer(r2, h2, p.promptID, allow: true), [])
        // DeckHost cancels all prompts and syncs: the card goes with `cancelled`.
        XCTAssertEqual(on.cancelAllClaudePrompts().map(\.promptID), [p.promptID])
        XCTAssertEqual(sentMessages(h2.syncPrompts(now: 1)),
                       [.promptClear(PromptClearBody(promptID: p.promptID, reason: .cancelled))])
    }

    func testUnmarkingADeviceClearsItsCardsAtOnce() {
        let core = makeCore()
        let signer = paired(core)
        let (host, remote, _) = connect(core, signer)
        let p = open(core)
        _ = host.showPrompt(p, now: 0)
        core.setClaudeApprovals(deviceID: DeckCrypto.deviceID(publicKey: signer.publicKey), false)
        XCTAssertEqual(sentMessages(host.syncPrompts(now: 1)),
                       [.promptClear(PromptClearBody(promptID: p.promptID, reason: .cancelled))])
        XCTAssertEqual(answer(remote, host, p.promptID, allow: true), [])
        // Marking it again shows the still open prompt with its remaining time.
        core.setClaudeApprovals(deviceID: DeckCrypto.deviceID(publicKey: signer.publicKey), true)
        guard case .promptShow(let body)? = sentMessages(host.syncPrompts(now: 20)).first else { return XCTFail() }
        XCTAssertEqual(body.promptID, p.promptID)
        XCTAssertEqual(body.expiresIn, 40)
    }

    func testReconnectGetsOpenPromptsAgainWithRemainingTime() {
        let core = makeCore()
        let signer = paired(core)
        let p = open(core, now: 0)
        let (_, _, outs) = connect(core, signer, now: 25)
        let shows = outs.compactMap { o -> PromptShowBody? in if case .promptShow(let b) = o { return b }; return nil }
        XCTAssertEqual(shows.map(\.promptID), [p.promptID], "same promptID, no new one")
        XCTAssertEqual(shows.first?.expiresIn, 35)
        XCTAssertEqual(core.claudePrompts.open.count, 1)
    }

    func testClosedConnectionForgetsWhatItWasShown() {
        let core = makeCore()
        let (host, _, _) = connect(core, paired(core))
        let p = open(core)
        _ = host.showPrompt(p, now: 0)
        host.transportClosed()
        XCTAssertTrue(host.shownPrompts.isEmpty)
        XCTAssertEqual(host.clearPrompt(p.promptID, reason: .cancelled), [])
    }

    // MARK: Capability and limits (protocol.md 2, 7.7)

    /// Hello and auth by hand, so the remote's capabilities can be chosen.
    func rawAuthed(_ core: HostCore, _ signer: SoftwareDeviceSigner, capabilities: [String]) throws -> HostConnection {
        let cb = DeckCrypto.randomBytes(32)
        let host = HostConnection(core: core, channelBinding: cb, address: "10.0.0.3", now: 0)
        let hello = HelloBody(protocol: DeckProtocol.supported, app: remoteApp, role: .remote, device: device,
                              capabilities: capabilities)
        let replies = sentMessages(host.receive(frame(.hello(hello), id: 1), now: 0))
        guard case .hello(let h)? = replies.first, case .authChallenge(let c)? = replies.last else {
            XCTFail("handshake failed: \(replies)"); throw HandshakeFailed()
        }
        XCTAssertTrue(h.capabilities.contains(ClaudePermission.capability), "the host always declares it")
        let nonce = try XCTUnwrap(Base64URL.decode(c.nonce))
        let sig = try signer.sign(Transcript.auth(hostID: core.hostID, nonce: nonce, channelBinding: cb))
        let id = DeckCrypto.deviceID(publicKey: signer.publicKey)
        _ = host.receive(frame(.authResponse(AuthResponseBody(deviceID: id, signature: Base64URL.encode(sig))), id: 2),
                         now: 0)
        XCTAssertTrue(host.isAuthenticated)
        return host
    }

    func testWithoutCapabilityPromptAnswerIsUnknownTypeAndNothingIsShown() throws {
        let core = makeCore()
        let host = try rawAuthed(core, paired(core), capabilities: ["icons.v1"])
        XCTAssertFalse(host.canShowPrompts)
        let p = open(core)
        XCTAssertEqual(host.showPrompt(p, now: 0), [])
        let out = host.receive(frame(.promptAnswer(PromptAnswerBody(promptID: p.promptID, allow: true)), id: 9), now: 1)
        XCTAssertEqual(sentMessages(out), [.error(ErrorBody(code: .unknownType))])
        XCTAssertEqual(core.claudePrompts.open.count, 1)
    }

    func testPromptAnswerBeforeAuthClosesTheConnection() {
        let core = makeCore()
        let host = HostConnection(core: core, channelBinding: DeckCrypto.randomBytes(32), address: "10.0.0.4", now: 0)
        let out = host.receive(frame(.promptAnswer(PromptAnswerBody(promptID: ClaudePromptRegistry.newPromptID(),
                                                                    allow: true))), now: 0)
        XCTAssertEqual(out.last, .close)
    }

    func testOversizedAnswerIsDropped() throws {
        let core = makeCore()
        let host = try rawAuthed(core, paired(core), capabilities: [ClaudePermission.capability])
        let p = open(core)
        _ = host.showPrompt(p, now: 0)
        let pad = String(repeating: "a", count: 4096)
        let big = Data(#"{"type":"prompt.answer","body":{"promptID":"\#(p.promptID)","allow":true,"pad":"\#(pad)"}}"#.utf8)
        XCTAssertGreaterThan(big.count, ClaudePermission.answerMaxBytes)
        XCTAssertEqual(host.receive(big, now: 1), [])
        XCTAssertEqual(core.claudePrompts.open.count, 1)
    }

    func testMoreThanTenAnswersPerSecondAreDropped() throws {
        let core = makeCore()
        let host = try rawAuthed(core, paired(core), capabilities: [ClaudePermission.capability])
        let p = open(core)
        _ = host.showPrompt(p, now: 0)
        for _ in 0..<10 {
            _ = host.receive(frame(.promptAnswer(PromptAnswerBody(promptID: "junk", allow: true))), now: 1)
        }
        let valid = frame(.promptAnswer(PromptAnswerBody(promptID: p.promptID, allow: true)))
        XCTAssertEqual(host.receive(valid, now: 1.5), [], "the 11th within a second is dropped")
        XCTAssertEqual(core.claudePrompts.open.count, 1)
        let later = host.receive(valid, now: 2.1)
        guard case .promptAnswered(p.promptID, .allow, _)? = later.first else { return XCTFail("\(later)") }
    }

    func testFourOpenPromptsAtMost() {
        let core = makeCore()
        for _ in 0..<4 { XCTAssertNotNil(core.openClaudePrompt(request, now: 0)) }
        XCTAssertNil(core.openClaudePrompt(request, now: 0))
    }

    // MARK: Remote side (protocol.md 7.7, K7)

    func testRemoteSendsNothingWhileNotConnected() {
        let core = makeCore()
        let signer = paired(core)
        let remote = RemoteSession(mode: .connect(hostID: core.hostID), signer: signer,
                                   channelBinding: DeckCrypto.randomBytes(32), app: remoteApp, device: device, now: 0)
        XCTAssertEqual(remote.answerPrompt(promptID: ClaudePromptRegistry.newPromptID(), allow: true), [])
        let (_, connected, _) = connect(core, signer)
        XCTAssertEqual(connected.answerPrompt(promptID: "not-an-id", allow: true), [])
        XCTAssertEqual(connected.answerPrompt(promptID: ClaudePromptRegistry.newPromptID(), allow: true).count, 1)
    }

    func testRemoteIgnoresPromptsFromAHostWithoutTheCapability() throws {
        let core = makeCore()
        let signer = paired(core)
        let cb = DeckCrypto.randomBytes(32)
        let remote = RemoteSession(mode: .connect(hostID: core.hostID), signer: signer, channelBinding: cb,
                                   app: remoteApp, device: device, now: 0)
        _ = remote.start()
        let hello = HelloBody(selected: 1, hostID: core.hostID, app: app, role: .host, capabilities: ["icons.v1"])
        _ = remote.receive(try WireCoding.encode(Envelope(re: 1, .hello(hello))), now: 0)
        XCTAssertFalse(remote.hostSupportsPrompts)
        _ = remote.receive(frame(.authOK), now: 0)
        XCTAssertTrue(remote.isAuthenticated)
        let show = PromptShowBody(promptID: ClaudePromptRegistry.newPromptID(), folder: nil, tool: "Bash",
                                  summary: "ls", truncated: false, canAllow: true, reason: nil, expiresIn: 60)
        XCTAssertEqual(remote.receive(frame(.promptShow(show)), now: 0), [])
        XCTAssertEqual(remote.answerPrompt(promptID: show.promptID, allow: true), [])
    }
}

private struct HandshakeFailed: Error {}
