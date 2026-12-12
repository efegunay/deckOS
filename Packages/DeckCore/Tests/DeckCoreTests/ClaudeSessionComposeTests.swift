import XCTest
@testable import DeckCore

/// "Write" from a Claude session's detail (protocol.md 7.8 "From a session", security.md 5.16):
/// session rows carry their channel helper's id, `claude.select` makes it the target, and
/// `claude.compose` without a key sends there with every other gate of typed text.
final class ClaudeSessionComposeTests: XCTestCase {
    let app = AppInfo(name: "DeckHost", version: "0.1.0", build: "1")
    let remoteApp = AppInfo(name: "DeckRemote", version: "0.1.0", build: "1")

    /// No `claude.compose` key anywhere: the detail needs none.
    func makeCore(replies: Bool = true) -> HostCore {
        var config = HostConfig(pages: [PageConfig(pageID: "claude", title: "Claude", controls: [
            ControlConfig(controlID: "list", kind: .key, col: 0, row: 0, colSpan: 3, rowSpan: 2,
                          show: .claudeSessionList),
        ])])
        config.settings.claudeReplies = replies
        let core = HostCore(hostID: DeckCrypto.newHostID(), registry: DeviceRegistry(), config: config,
                            grid: Grid(columns: 5, rows: 3), app: app,
                            supportedActions: [.claudeReply, .claudeTarget, .claudeCompose])
        _ = core.claudeChannels.add(ClaudeChannel(id: 1, claudePID: 10, cwd: "/u/deckOS"))
        _ = core.claudeChannels.add(ClaudeChannel(id: 2, claudePID: 20, cwd: "/u/mixr"))
        return core
    }

    func paired(_ core: HostCore, compose: Bool = true) -> SoftwareDeviceSigner {
        let signer = SoftwareDeviceSigner()
        core.registryAddForTests(signer)
        let id = DeckCrypto.deviceID(publicKey: signer.publicKey)
        core.setClaudeApprovals(deviceID: id, true)
        core.setClaudeCompose(deviceID: id, compose)
        return signer
    }

    final class Link {
        let host: HostConnection
        let remote: RemoteSession
        var results: [ClaudeComposeResultBody] = []
        var selectFailed = 0
        var errors: [ErrorCode] = []
        init(_ host: HostConnection, _ remote: RemoteSession) {
            self.host = host
            self.remote = remote
        }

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
                        case .selectFailed: selectFailed += 1
                        case .hostError(let e): errors.append(e.code)
                        default: break
                        }
                    }
                }
            }
            return out
        }

        /// What DeckHost does with `claudeTargetChanged`: every connection gets the new states.
        func select(_ channel: Int, now: Double) -> [HostOutput] {
            let out = pump(remote.select(channelID: channel), now: now)
            if out.contains(where: { if case .claudeTargetChanged = $0 { return true } else { return false } }) {
                deliver(host.statesChanged(), now: now)
            }
            return out
        }

        func deliver(_ outs: [HostOutput], now: Double) {
            for o in outs {
                guard case .send(let d) = o else { continue }
                _ = remote.receive(d, now: now)
            }
        }

        func write(_ text: String, now: Double) -> [HostOutput] {
            pump(remote.compose(controlID: nil, text: text), now: now)
        }

        /// A key-less compose naming `channel`, sent past the remote's own checks.
        func writeRaw(_ text: String, channel: Int, id: Int = 90, now: Double) -> [HostOutput] {
            let body = ClaudeComposeBody(controlID: nil, text: text, channelID: channel)
            let frame = try! WireCoding.encode(Envelope(id: id, .claudeCompose(body)))
            var out: [HostOutput] = []
            for o in host.receive(frame, now: now) {
                if case .send(let d) = o {
                    // The remote ignores results it did not wait for; read the frame itself.
                    if case .claudeComposeResult(let c)? = (try? WireCoding.decode(d))?.message {
                        results.append(c)
                    }
                } else { out.append(o) }
            }
            return out
        }
    }

    func connect(_ core: HostCore, _ signer: SoftwareDeviceSigner, overVPN: Bool = false,
                 capabilities: [String]? = nil) -> Link {
        let cb = DeckCrypto.randomBytes(32)
        let host = HostConnection(core: core, channelBinding: cb, address: "10.0.0.2", now: 0, overVPN: overVPN)
        let remote = RemoteSession(mode: .connect(hostID: core.hostID), signer: signer, channelBinding: cb,
                                   app: remoteApp, device: DeviceInfo(kind: "iphone", name: "iPhone"), now: 0)
        let link = Link(host, remote)
        var start = remote.start()
        if let capabilities, case .send(let data)? = start.first,
           var obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
           var body = obj["body"] as? [String: Any] {
            body["capabilities"] = capabilities
            obj["body"] = body
            start = [.send(try! JSONSerialization.data(withJSONObject: obj))]
        }
        link.pump(start, now: 0)
        XCTAssertTrue(remote.isAuthenticated)
        return link
    }

    func sent(_ outs: [HostOutput]) -> [(channel: Int, text: String, control: String?)] {
        outs.compactMap {
            if case .claudeCompose(let c, let t, let id, _, _) = $0 { return (c, t, id) }
            return nil
        }
    }

    func event(_ json: String) -> ClaudeChatHookEvent? {
        ClaudeChatHookEvent.parse(Data(json.utf8))
    }

    // MARK: Session rows

    /// A same-id `SessionStart` (`compact`) can come mid-turn and keeps "running"; a new id clears it.
    func testSessionStartKeepsRunningForTheSameSession() throws {
        var log = ClaudeChatLog()
        let prompt = try XCTUnwrap(event(#"{"session_id":"s-1","hook_event_name":"UserPromptSubmit","prompt":"go"}"#))
        log.apply(prompt, claudePID: 10, now: 1)
        XCTAssertTrue(log.body(claudePID: 10, target: "t").running)
        let compact = try XCTUnwrap(event(#"{"session_id":"s-1","hook_event_name":"SessionStart","source":"compact"}"#))
        log.apply(compact, claudePID: 10, now: 2)
        XCTAssertTrue(log.body(claudePID: 10, target: "t").running)
        let clear = try XCTUnwrap(event(#"{"session_id":"s-2","hook_event_name":"SessionStart","source":"clear"}"#))
        log.apply(clear, claudePID: 10, now: 3)
        XCTAssertFalse(log.body(claudePID: 10, target: "t").running)
        XCTAssertEqual(log.sessionID(claudePID: 10), "s-2")
    }

    func testSessionStartTiesTheRowToItsHelper() throws {
        XCTAssertEqual(event(#"{"session_id":"s-1","hook_event_name":"SessionStart","source":"startup"}"#),
                       ClaudeChatHookEvent(sessionID: "s-1", kind: .start, text: ""))
        XCTAssertNil(event(#"{"session_id":"bad id","hook_event_name":"SessionStart"}"#))
        let core = makeCore()
        XCTAssertFalse(core.refreshSessionChannels())
        core.claudeChat.apply(event(#"{"session_id":"s-1","hook_event_name":"SessionStart"}"#)!,
                              claudePID: 20, now: 0)
        // No entry, nothing running: it only names the session.
        XCTAssertEqual(core.claudeChat.body(claudePID: 20, target: ""), ClaudeChatBody(target: ""))
        XCTAssertTrue(core.refreshSessionChannels())
        XCTAssertEqual(core.dashboard.sessionChannels, ["s-1": 2])
        let info = core.dashboard.sessionDetail(ClaudeSessionInfo(sessionID: "s-1", status: .idle, since: 0,
                                                                  lastSeen: 1))
        XCTAssertEqual(info.channel, 2)
        XCTAssertNil(core.dashboard.sessionDetail(ClaudeSessionInfo(sessionID: "other", status: .idle,
                                                                    since: 0, lastSeen: 1)).channel)
        // A helper that cannot be a target (two helpers of one process) is not offered.
        _ = core.claudeChannels.add(ClaudeChannel(id: 3, claudePID: 20, cwd: "/u/mixr"))
        XCTAssertTrue(core.refreshSessionChannels())
        XCTAssertEqual(core.dashboard.sessionChannels, [:])
        // Off the wire: the remote keeps it, a non-positive id is dropped.
        XCTAssertEqual(TileRowInfo(channel: 7).checked.channel, 7)
        XCTAssertNil(TileRowInfo(channel: 0).checked.channel)
        let decoded = try JSONDecoder().decode(TileRowInfo.self, from: Data(#"{"active":1,"channel":2}"#.utf8))
        XCTAssertEqual(decoded.channel, 2)
    }

    // MARK: Select and write

    func testSelectThenWriteGoesToThatSession() {
        let core = makeCore()
        let link = connect(core, paired(core))
        XCTAssertTrue(link.remote.hostSupportsSessionCompose)
        XCTAssertEqual(core.claudeChannels.target?.id, 2)
        let out = link.select(1, now: 1)
        XCTAssertEqual(out.count, 1)
        XCTAssertEqual(core.claudeChannels.target?.id, 1)
        XCTAssertEqual(link.selectFailed, 0)
        let write = sent(link.write("Devam et", now: 2))
        XCTAssertEqual(write.map(\.channel), [1])
        XCTAssertEqual(write.map(\.text), ["Devam et"])
        XCTAssertNil(write.first?.control)
        XCTAssertTrue(link.host.mayStillSendCompose(controlID: nil, channelID: 1))
        XCTAssertFalse(link.host.mayStillSendCompose(controlID: nil, channelID: 2))
        // The 3 s per session rate still holds.
        link.remote.abandonCompose()
        XCTAssertTrue(sent(link.write("Again", now: 3)).isEmpty)
        XCTAssertEqual(link.results.last, .failed(.rateLimited))
    }

    func testTargetChangedElsewhereSendsNothing() {
        let core = makeCore()
        let a = connect(core, paired(core))
        let b = connect(core, paired(core))
        _ = a.select(1, now: 1)
        // b selects session 2 before a was told: a's text does not go to 2.
        XCTAssertEqual(b.select(2, now: 2).count, 1)
        XCTAssertTrue(sent(a.write("hi", now: 3)).isEmpty)
        XCTAssertEqual(a.results.last, .failed(.targetChanged))
    }

    /// DeckHost broadcasts a new target to every connection at once, so a's shown target already
    /// is 2. The text was written for session 1 and still sends nothing.
    func testTargetChangedElsewhereAfterBroadcastSendsNothing() {
        let core = makeCore()
        let a = connect(core, paired(core))
        let b = connect(core, paired(core))
        _ = a.select(1, now: 1)
        XCTAssertEqual(b.select(2, now: 2).count, 1)
        a.deliver(a.host.statesChanged(), now: 2)
        XCTAssertTrue(sent(a.write("hi", now: 3)).isEmpty)
        XCTAssertEqual(a.results.last, .failed(.targetChanged))
        XCTAssertEqual(core.claudeChannels.target?.id, 2)

        // Picking session 2 itself sends there.
        a.remote.abandonCompose()
        _ = a.select(2, now: 5)
        XCTAssertEqual(sent(a.write("hi", now: 6)).map(\.channel), [2])
    }

    /// A key-less compose without `channelID`, or naming another session, sends nothing.
    func testComposeMustNameTheTarget() throws {
        let core = makeCore()
        let link = connect(core, paired(core))
        _ = link.select(1, now: 1)
        let raw = try WireCoding.encode(Envelope(id: 70, .claudeCompose(ClaudeComposeBody(controlID: nil, text: "hi"))))
        XCTAssertTrue(sent(link.host.receive(raw, now: 2)).isEmpty)
        XCTAssertTrue(sent(link.writeRaw("hi", channel: 2, id: 71, now: 5)).isEmpty)
        XCTAssertEqual(link.results.last, .failed(.targetChanged))
        XCTAssertEqual(sent(link.writeRaw("hi", channel: 1, id: 72, now: 9)).map(\.channel), [1])
    }

    /// A select over the 1/s limit is answered, so the sheet does not open on the old session.
    func testDroppedSelectIsAnswered() {
        let core = makeCore()
        let link = connect(core, paired(core))
        _ = link.select(1, now: 1)
        XCTAssertTrue(link.select(2, now: 1.2).isEmpty)
        XCTAssertEqual(link.selectFailed, 1)
        XCTAssertEqual(core.claudeChannels.target?.id, 1)
        // No session picked any more: nothing is sent without a key.
        XCTAssertTrue(link.remote.compose(controlID: nil, text: "hi").isEmpty)
    }

    func testGates() {
        // Unknown or unfit channel: refused, target unchanged.
        let core = makeCore()
        let link = connect(core, paired(core))
        XCTAssertTrue(link.select(99, now: 1).isEmpty)
        XCTAssertEqual(link.selectFailed, 1)
        XCTAssertEqual(core.claudeChannels.target?.id, 2)

        // Device not marked "Can Type to Claude".
        let unmarked = connect(core, paired(core, compose: false))
        XCTAssertTrue(unmarked.select(1, now: 2).isEmpty)
        XCTAssertEqual(unmarked.selectFailed, 1)
        XCTAssertTrue(sent(unmarked.writeRaw("hi", channel: 2, now: 3)).isEmpty)
        XCTAssertEqual(unmarked.results.last, .failed(.notAllowed))

        // Replies off on the Mac.
        let off = makeCore(replies: false)
        let offLink = connect(off, paired(off))
        XCTAssertTrue(offLink.select(1, now: 1).isEmpty)
        XCTAssertTrue(sent(offLink.writeRaw("hi", channel: 2, now: 2)).isEmpty)
        XCTAssertEqual(offLink.results.last, .failed(.notAllowed))

        // Over VPN: never.
        let vpnCore = makeCore()
        let vpn = connect(vpnCore, paired(vpnCore), overVPN: true)
        XCTAssertTrue(vpn.select(1, now: 1).isEmpty)
        XCTAssertEqual(vpnCore.claudeChannels.target?.id, 2)
    }

    func testRemoteWithoutTheCapability() throws {
        let core = makeCore()
        let old = connect(core, paired(core), capabilities: ["icons.v1", ClaudePermission.capability,
                                                             ClaudeCompose.capability, ClaudeChat.capability])
        // The host answers a raw frame with unknown_type and changes nothing.
        let frame = try WireCoding.encode(Envelope(id: 50, .claudeSelect(ClaudeSelectBody(channelID: 1))))
        let out = old.host.receive(frame, now: 1)
        XCTAssertEqual(out.count, 1)
        old.deliver(out, now: 1)
        XCTAssertEqual(core.claudeChannels.target?.id, 2)
        // A key-less compose from it is not allowed either.
        let raw = try WireCoding.encode(Envelope(id: 51, .claudeCompose(ClaudeComposeBody(controlID: nil, text: "hi"))))
        XCTAssertTrue(sent(old.host.receive(raw, now: 2)).isEmpty)
    }

    func testSelectFramesAreLimited() throws {
        let core = makeCore()
        let link = connect(core, paired(core))
        let frame = try WireCoding.encode(Envelope(id: 60, .claudeSelect(ClaudeSelectBody(channelID: 1))))
        XCTAssertFalse(link.host.receive(frame, now: 1).isEmpty)
        XCTAssertEqual(core.claudeChannels.target?.id, 1)
        // A second one within the same second is refused with an error and changes nothing.
        let frame2 = try WireCoding.encode(Envelope(id: 61, .claudeSelect(ClaudeSelectBody(channelID: 2))))
        let out = link.host.receive(frame2, now: 1.5)
        XCTAssertEqual(out.count, 1)
        link.deliver(out, now: 1.5)
        XCTAssertEqual(core.claudeChannels.target?.id, 1)
    }

    func testWireShape() throws {
        let data = try WireCoding.encode(Envelope(id: 3, .claudeSelect(ClaudeSelectBody(channelID: 4))))
        let obj = try XCTUnwrap(try JSONSerialization.jsonObject(with: data) as? [String: Any])
        XCTAssertEqual(obj["type"] as? String, "claude.select")
        XCTAssertEqual((obj["body"] as? [String: Any])?["channelID"] as? Int, 4)
        XCTAssertEqual(MessageType(rawValue: "claude.select"), .claudeSelect)
        XCTAssertEqual(MessageType.claudeSelect.hostHandlingFromRemote(authenticated: true), .accept)
        let compose = try WireCoding.encode(Envelope(id: 4, .claudeCompose(ClaudeComposeBody(controlID: nil, text: "x"))))
        XCTAssertFalse(String(decoding: compose, as: UTF8.self).contains("controlID"))
    }
}
