import XCTest
@testable import DeckCore

/// The chat view (security.md 5.16 "Chat view", protocol.md 7.9): untrusted hook text cleaned,
/// device prompts not shown twice, kept per helper session, sent only to devices that may type.
final class ClaudeChatTests: XCTestCase {
    let app = AppInfo(name: "DeckHost", version: "0.1.0", build: "1")
    let remoteApp = AppInfo(name: "DeckRemote", version: "0.1.0", build: "1")

    // MARK: Text and hook input

    func testCleanDropsInvisibleAndCuts() {
        XCTAssertEqual(ClaudeChat.clean("  Merhaba\u{200B} dünya\u{202E}!\n\tkod  "), "Merhaba dünya!\n kod")
        XCTAssertEqual(ClaudeChat.clean("a\u{E0041}b\u{0007}c\u{E000}d\u{2028}e"), "abcde")
        XCTAssertNil(ClaudeChat.clean(" \n\u{200B} "))
        let long = String(repeating: "x", count: 2500)
        XCTAssertEqual(ClaudeChat.clean(long)?.unicodeScalars.count, ClaudeChat.maxScalars + 1)
        XCTAssertTrue(ClaudeChat.clean(long)!.hasSuffix("…"))
        let many = (1...80).map(String.init).joined(separator: "\n")
        XCTAssertEqual(ClaudeChat.clean(many)?.split(separator: "\n").count, ClaudeChat.maxLines)
        // Markdown and emoji stay as they are: shown as plain text.
        XCTAssertEqual(ClaudeChat.clean("**PR #95** açıldı ✅ `docs/release.md`"), "**PR #95** açıldı ✅ `docs/release.md`")
    }

    func testParseHookInput() {
        func body(_ obj: [String: Any]) -> Data { try! JSONSerialization.data(withJSONObject: obj) }
        XCTAssertEqual(ClaudeChatHookEvent.parse(body(["session_id": "abc-1", "hook_event_name": "UserPromptSubmit",
                                                       "prompt": "Testleri çalıştır", "cwd": "/x"])),
                       ClaudeChatHookEvent(sessionID: "abc-1", kind: .prompt, text: "Testleri çalıştır"))
        XCTAssertEqual(ClaudeChatHookEvent.parse(body(["session_id": "abc-1", "hook_event_name": "Stop",
                                                       "last_assistant_message": "Bitti."])),
                       ClaudeChatHookEvent(sessionID: "abc-1", kind: .reply, text: "Bitti."))
        XCTAssertNil(ClaudeChatHookEvent.parse(body(["session_id": "abc-1", "hook_event_name": "PreToolUse",
                                                     "prompt": "x"])))
        XCTAssertNil(ClaudeChatHookEvent.parse(body(["session_id": "a/b", "hook_event_name": "Stop",
                                                     "last_assistant_message": "x"])))
        XCTAssertNil(ClaudeChatHookEvent.parse(body(["session_id": "a", "hook_event_name": "Stop",
                                                     "last_assistant_message": 5])))
        XCTAssertNil(ClaudeChatHookEvent.parse(body(["session_id": "a", "hook_event_name": "Stop"])))
        XCTAssertNil(ClaudeChatHookEvent.parse(Data("nope".utf8)))
        let r = LocalHTTPRequest(method: "POST", path: "/v1/chat", headers: [:], body: Data())
        XCTAssertNil(ClaudeChat.checkRequest(r))
        XCTAssertEqual(ClaudeChat.checkRequest(LocalHTTPRequest(method: "GET", path: "/v1/chat", headers: [:], body: Data())), 405)
        XCTAssertEqual(ClaudeChat.checkRequest(LocalHTTPRequest(method: "POST", path: "/v1/permission", headers: [:], body: Data())), 404)
    }

    // MARK: Log

    func testLogEntriesSourcesAndEcho() {
        var log = ClaudeChatLog()
        log.apply(ClaudeChatHookEvent(sessionID: "s", kind: .prompt, text: "README'yi güncelle"), claudePID: 10, now: 0)
        XCTAssertTrue(log.body(claudePID: 10, target: "→ deckOS").running)
        log.apply(ClaudeChatHookEvent(sessionID: "s", kind: .reply, text: "Güncelledim."), claudePID: 10, now: 5)
        log.addDevicePrompt(claudePID: 10, text: "Evet, PR aç", source: "iPad", now: 6)
        // The hook's prompt for the device text (maybe wrapped by the channel) is not shown twice.
        log.apply(ClaudeChatHookEvent(sessionID: "s", kind: .prompt,
                                      text: "<channel source=\"deckos\">Evet, PR aç</channel>"),
                  claudePID: 10, now: 7)
        let body = log.body(claudePID: 10, target: "→ deckOS")
        XCTAssertEqual(body.target, "→ deckOS")
        XCTAssertTrue(body.running)
        XCTAssertEqual(body.entries, [
            ClaudeChatEntry(kind: "prompt", text: "README'yi güncelle", source: "Mac"),
            ClaudeChatEntry(kind: "reply", text: "Güncelledim."),
            ClaudeChatEntry(kind: "prompt", text: "Evet, PR aç", source: "iPad"),
        ])
        // The same text typed later in the terminal is a new prompt.
        log.apply(ClaudeChatHookEvent(sessionID: "s", kind: .prompt, text: "Evet, PR aç"), claudePID: 10, now: 8)
        XCTAssertEqual(log.body(claudePID: 10, target: "").entries.last?.source, "Mac")
        // Kept per process; at most 20 entries; removed with the helper.
        for i in 0..<30 { log.apply(ClaudeChatHookEvent(sessionID: "s", kind: .reply, text: "r\(i)"), claudePID: 10, now: 9) }
        XCTAssertEqual(log.body(claudePID: 10, target: "").entries.count, ClaudeChat.maxEntries)
        XCTAssertEqual(log.body(claudePID: 10, target: "").entries.last?.text, "r29")
        XCTAssertTrue(log.body(claudePID: 20, target: "").entries.isEmpty)
        log.remove(claudePID: 10)
        XCTAssertTrue(log.body(claudePID: 10, target: "").entries.isEmpty)
        // A device echo older than 2 minutes is a new prompt.
        log.addDevicePrompt(claudePID: 30, text: "hi", source: "iPhone", now: 0)
        log.apply(ClaudeChatHookEvent(sessionID: "t", kind: .prompt, text: "hi"), claudePID: 30, now: 700)
        XCTAssertEqual(log.body(claudePID: 30, target: "").entries.map(\.source), ["iPhone", "Mac"])
    }

    func testEchoNeedsExactTextAndNewSessionClears() {
        var log = ClaudeChatLog()
        log.addDevicePrompt(claudePID: 40, text: "ok", source: "iPad", now: 0)
        // A longer prompt that only contains the device text is a new prompt.
        log.apply(ClaudeChatHookEvent(sessionID: "s", kind: .prompt, text: "ok, and also this"),
                  claudePID: 40, now: 1)
        XCTAssertEqual(log.body(claudePID: 40, target: "").entries.map(\.source), ["iPad", "Mac"])
        XCTAssertNil(ClaudeChatLog.unwrapChannel("x <channel>ok</channel>"))
        XCTAssertEqual(ClaudeChatLog.unwrapChannel("<channel source=\"deckos\">\nok\n</channel>"), "ok")
        // A new session id for the same process (/clear) starts an empty chat.
        log.apply(ClaudeChatHookEvent(sessionID: "s2", kind: .reply, text: "Hi"), claudePID: 40, now: 2)
        let body = log.body(claudePID: 40, target: "")
        XCTAssertEqual(body.entries, [ClaudeChatEntry(kind: "reply", text: "Hi")])
        XCTAssertFalse(body.running)
        // The first device message after /clear stays.
        log.addDevicePrompt(claudePID: 40, text: "hi", source: "iPhone", now: 3)
        log.apply(ClaudeChatHookEvent(sessionID: "s3", kind: .prompt, text: "hi"), claudePID: 40, now: 4)
        XCTAssertEqual(log.body(claudePID: 40, target: "").entries,
                       [ClaudeChatEntry(kind: "prompt", text: "hi", source: "iPhone")])
    }

    func testOwnerWalksAncestors() {
        let channels = [ClaudeChannel(id: 1, claudePID: 500, cwd: "/a"), ClaudeChannel(id: 2, claudePID: 600, cwd: "/b")]
        XCTAssertEqual(ClaudeChatLog.owner(ancestors: [900, 901, 600, 1], channels: channels), 600)
        XCTAssertNil(ClaudeChatLog.owner(ancestors: [900, 901, 1], channels: channels))
        XCTAssertNil(ClaudeChatLog.owner(ancestors: [1, 2, 3, 4, 5, 6, 7, 8, 500], channels: channels))
    }

    // MARK: Over a connection

    func makeCore() -> HostCore {
        var config = HostConfig(pages: [PageConfig(pageID: "p1", title: "Claude", controls: [
            ControlConfig(controlID: "write", kind: .key, col: 0, row: 0, title: "Write", action: .claudeCompose),
        ])])
        config.settings.claudeReplies = true
        return HostCore(hostID: DeckCrypto.newHostID(), registry: DeviceRegistry(), config: config,
                        grid: Grid(columns: 5, rows: 3), app: app,
                        supportedActions: [.claudeReply, .claudeTarget, .claudeCompose])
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
        var chats: [ClaudeChatBody] = []
        init(_ host: HostConnection, _ remote: RemoteSession) {
            self.host = host
            self.remote = remote
        }

        func deliver(_ outs: [HostOutput], now: Double) {
            var toHost: [Data] = []
            var toRemote: [Data] = outs.compactMap { if case .send(let d) = $0 { return d } else { return nil } }
            while !toHost.isEmpty || !toRemote.isEmpty {
                if !toRemote.isEmpty {
                    for o in remote.receive(toRemote.removeFirst(), now: now) {
                        switch o {
                        case .send(let d): toHost.append(d)
                        case .chat(let b): chats.append(b)
                        default: break
                        }
                    }
                }
                if !toHost.isEmpty {
                    for o in host.receive(toHost.removeFirst(), now: now) {
                        if case .send(let d) = o { toRemote.append(d) }
                    }
                }
            }
        }
    }

    func connect(_ core: HostCore, _ signer: SoftwareDeviceSigner, overVPN: Bool = false,
                 kind: String = "ipad") -> Link {
        let cb = DeckCrypto.randomBytes(32)
        let host = HostConnection(core: core, channelBinding: cb, address: "10.0.0.2", now: 0, overVPN: overVPN)
        let remote = RemoteSession(mode: .connect(hostID: core.hostID), signer: signer, channelBinding: cb,
                                   app: remoteApp, device: DeviceInfo(kind: kind, name: "Device"), now: 0)
        let link = Link(host, remote)
        for o in remote.start() {
            if case .send(let d) = o { link.deliver(host.receive(d, now: 0), now: 0) }
        }
        XCTAssertTrue(remote.isAuthenticated)
        return link
    }

    func testChatGoesOnlyToDevicesThatMayType() {
        let core = makeCore()
        _ = core.claudeChannels.add(ClaudeChannel(id: 1, claudePID: 10, cwd: "/u/deckOS"))
        core.claudeChat.apply(ClaudeChatHookEvent(sessionID: "s", kind: .reply, text: "Bitti."), claudePID: 10, now: 0)
        let link = connect(core, paired(core))
        XCTAssertTrue(link.remote.hostSupportsChat)
        XCTAssertEqual(link.chats.last?.entries.map(\.text), ["Bitti."])
        XCTAssertEqual(link.chats.last?.target, "→ deckOS")
        XCTAssertEqual(link.host.chatSource, "iPad")
        // Nothing new: nothing sent.
        let count = link.chats.count
        link.deliver(link.host.chatChanged(), now: 1)
        XCTAssertEqual(link.chats.count, count)

        let replyOnly = connect(core, paired(core, compose: false))
        XCTAssertTrue(replyOnly.chats.isEmpty)
        let vpn = connect(core, paired(core), overVPN: true)
        XCTAssertFalse(vpn.host.canSeeChat)
        XCTAssertTrue(vpn.chats.isEmpty)
        let phone = connect(core, paired(core), kind: "iphone")
        XCTAssertEqual(phone.host.chatSource, "iPhone")

        // A new answer reaches the device; another session's does not.
        core.claudeChat.apply(ClaudeChatHookEvent(sessionID: "s", kind: .prompt, text: "Devam"), claudePID: 10, now: 2)
        core.claudeChat.apply(ClaudeChatHookEvent(sessionID: "o", kind: .reply, text: "Başka"), claudePID: 99, now: 2)
        link.deliver(link.host.chatChanged(), now: 2)
        XCTAssertEqual(link.chats.last?.entries.map(\.text), ["Bitti.", "Devam"])
        XCTAssertEqual(link.chats.last?.running, true)

        // The mark goes: an empty chat clears the device's view.
        core.setClaudeCompose(deviceID: link.host.deviceID!, false)
        link.deliver(link.host.chatChanged(), now: 3)
        XCTAssertEqual(link.chats.last, .empty)
    }

    func testChatFollowsTheTarget() {
        let core = makeCore()
        _ = core.claudeChannels.add(ClaudeChannel(id: 1, claudePID: 10, cwd: "/u/deckOS"))
        core.claudeChat.apply(ClaudeChatHookEvent(sessionID: "s", kind: .reply, text: "A"), claudePID: 10, now: 0)
        let link = connect(core, paired(core))
        _ = core.claudeChannels.add(ClaudeChannel(id: 2, claudePID: 20, cwd: "/u/mixr"))
        core.claudeChat.apply(ClaudeChatHookEvent(sessionID: "t", kind: .reply, text: "B"), claudePID: 20, now: 1)
        // The target moved to the newest helper: the states and the chat go together.
        link.deliver(link.host.statesChanged(), now: 1)
        XCTAssertEqual(link.chats.last?.target, "→ mixr")
        XCTAssertEqual(link.chats.last?.entries.map(\.text), ["B"])
        core.claudeChannels.remove(id: 2)
        link.deliver(link.host.statesChanged(), now: 2)
        XCTAssertEqual(link.chats.last?.entries.map(\.text), ["A"])
    }

    func testRemoteWithoutCapabilityGetsNothingAndWireCodes() throws {
        let body = ClaudeChatBody(target: "→ x", running: true,
                                  entries: [ClaudeChatEntry(kind: "prompt", text: "hi", source: "Mac")])
        let env = Envelope(.claudeChat(body))
        XCTAssertEqual(try WireCoding.decode(try WireCoding.encode(env)), env)
        XCTAssertEqual(MessageType.claudeChat.hostHandlingFromRemote(authenticated: true), .reject(.badMessage))
        XCTAssertEqual(MessageType.claudeChat.hostHandlingFromRemote(authenticated: false), .close)
        // A remote drops entries over the limit.
        let core = makeCore()
        let link = connect(core, paired(core))
        let big = ClaudeChatBody(target: "", running: false,
                                 entries: (0..<30).map { ClaudeChatEntry(kind: "reply", text: "\($0)") })
        let out = link.remote.receive(try WireCoding.encode(Envelope(.claudeChat(big))), now: 1)
        guard case .chat(let shown)? = out.first else { return XCTFail("no chat") }
        XCTAssertEqual(shown.entries.count, ClaudeChat.maxEntries)
        XCTAssertEqual(shown.entries.last?.text, "29")
    }
}
