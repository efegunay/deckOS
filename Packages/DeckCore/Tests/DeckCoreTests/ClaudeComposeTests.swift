import XCTest
@testable import DeckCore

/// Typed text to Claude (security.md 5.16 "Typed text", protocol.md 7.8): the one remote → host
/// message that carries text. Every gate of a fixed reply, plus its own capability and device mark.
final class ClaudeComposeTests: XCTestCase {
    let app = AppInfo(name: "DeckHost", version: "0.1.0", build: "1")
    let remoteApp = AppInfo(name: "DeckRemote", version: "0.1.0", build: "1")

    func makeCore(replies: Bool = true) -> HostCore {
        var config = HostConfig(pages: [PageConfig(pageID: "p1", title: "Claude", controls: [
            ControlConfig(controlID: "reply", kind: .key, col: 0, row: 0, title: "Continue",
                          action: .claudeReply(text: "Continue")),
            ControlConfig(controlID: "write", kind: .key, col: 1, row: 0, title: "Write", action: .claudeCompose),
            ControlConfig(controlID: "reply2", kind: .key, col: 2, row: 0, title: "Tests",
                          action: .claudeReply(text: "Run the tests")),
            ControlConfig(controlID: "off", kind: .key, col: 3, row: 0, title: "Off",
                          action: .claudeReply(text: "x"), enabled: false),
            ControlConfig(controlID: "other", kind: .key, col: 4, row: 0, title: "Other", action: .mediaKey(.playPause)),
        ])])
        config.settings.claudeReplies = replies
        return HostCore(hostID: DeckCrypto.newHostID(), registry: DeviceRegistry(), config: config,
                        grid: Grid(columns: 5, rows: 3), app: app,
                        supportedActions: [.claudeReply, .claudeTarget, .claudeCompose, .mediaKey])
    }

    func paired(_ core: HostCore, approvals: Bool = true, compose: Bool = true,
                confirm: Bool = false) -> SoftwareDeviceSigner {
        let signer = SoftwareDeviceSigner()
        core.registryAddForTests(signer)
        let id = DeckCrypto.deviceID(publicKey: signer.publicKey)
        core.setClaudeApprovals(deviceID: id, approvals)
        core.setClaudeCompose(deviceID: id, compose)
        core.setClaudeComposeConfirm(deviceID: id, confirm)
        return signer
    }

    final class Link {
        let host: HostConnection
        let remote: RemoteSession
        var results: [ClaudeComposeResultBody] = []
        var errors: [ErrorCode] = []
        init(_ host: HostConnection, _ remote: RemoteSession) {
            self.host = host
            self.remote = remote
        }

        /// Runs frames both ways; returns the host's non-send outputs.
        @discardableResult
        func pump(_ start: [RemoteOutput], now: Double) -> [HostOutput] {
            var toHost: [Data] = [], toRemote: [Data] = [], out: [HostOutput] = []
            for o in start { if case .send(let d) = o { toHost.append(d) } }
            while !toHost.isEmpty || !toRemote.isEmpty {
                if !toHost.isEmpty {
                    for o in host.receive(toHost.removeFirst(), now: now) {
                        if case .send(let d) = o { toRemote.append(d) } else { out.append(o) }
                    }
                }
                if !toRemote.isEmpty {
                    for o in remote.receive(toRemote.removeFirst(), now: now) {
                        switch o {
                        case .send(let d): toHost.append(d)
                        case .composeResult(let r): results.append(r)
                        case .hostError(let e): errors.append(e.code)
                        default: break
                        }
                    }
                }
            }
            return out
        }

        func deliver(_ outs: [HostOutput], now: Double) {
            for o in outs {
                guard case .send(let d) = o else { continue }
                for r in remote.receive(d, now: now) {
                    if case .composeResult(let b) = r { results.append(b) }
                }
            }
        }

        func compose(_ text: String, control: String = "write", now: Double) -> [HostOutput] {
            pump(remote.compose(controlID: control, text: text), now: now)
        }
    }

    func connect(_ core: HostCore, _ signer: SoftwareDeviceSigner, overVPN: Bool = false,
                 declares: Bool = true) -> Link {
        let cb = DeckCrypto.randomBytes(32)
        let host = HostConnection(core: core, channelBinding: cb, address: "10.0.0.2", now: 0, overVPN: overVPN)
        let remote = RemoteSession(mode: .connect(hostID: core.hostID), signer: signer, channelBinding: cb,
                                   app: remoteApp, device: DeviceInfo(kind: "ipad", name: "iPad"), now: 0)
        let link = Link(host, remote)
        var start = remote.start()
        if !declares, case .send(let data)? = start.first,
           var obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
           var body = obj["body"] as? [String: Any] {
            // An older remote: no `claudeCompose.v1` in its `hello`.
            body["capabilities"] = ["icons.v1", ClaudePermission.capability]
            obj["body"] = body
            start = [.send(try! JSONSerialization.data(withJSONObject: obj))]
        }
        link.pump(start, now: 0)
        XCTAssertTrue(remote.isAuthenticated)
        return link
    }

    func sent(_ outs: [HostOutput]) -> [(channel: Int, text: String, confirm: Bool)] {
        outs.compactMap {
            if case .claudeCompose(let c, let t, _, _, let confirm) = $0 { return (c, t, confirm) }
            return nil
        }
    }

    // MARK: Wire

    func testMessagesCodeAndOnlyComposeIsNewFromTheRemote() throws {
        let env = Envelope(id: 4, .claudeCompose(ClaudeComposeBody(controlID: "write", text: "Devam et")))
        let data = try WireCoding.encode(env)
        XCTAssertEqual(try WireCoding.decode(data), env)
        let obj = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        XCTAssertEqual(obj["type"] as? String, "claude.compose")
        let result = Envelope(re: 4, .claudeComposeResult(.failed(.targetChanged)))
        XCTAssertEqual(try WireCoding.decode(try WireCoding.encode(result)), result)
        XCTAssertEqual(ClaudeComposeResultBody.failed(.rateLimited).failure, .rateLimited)
        XCTAssertNil(ClaudeComposeResultBody(ok: false, reason: "new_reason").failure)

        XCTAssertEqual(MessageType.claudeCompose.hostHandlingFromRemote(authenticated: true), .accept)
        XCTAssertEqual(MessageType.claudeCompose.hostHandlingFromRemote(authenticated: false), .close)
        XCTAssertEqual(MessageType.claudeComposeResult.hostHandlingFromRemote(authenticated: true),
                       .reject(.badMessage))
        XCTAssertEqual(MessageType.claudeComposeResult.hostHandlingFromRemote(authenticated: false), .close)
    }

    func testActionAndKeyState() throws {
        let action = Action.claudeCompose
        XCTAssertEqual(try JSONDecoder().decode(Action.self, from: Data(#"{"type":"claude.compose"}"#.utf8)), action)
        XCTAssertEqual(try JSONDecoder().decode(Action.self, from: try JSONEncoder().encode(action)), action)
        XCTAssertTrue(action.isClaudeChannel)
        XCTAssertTrue(action.runsOnce)
        XCTAssertTrue(action.isEditorWritable)
        XCTAssertNotNil(KeySymbols.symbol(for: action))

        let core = makeCore()
        XCTAssertEqual(core.controlStates()["write"]?.subtitle, "No open session")
        XCTAssertEqual(core.controlStates()["write"]?.compose, [])
        _ = core.claudeChannels.add(ClaudeChannel(id: 1, claudePID: 10, cwd: "/u/deckOS"))
        let state = try XCTUnwrap(core.controlStates()["write"])
        XCTAssertEqual(state.subtitle, "→ deckOS")
        XCTAssertEqual(state.enabled, true)
        // Chips: enabled fixed replies in page order; their text stays on the Mac.
        XCTAssertEqual(state.compose, ["reply", "reply2"])
        XCTAssertNil(core.controlStates()["reply"]?.compose)
        // A patch carries the field and deletes it.
        let patch = ControlStatePatch(diff: ControlState(), state)
        let decoded = try JSONDecoder().decode(ControlStatePatch.self, from: try JSONEncoder().encode(patch))
        XCTAssertEqual(ControlState().applying(decoded).compose, ["reply", "reply2"])
        XCTAssertNil(state.applying(ControlStatePatch(diff: state, ControlState())).compose)
    }

    func testDeviceFieldsDefaultOffAndDecodeOldFiles() throws {
        let old = #"{"deviceID":"d","name":"iPad","publicKey":"k","pairedAt":"2026-12-01T00:00:00Z","claudeApprovals":true}"#
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let device = try decoder.decode(PairedDevice.self, from: Data(old.utf8))
        XCTAssertFalse(device.claudeCompose)
        XCTAssertFalse(device.claudeComposeConfirm)
        var registry = DeviceRegistry(devices: [device])
        registry.setClaudeCompose(id: "d", true)
        registry.setClaudeComposeConfirm(id: "d", true)
        XCTAssertTrue(registry.device(id: "d")!.claudeCompose)
        XCTAssertTrue(registry.device(id: "d")!.claudeComposeConfirm)
        // Re-pairing replaces the record: both off again.
        registry.add(PairedDevice(deviceID: "d", name: "iPad", publicKey: "k", pairedAt: Date()))
        XCTAssertFalse(registry.device(id: "d")!.claudeCompose)
    }

    // MARK: Over a connection

    func testTypedTextGoesToTheShownTarget() {
        let core = makeCore()
        _ = core.claudeChannels.add(ClaudeChannel(id: 1, claudePID: 10, cwd: "/u/deckOS"))
        let link = connect(core, paired(core))
        XCTAssertTrue(link.host.canTypeToClaude)
        XCTAssertTrue(link.remote.hostSupportsCompose)
        let out = link.compose("Evet, README'yi de güncelle.\nSonra PR aç.", now: 1)
        XCTAssertEqual(sent(out).map(\.channel), [1])
        XCTAssertEqual(sent(out).map(\.text), ["Evet, README'yi de güncelle.\nSonra PR aç."])
        XCTAssertEqual(sent(out).map(\.confirm), [false])
        // DeckHost answers after writing; the remote matches it to its open message.
        XCTAssertNotNil(link.remote.pendingCompose)
        if case .claudeCompose(_, _, _, let messageID, _)? = out.first {
            link.deliver(link.host.composeResult(.sent, re: messageID), now: 1)
        }
        XCTAssertEqual(link.results, [.sent])
        XCTAssertNil(link.remote.pendingCompose)

        // A newer session connects; this iPad has not been told yet: nothing goes.
        _ = core.claudeChannels.add(ClaudeChannel(id: 2, claudePID: 20, cwd: "/u/mixr"))
        XCTAssertTrue(sent(link.compose("Devam", now: 10)).isEmpty)
        XCTAssertEqual(link.results.last, .failed(.targetChanged))
        // The new target went out with the refusal: the next one goes there.
        XCTAssertEqual(sent(link.compose("Devam", now: 11)).map(\.channel), [2])
        XCTAssertTrue(link.host.mayStillSendCompose(controlID: "write", channelID: 2))
        XCTAssertFalse(link.host.mayStillSendCompose(controlID: "write", channelID: 1))
        XCTAssertFalse(link.host.mayStillSendCompose(controlID: "reply", channelID: 2))
    }

    func testRefusals() {
        let core = makeCore()
        _ = core.claudeChannels.add(ClaudeChannel(id: 1, claudePID: 10, cwd: "/u/deckOS"))
        let link = connect(core, paired(core))
        // Raw frames bypass the remote's own checks; the host must refuse them itself.
        func hostAnswer(_ text: String, control: String = "write", now: Double) -> (sent: Bool, result: ClaudeComposeResultBody?) {
            let frame = try! WireCoding.encode(Envelope(id: 99, .claudeCompose(
                ClaudeComposeBody(controlID: control, text: text))))
            var result: ClaudeComposeResultBody?
            var went = false
            for o in link.host.receive(frame, now: now) {
                if case .send(let d) = o, case .claudeComposeResult(let r)? = (try? WireCoding.decode(d))?.message {
                    result = r
                }
                if case .claudeCompose = o { went = true }
            }
            return (went, result)
        }
        XCTAssertEqual(hostAnswer("x\u{200B}", now: 1).result, .failed(.invalidText))
        XCTAssertEqual(hostAnswer(String(repeating: "a", count: 501), now: 2).result, .failed(.invalidText))
        XCTAssertEqual(hostAnswer("hi", control: "reply", now: 3).result, .failed(.notAllowed))
        XCTAssertEqual(hostAnswer("hi", control: "other", now: 4).result, .failed(.notAllowed))
        XCTAssertEqual(hostAnswer("hi", control: "nope", now: 5).result, .failed(.notAllowed))
        XCTAssertTrue(hostAnswer("hi", now: 6).sent)
        // 3 s per session, shared with fixed replies.
        XCTAssertEqual(hostAnswer("hi", now: 7.5).result, .failed(.rateLimited))
        XCTAssertTrue(hostAnswer("hi", now: 9.1).sent)
        // 1 per second per connection: the second arrival in the same second is dropped unanswered.
        let dropped = hostAnswer("hi", now: 9.5)
        XCTAssertFalse(dropped.sent)
        XCTAssertNil(dropped.result)
        // An oversized frame is dropped.
        XCTAssertNil(hostAnswer(String(repeating: "a", count: 4200), now: 20).result)

        // The remote's own checks: invalid text and a second open message send nothing.
        XCTAssertTrue(link.remote.compose(controlID: "write", text: "x\u{202E}").isEmpty)
        link.remote.abandonCompose()
        XCTAssertFalse(link.remote.compose(controlID: "write", text: "ok").isEmpty)
        XCTAssertTrue(link.remote.compose(controlID: "write", text: "ok").isEmpty)
    }

    func testGates() {
        let core = makeCore()
        _ = core.claudeChannels.add(ClaudeChannel(id: 1, claudePID: 10, cwd: "/u/deckOS"))
        // Marked for replies but not for typing.
        let replyOnly = connect(core, paired(core, compose: false))
        XCTAssertTrue(replyOnly.host.canReplyToClaude)
        XCTAssertFalse(replyOnly.host.canTypeToClaude)
        XCTAssertTrue(sent(replyOnly.compose("hi", now: 1)).isEmpty)
        XCTAssertEqual(replyOnly.results, [.failed(.notAllowed)])
        // Typing marked but replies not: typing needs both.
        let typeOnly = connect(core, paired(core, approvals: false, compose: true))
        XCTAssertFalse(typeOnly.host.canTypeToClaude)
        XCTAssertTrue(sent(typeOnly.compose("hi", now: 2)).isEmpty)
        // Over VPN: never.
        let vpn = connect(core, paired(core), overVPN: true)
        XCTAssertFalse(vpn.host.canTypeToClaude)
        XCTAssertTrue(sent(vpn.compose("hi", now: 3)).isEmpty)
        XCTAssertEqual(vpn.results, [.failed(.notAllowed)])
        // A remote that did not declare the capability: the type does not exist.
        let old = connect(core, paired(core), declares: false)
        XCTAssertFalse(old.host.canTypeToClaude)
        let frame = try! WireCoding.encode(Envelope(id: 7, .claudeCompose(ClaudeComposeBody(controlID: "write", text: "hi"))))
        let answer = old.host.receive(frame, now: 4).compactMap { o -> ErrorCode? in
            if case .send(let d) = o, case .error(let e)? = (try? WireCoding.decode(d))?.message { return e.code }
            return nil
        }
        XCTAssertEqual(answer, [.unknownType])
        // Not authenticated: the connection closes.
        let fresh = HostConnection(core: core, channelBinding: Data(count: 32), address: "10.0.0.3", now: 0)
        XCTAssertEqual(fresh.receive(frame, now: 1), [.close])
    }

    func testNoSessionAndRepliesOff() {
        let core = makeCore()
        let link = connect(core, paired(core))
        XCTAssertTrue(sent(link.compose("hi", now: 10)).isEmpty)
        XCTAssertEqual(link.results, [.failed(.noSession)])
        // Replies off on the Mac.
        _ = core.claudeChannels.add(ClaudeChannel(id: 3, claudePID: 30, cwd: "/u/x"))
        link.deliver(link.host.statesChanged(), now: 15)
        XCTAssertTrue(link.host.canTypeToClaude)
        var config = core.config
        config.settings.claudeReplies = false
        core.replaceConfig(config)
        XCTAssertFalse(link.host.canTypeToClaude)
        XCTAssertTrue(sent(link.compose("hi", now: 20)).isEmpty)
    }

    func testConfirmOnMacPerDeviceOrPerKey() {
        let core = makeCore()
        _ = core.claudeChannels.add(ClaudeChannel(id: 1, claudePID: 10, cwd: "/u/deckOS"))
        let confirmed = connect(core, paired(core, confirm: true))
        XCTAssertEqual(sent(confirmed.compose("hi", now: 1)).map(\.confirm), [true])
        let plain = connect(core, paired(core))
        XCTAssertEqual(sent(plain.compose("hi", now: 5)).map(\.confirm), [false])
        var config = core.config
        config.pages[0].controls[1].confirmOnMac = true
        core.replaceConfig(config)
        plain.remote.abandonCompose()
        XCTAssertEqual(sent(plain.compose("hi", now: 10)).map(\.confirm), [true])
    }

    func testConfirmedSendsCountTheLimitAtDelivery() {
        let core = makeCore()
        _ = core.claudeChannels.add(ClaudeChannel(id: 1, claudePID: 10, cwd: "/u/deckOS"))
        let a = connect(core, paired(core, confirm: true))
        let b = connect(core, paired(core, confirm: true))
        // Two confirmations wait on the Mac; arrival does not use up the 3 s limit.
        XCTAssertEqual(sent(a.compose("one", now: 1)).map(\.confirm), [true])
        XCTAssertEqual(sent(b.compose("two", now: 2)).map(\.confirm), [true])
        // Approving both at once: only the first goes (Codex P1 on PR 97).
        XCTAssertTrue(a.host.allowConfirmedSend(channelID: 1, now: 6))
        XCTAssertFalse(b.host.allowConfirmedSend(channelID: 1, now: 6.5))
        XCTAssertFalse(a.host.allowConfirmedSend(channelID: 2, now: 20))
        // A delivered send counts for a later typed text without confirmation too.
        let plain = connect(core, paired(core))
        XCTAssertTrue(sent(plain.compose("three", now: 7)).isEmpty)
        XCTAssertEqual(plain.results.last, .failed(.rateLimited))
    }

    func testErrorAnsweringComposeCountsAsNotSent() {
        let core = makeCore()
        let link = connect(core, paired(core))
        _ = link.remote.compose(controlID: "write", text: "hi")
        let id = link.remote.pendingCompose
        XCTAssertNotNil(id)
        let error = try! WireCoding.encode(Envelope(re: id, .error(ErrorBody(code: .badMessage))))
        XCTAssertEqual(link.remote.receive(error, now: 1), [.composeResult(.failed(.notSent))])
        XCTAssertNil(link.remote.pendingCompose)
        // A result for another id is ignored.
        _ = link.remote.compose(controlID: "write", text: "hi")
        let stray = try! WireCoding.encode(Envelope(re: 12345, .claudeComposeResult(.sent)))
        XCTAssertEqual(link.remote.receive(stray, now: 2), [])
    }
}
