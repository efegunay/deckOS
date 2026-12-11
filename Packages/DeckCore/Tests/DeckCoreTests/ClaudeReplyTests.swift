import XCTest
@testable import DeckCore

/// Fixed replies to Claude Code over channels (security.md 5.16): text rule, target choice,
/// gates per connection, "goes to the target the key showed", rate, import, MCP helper lines.
final class ClaudeReplyTests: XCTestCase {
    let app = AppInfo(name: "DeckHost", version: "0.1.0", build: "1")
    let remoteApp = AppInfo(name: "DeckRemote", version: "0.1.0", build: "1")

    // MARK: Text rule

    func testTextRuleAllowsVisibleTurkishText() {
        XCTAssertTrue(ClaudeReplyText.isValid("Continue"))
        XCTAssertTrue(ClaudeReplyText.isValid("Testleri çalıştır, sonra commit at!"))
        XCTAssertTrue(ClaudeReplyText.isValid("Şimdi: README'yi güncelle.\nSonra PR aç (#12) → bitti ✓"))
        XCTAssertTrue(ClaudeReplyText.isValid(String(repeating: "a", count: 500)))
    }

    func testTextRuleRejectsInvisibleAndOversizeText() {
        let bad = [
            "", "   ", "\n",
            String(repeating: "a", count: 501),
            "1\n2\n3\n4\n5\n6\n7",                    // 7 lines
            "Devam et\u{200B}",                      // zero width space (Cf)
            "Devam et\u{202E}",                      // bidi override
            "Devam et\u{E0041}\u{E0042}",            // tag characters
            "Devam et\u{FE0F}",                      // variation selector
            "Devam et ❤️",                           // emoji with U+FE0F
            "e\u{0301}",                             // combining mark
            "Devam\tet",                             // tab
            "Devam\u{00A0}et",                       // no-break space
            "Devam\r\net",                           // CR
            "Devam et\u{3164}", "Devam et\u{2800}", "Devam et\u{115F}", "Devam et\u{1D159}",
            "Devam et\u{E000}",                      // private use
            "Devam et\u{00AD}",                      // soft hyphen (Cf, default ignorable)
        ]
        for text in bad { XCTAssertFalse(ClaudeReplyText.isValid(text), text.debugDescription) }
    }

    // MARK: Config

    func testActionCodingValidationAndImport() throws {
        for action in [Action.claudeReply(text: "Continue"), .claudeTarget] {
            let data = try JSONEncoder().encode(action)
            XCTAssertEqual(try JSONDecoder().decode(Action.self, from: data), action)
            XCTAssertTrue(action.isClaudeChannel)
            XCTAssertTrue(action.runsOnce)
            XCTAssertNotNil(KeySymbols.symbol(for: action))
            XCTAssertTrue(KeySymbols.all.contains(KeySymbols.symbol(for: action)!))
        }
        let decoded = try JSONDecoder().decode(Action.self, from: Data(#"{"type":"claude.reply","text":"Continue"}"#.utf8))
        XCTAssertEqual(decoded, .claudeReply(text: "Continue"))
        XCTAssertFalse(Action.claudeReply(text: "x\u{200B}").hasValidFields)
        XCTAssertTrue(Action.claudeReply(text: "x").hasValidFields)

        var config = makeConfig()
        config.settings.claudeReplies = true
        XCTAssertThrowsError(try HostConfig(pages: [PageConfig(pageID: "p", title: "P", controls: [
            ControlConfig(controlID: "r", kind: .key, col: 0, row: 0, action: .claudeReply(text: "a\u{202E}")),
        ])]).validate(grid: Grid(columns: 5, rows: 3)))
        // No tile on a Claude key: it shows the target. "Confirm on Mac" stays allowed (K8).
        XCTAssertThrowsError(try HostConfig(pages: [PageConfig(pageID: "p", title: "P", controls: [
            ControlConfig(controlID: "r", kind: .key, col: 0, row: 0, action: .claudeReply(text: "a"),
                          show: .claudeSessions),
        ])]).validate(grid: Grid(columns: 5, rows: 3)))
        XCTAssertNoThrow(try HostConfig(pages: [PageConfig(pageID: "p", title: "P", controls: [
            ControlConfig(controlID: "r", kind: .key, col: 0, row: 0, action: .claudeReply(text: "a"),
                          confirmOnMac: true),
        ])]).validate(grid: Grid(columns: 5, rows: 3)))
        XCTAssertThrowsError(try HostConfig(pages: [PageConfig(pageID: "p", title: "P", controls: [
            ControlConfig(controlID: "t", kind: .key, col: 0, row: 0, action: .claudeTarget,
                          show: .claudeSessions),
        ])]).validate(grid: Grid(columns: 5, rows: 3)))
        XCTAssertNoThrow(try HostConfig(pages: [PageConfig(pageID: "p", title: "P", controls: [
            ControlConfig(controlID: "t", kind: .key, col: 0, row: 0, action: .claudeTarget),
        ])]).validate(grid: Grid(columns: 5, rows: 3)))
        let imported = config.preparedForImport()
        XCTAssertFalse(imported.settings.claudeReplies)
        XCTAssertFalse(imported.control(id: "reply")!.enabled)
        XCTAssertTrue(imported.control(id: "target")!.enabled)
        XCTAssertEqual(imported.disabledScriptControls.map(\.controlID), ["reply"])
        let settings = try JSONDecoder().decode(HostSettings.self, from: Data(#"{"claudeReplies":true}"#.utf8))
        XCTAssertTrue(settings.claudeReplies)
        XCTAssertFalse(try JSONDecoder().decode(HostSettings.self, from: Data("{}".utf8)).claudeReplies)
    }

    // MARK: Target registry

    func testRegistryTargetCycleLabelsAndDuplicates() {
        var r = ClaudeChannelRegistry()
        XCTAssertNil(r.target)
        XCTAssertFalse(r.cycle())
        XCTAssertTrue(r.add(ClaudeChannel(id: 1, claudePID: 100, cwd: "/Users/efe/Developer/deckOS")))
        XCTAssertTrue(r.add(ClaudeChannel(id: 2, claudePID: 200, cwd: "/Users/efe/mixr")))
        XCTAssertTrue(r.add(ClaudeChannel(id: 3, claudePID: 300, cwd: "/tmp/deckOS/")))
        XCTAssertFalse(r.add(ClaudeChannel(id: 3, claudePID: 301, cwd: nil)))
        // Default: the newest.
        XCTAssertEqual(r.target?.id, 3)
        XCTAssertEqual(r.label(r.target!), "→ deckOS (2)")
        XCTAssertEqual(r.label(r.channels[0]), "→ deckOS")
        r.cycle()
        XCTAssertEqual(r.target?.id, 1)
        r.cycle()
        XCTAssertEqual(r.target?.id, 2)
        XCTAssertEqual(r.label(r.target!), "→ mixr")
        // The chosen target closes: back to the newest.
        r.remove(id: 2)
        XCTAssertEqual(r.target?.id, 3)
        // Two helpers of one Claude Code process: neither can be a target.
        XCTAssertTrue(r.add(ClaudeChannel(id: 4, claudePID: 300, cwd: "/x/other")))
        XCTAssertEqual(r.candidates.map(\.id), [1])
        XCTAssertEqual(r.target?.id, 1)
        XCTAssertEqual(ClaudeChannel(id: 9, claudePID: 1, cwd: "/a/b\u{7}c").folder, "bc")
        XCTAssertNil(ClaudeChannel(id: 9, claudePID: 1, cwd: "/").folder)
        XCTAssertEqual(r.label(ClaudeChannel(id: 9, claudePID: 9, cwd: nil)), "→ Untitled session")
    }

    func testRegistryLimitAndRate() {
        var r = ClaudeChannelRegistry()
        for i in 0..<16 { XCTAssertTrue(r.add(ClaudeChannel(id: i, claudePID: Int32(i + 10), cwd: "/p\(i)"))) }
        XCTAssertFalse(r.add(ClaudeChannel(id: 99, claudePID: 99, cwd: "/x")))
        let t = r.target!
        XCTAssertTrue(r.allowSend(to: t, now: 10))
        XCTAssertFalse(r.allowSend(to: t, now: 12.9))
        XCTAssertTrue(r.allowSend(to: t, now: 13))
        XCTAssertTrue(r.allowSend(to: r.channels[0], now: 13))
    }

    // MARK: Over a connection

    func makeConfig() -> HostConfig {
        HostConfig(pages: [PageConfig(pageID: "p1", title: "Main", controls: [
            ControlConfig(controlID: "reply", kind: .key, col: 0, row: 0, title: "Continue",
                          action: .claudeReply(text: "Continue")),
            ControlConfig(controlID: "target", kind: .key, col: 1, row: 0, title: "Target", action: .claudeTarget),
        ])])
    }

    func makeCore(replies: Bool = true) -> HostCore {
        var config = makeConfig()
        config.settings.claudeReplies = replies
        return HostCore(hostID: DeckCrypto.newHostID(), registry: DeviceRegistry(), config: config,
                        grid: Grid(columns: 5, rows: 3), app: app,
                        supportedActions: [.claudeReply, .claudeTarget])
    }

    func paired(_ core: HostCore, flagged: Bool = true) -> SoftwareDeviceSigner {
        let signer = SoftwareDeviceSigner()
        core.registryAddForTests(signer)
        if flagged { core.setClaudeApprovals(deviceID: DeckCrypto.deviceID(publicKey: signer.publicKey), true) }
        return signer
    }

    final class Link {
        let host: HostConnection
        let remote: RemoteSession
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
                        if case .send(let d) = o { toHost.append(d) }
                    }
                }
            }
            return out
        }

        func deliver(_ outs: [HostOutput], now: Double) {
            for o in outs { if case .send(let d) = o { _ = remote.receive(d, now: now) } }
        }

        func tap(_ id: String, now: Double) -> [HostOutput] {
            let down = pump(remote.press(controlID: id, event: .down, t: now), now: now)
            pump(remote.press(controlID: id, event: .up, t: now), now: now)
            return down
        }

        var errors: [ErrorCode] { [] }
    }

    func connect(_ core: HostCore, _ signer: SoftwareDeviceSigner, overVPN: Bool = false) -> Link {
        let cb = DeckCrypto.randomBytes(32)
        let host = HostConnection(core: core, channelBinding: cb, address: "10.0.0.2", now: 0, overVPN: overVPN)
        let remote = RemoteSession(mode: .connect(hostID: core.hostID), signer: signer, channelBinding: cb,
                                   app: remoteApp, device: DeviceInfo(kind: "ipad", name: "iPad"), now: 0)
        let link = Link(host, remote)
        link.pump(remote.start(), now: 0)
        XCTAssertTrue(remote.isAuthenticated)
        return link
    }

    func replies(_ outs: [HostOutput]) -> [(Int, String)] {
        outs.compactMap { if case .claudeReply(let c, let t, _, _) = $0 { return (c, t) } else { return nil } }
    }

    func testKeyStatesFollowSettingAndTarget() {
        let core = makeCore(replies: false)
        _ = core.claudeChannels.add(ClaudeChannel(id: 1, claudePID: 10, cwd: "/u/deckOS"))
        XCTAssertEqual(core.controlStates()["reply"]?.subtitle, "Off on the Mac")
        XCTAssertEqual(core.controlStates()["reply"]?.enabled, false)
        var config = core.config
        config.settings.claudeReplies = true
        core.replaceConfig(config)
        let reply = core.controlStates()["reply"]!
        XCTAssertEqual(reply.subtitle, "→ deckOS")
        XCTAssertEqual(reply.note, "If Claude is busy, it reads this when the turn ends")
        XCTAssertEqual(reply.enabled, true)
        XCTAssertEqual(core.controlStates()["target"]?.subtitle, "→ deckOS\n1 session")
        core.claudeChannels.remove(id: 1)
        XCTAssertEqual(core.controlStates()["reply"]?.subtitle, "No open session")
        XCTAssertEqual(core.controlStates()["reply"]?.enabled, false)
        // The same for a VPN connection: per-device gates act on the press (protocol.md 8).
        XCTAssertEqual(core.controlStates(overVPN: true), core.controlStates())
    }

    func testReplyGoesToTheShownTargetOnly() {
        let core = makeCore()
        _ = core.claudeChannels.add(ClaudeChannel(id: 1, claudePID: 10, cwd: "/u/deckOS"))
        let link = connect(core, paired(core))
        let out = link.tap("reply", now: 1)
        XCTAssertEqual(replies(out).map(\.0), [1])
        XCTAssertEqual(replies(out).map(\.1), ["Continue"])
        // A newer session connects; this iPad has not been told yet.
        _ = core.claudeChannels.add(ClaudeChannel(id: 2, claudePID: 20, cwd: "/u/mixr"))
        let stale = link.tap("reply", now: 10)
        XCTAssertTrue(replies(stale).isEmpty)
        // After the state went out, the press goes to the new target.
        link.deliver(link.host.statesChanged(), now: 10)
        XCTAssertEqual(replies(link.tap("reply", now: 11)).map(\.0), [2])
    }

    func testReplyRateAndGates() {
        let core = makeCore()
        _ = core.claudeChannels.add(ClaudeChannel(id: 1, claudePID: 10, cwd: "/u/deckOS"))
        let link = connect(core, paired(core))
        XCTAssertEqual(replies(link.tap("reply", now: 1)).count, 1)
        XCTAssertEqual(replies(link.tap("reply", now: 2)).count, 0)   // within 3 s
        XCTAssertEqual(replies(link.tap("reply", now: 4.5)).count, 1)

        // Not marked on the Mac.
        let unmarked = connect(core, paired(core, flagged: false))
        XCTAssertTrue(replies(unmarked.tap("reply", now: 20)).isEmpty)
        // Over VPN.
        let vpn = connect(core, paired(core), overVPN: true)
        XCTAssertTrue(replies(vpn.tap("reply", now: 30)).isEmpty)
        XCTAssertFalse(vpn.host.canReplyToClaude)
        XCTAssertTrue(link.host.canReplyToClaude)
        // Setting off.
        var config = core.config
        config.settings.claudeReplies = false
        core.replaceConfig(config)
        XCTAssertFalse(link.host.canReplyToClaude)
        XCTAssertTrue(replies(link.tap("reply", now: 40)).isEmpty)
    }

    func testTargetKeyCyclesOnlyForMarkedDevices() {
        let core = makeCore()
        _ = core.claudeChannels.add(ClaudeChannel(id: 1, claudePID: 10, cwd: "/u/a"))
        _ = core.claudeChannels.add(ClaudeChannel(id: 2, claudePID: 20, cwd: "/u/b"))
        let unmarked = connect(core, paired(core, flagged: false))
        let none = unmarked.tap("target", now: 1)
        XCTAssertFalse(none.contains { if case .claudeTargetChanged = $0 { return true } else { return false } })
        XCTAssertEqual(core.claudeChannels.target?.id, 2)
        let link = connect(core, paired(core))
        let out = link.tap("target", now: 2)
        XCTAssertTrue(out.contains { if case .claudeTargetChanged = $0 { return true } else { return false } })
        XCTAssertEqual(core.claudeChannels.target?.id, 1)
    }

    // MARK: Helper lines

    func testFramesBothWays() throws {
        let frame = try XCTUnwrap(ClaudeChannelProtocol.frame(text: "Continue"))
        XCTAssertEqual(frame.last, 0x0A)
        XCTAssertEqual(ClaudeChannelProtocol.text(fromFrame: frame.dropLast()), "Continue")
        XCTAssertNil(ClaudeChannelProtocol.frame(text: "x\u{200B}"))
        XCTAssertNil(ClaudeChannelProtocol.text(fromFrame: Data(#"{"text":"x​"}"#.utf8)))
        XCTAssertNil(ClaudeChannelProtocol.text(fromFrame: Data(#"{"text":"x","meta":{}}"#.utf8)))
        XCTAssertNil(ClaudeChannelProtocol.text(fromFrame: Data("nope".utf8)))
        let note = try XCTUnwrap(ClaudeChannelProtocol.channelNotification(text: "Continue"))
        let obj = try XCTUnwrap(JSONSerialization.jsonObject(with: note) as? [String: Any])
        XCTAssertEqual(obj["method"] as? String, "notifications/claude/channel")
        XCTAssertEqual(obj["params"] as? [String: String], ["content": "Continue"])
    }

    func testMCPInitializeDeclaresOnlyTheChannel() throws {
        let req = #"{"jsonrpc":"2.0","id":0,"method":"initialize","params":{"protocolVersion":"2025-06-18","capabilities":{},"clientInfo":{"name":"claude-code","version":"2"}}}"#
        guard case .respond(let line) = ClaudeChannelProtocol.handleMCP(Data(req.utf8)) else {
            return XCTFail("no answer")
        }
        let obj = try XCTUnwrap(JSONSerialization.jsonObject(with: line) as? [String: Any])
        XCTAssertEqual(obj["id"] as? Int, 0)
        let result = try XCTUnwrap(obj["result"] as? [String: Any])
        XCTAssertEqual(result["protocolVersion"] as? String, "2025-06-18")
        let caps = try XCTUnwrap(result["capabilities"] as? [String: Any])
        XCTAssertEqual(Array(caps.keys), ["experimental"])
        let experimental = try XCTUnwrap(caps["experimental"] as? [String: Any])
        XCTAssertEqual(Array(experimental.keys), ["claude/channel"])
        XCTAssertNotNil(result["instructions"] as? String)
        // A newer revision is never echoed.
        let newer = req.replacingOccurrences(of: "2025-06-18", with: "2026-07-28")
        guard case .respond(let l2) = ClaudeChannelProtocol.handleMCP(Data(newer.utf8)),
              let o2 = try JSONSerialization.jsonObject(with: l2) as? [String: Any] else { return XCTFail() }
        XCTAssertEqual((o2["result"] as? [String: Any])?["protocolVersion"] as? String, "2025-06-18")
    }

    func testMCPOtherMessages() throws {
        XCTAssertEqual(ClaudeChannelProtocol.handleMCP(Data(#"{"jsonrpc":"2.0","method":"notifications/initialized"}"#.utf8)),
                       .initialized)
        XCTAssertEqual(ClaudeChannelProtocol.handleMCP(Data(#"{"jsonrpc":"2.0","method":"notifications/cancelled"}"#.utf8)),
                       .ignore)
        XCTAssertEqual(ClaudeChannelProtocol.handleMCP(Data("garbage".utf8)), .ignore)
        guard case .respond(let tools) = ClaudeChannelProtocol.handleMCP(
            Data(#"{"jsonrpc":"2.0","id":"a","method":"tools/list"}"#.utf8)),
              let o = try JSONSerialization.jsonObject(with: tools) as? [String: Any] else { return XCTFail() }
        XCTAssertEqual(o["id"] as? String, "a")
        XCTAssertEqual((o["error"] as? [String: Any])?["code"] as? Int, -32601)
        guard case .respond(let ping) = ClaudeChannelProtocol.handleMCP(
            Data(#"{"jsonrpc":"2.0","id":5,"method":"ping"}"#.utf8)),
              let p = try JSONSerialization.jsonObject(with: ping) as? [String: Any] else { return XCTFail() }
        XCTAssertNotNil(p["result"])
    }
}
