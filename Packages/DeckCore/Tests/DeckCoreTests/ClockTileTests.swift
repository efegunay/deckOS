import XCTest
@testable import DeckCore

/// The `clock` tile's summary (protocol.md 7.6): fixed order, limits, prompt count per
/// connection, and no Now Playing reading of its own (security.md 5.6).
final class ClockTileTests: XCTestCase {
    let now: Double = 1_800_000_000

    func usage(used: Double, resetsIn: Double) -> ClaudeUsage {
        let s = ClaudeStatusSample(updatedAt: now - 5,
                                   fiveHour: ClaudeRateWindow(usedPercent: used, resetsAt: now + resetsIn))
        return ClaudeUsage(samples: [s], now: now)
    }

    func playing(_ title: String) -> NowPlayingTracker {
        var t = NowPlayingTracker()
        _ = t.update(NowPlayingSample(app: .music, status: .playing, title: title, artist: "Harbor"), now: now)
        return t
    }

    func testEmptyWithoutData() {
        let d = DashboardState(now: now)
        XCTAssertEqual(d.clockCard(promptsShown: 0, readsNowPlaying: true).summary, [])
        let s = d.state(for: .clock, title: nil, overVPN: false, pairedDevices: 1)
        XCTAssertEqual(s.title, "Clock")
        XCTAssertEqual(s.subtitle, "Clock")
        XCTAssertEqual(s.clock, ClockCard(summary: []))
    }

    func testFixedOrderAndOldRemoteSubtitle() {
        var d = DashboardState(claude: usage(used: 34, resetsIn: 4 * 3_600), now: now,
                               sessions: [ClaudeSessionInfo(sessionID: "a", folder: "x", status: .waiting,
                                                            since: now, lastSeen: now)])
        d.nowPlaying = playing("Midnight")
        let s = d.state(for: .clock, title: nil, overVPN: false, pairedDevices: 1, promptsShown: 0,
                        readsNowPlaying: true)
        XCTAssertEqual(s.clock?.summary, [
            SummaryItem(symbol: SummarySymbol.claude, text: "34%", tone: SummaryTone.warning),
            SummaryItem(symbol: SummarySymbol.waiting, text: "1 session waiting", tone: SummaryTone.critical),
            SummaryItem(symbol: SummarySymbol.music, text: "Midnight"),
        ])
        XCTAssertEqual(s.subtitle, "Clock\n34% · 1 session waiting · Midnight")
    }

    func testClaudeToneFollowsPace() {
        // 1 hour of 5 gone (mark 0.2): 10 % is behind the pace, 30 % ahead, 100 % full.
        let behind = DashboardState(claude: usage(used: 10, resetsIn: 4 * 3_600), now: now)
        XCTAssertEqual(behind.clockCard(promptsShown: 0, readsNowPlaying: false).summary.first?.tone,
                       SummaryTone.normal)
        let ahead = DashboardState(claude: usage(used: 30, resetsIn: 4 * 3_600), now: now)
        XCTAssertEqual(ahead.clockCard(promptsShown: 0, readsNowPlaying: false).summary.first?.tone,
                       SummaryTone.warning)
        let full = DashboardState(claude: usage(used: 100, resetsIn: 4 * 3_600), now: now)
        XCTAssertEqual(full.clockCard(promptsShown: 0, readsNowPlaying: false).summary.first,
                       SummaryItem(symbol: SummarySymbol.claude, text: "100%", tone: SummaryTone.warning))
    }

    func testPromptsWinOverWaitingSessions() {
        let d = DashboardState(now: now, sessions: [
            ClaudeSessionInfo(sessionID: "a", folder: nil, status: .waiting, since: now, lastSeen: now),
            ClaudeSessionInfo(sessionID: "b", folder: nil, status: .waiting, since: now, lastSeen: now),
        ])
        XCTAssertEqual(d.clockCard(promptsShown: 1, readsNowPlaying: false).summary,
                       [SummaryItem(symbol: SummarySymbol.waiting, text: "1 waiting for permission", tone: SummaryTone.critical)])
        XCTAssertEqual(d.clockCard(promptsShown: 0, readsNowPlaying: false).summary.first?.text, "2 sessions waiting")
    }

    func testSongOnlyWhenANowPlayingTileReadsIt() {
        var d = DashboardState(now: now)
        d.nowPlaying = playing("Midnight")
        XCTAssertEqual(d.clockCard(promptsShown: 0, readsNowPlaying: false).summary, [])
        XCTAssertEqual(d.clockCard(promptsShown: 0, readsNowPlaying: true).summary.count, 1)
        var paused = NowPlayingTracker()
        _ = paused.update(NowPlayingSample(app: .music, status: .paused, title: "Midnight"), now: now)
        d.nowPlaying = paused
        XCTAssertEqual(d.clockCard(promptsShown: 0, readsNowPlaying: true).summary, [], "paused: no song")
    }

    func testLimits() throws {
        let long = SummaryItem(symbol: SummarySymbol.music, text: String(repeating: "a", count: 40))
        XCTAssertEqual(long.text.count, SummaryItem.maxText)
        XCTAssertTrue(long.text.hasSuffix("…"))
        XCTAssertEqual(ClockCard(summary: Array(repeating: long, count: 5)).summary.count, ClockCard.maxItems)
        // A decoded card is clipped the same way; a missing tone reads as normal.
        let json = #"{"summary":[{"symbol":"x","text":"\#(String(repeating: "b", count: 30))"},"#
            + #"{"symbol":"x","text":"1"},{"symbol":"x","text":"2"},{"symbol":"x","text":"3"}]}"#
        let card = try JSONDecoder().decode(ClockCard.self, from: Data(json.utf8))
        XCTAssertEqual(card.summary.count, 3)
        XCTAssertEqual(card.summary[0].text.count, 24)
        XCTAssertEqual(card.summary[0].tone, SummaryTone.normal)
    }

    func testPatchCarriesAndDeletesClock() throws {
        let card = ClockCard(summary: [SummaryItem(symbol: SummarySymbol.claude, text: "5%")])
        let patch = ControlStatePatch(diff: ControlState(), ControlState(clock: card))
        XCTAssertEqual(patch.clock, .set(card))
        let data = try JSONEncoder().encode(ControlStatePatch(diff: ControlState(clock: card), ControlState()))
        XCTAssertEqual(String(decoding: data, as: UTF8.self), #"{"clock":null}"#)
        let back = try JSONDecoder().decode(ControlStatePatch.self, from: data)
        XCTAssertNil(ControlState(clock: card).applying(back).clock)
    }
}

/// Over a connection: each device counts only the prompts it was shown, and the summary
/// updates when a prompt is shown or cleared (protocol.md 7.6, 7.7).
final class ClockTileSessionTests: XCTestCase {
    let app = AppInfo(name: "DeckHost", version: "0.1.0", build: "1")
    let request = ClaudePermissionRequest(tool: "Bash", folder: "deckOS", summary: "npm test", truncated: false,
                                          canAllow: true, reason: nil)

    func makeCore(approvals: Bool = true) -> HostCore {
        let config = HostConfig(pages: [PageConfig(pageID: "p1", title: "Main", controls: [
            ControlConfig(controlID: "clock", kind: .key, col: 0, row: 0, colSpan: 2, rowSpan: 2, show: .clock),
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

    /// Authenticates a connection by pumping frames between a host and a remote session.
    func connect(_ core: HostCore, _ signer: SoftwareDeviceSigner) -> HostConnection {
        let cb = DeckCrypto.randomBytes(32)
        let host = HostConnection(core: core, channelBinding: cb, address: "10.0.0.2", now: 0, overVPN: false)
        let remote = RemoteSession(mode: .connect(hostID: core.hostID), signer: signer, channelBinding: cb,
                                   app: AppInfo(name: "DeckRemote", version: "0.1.0", build: "1"),
                                   device: DeviceInfo(kind: "ipad", name: "iPad"), now: 0)
        var toHost: [Data] = [], toRemote: [Data] = []
        toHost = remote.start().compactMap { if case .send(let d) = $0 { return d } else { return nil } }
        while !toHost.isEmpty || !toRemote.isEmpty {
            if !toHost.isEmpty {
                toRemote += host.receive(toHost.removeFirst(), now: 0)
                    .compactMap { if case .send(let d) = $0 { return d } else { return nil } }
            }
            if !toRemote.isEmpty {
                toHost += remote.receive(toRemote.removeFirst(), now: 0)
                    .compactMap { if case .send(let d) = $0 { return d } else { return nil } }
            }
        }
        XCTAssertTrue(host.isAuthenticated)
        return host
    }

    func open(_ core: HostCore) -> ClaudeOpenPrompt { core.openClaudePrompt(request, now: 0)! }

    func sentMessages(_ outs: [HostOutput]) -> [Message] {
        outs.compactMap { if case .send(let d) = $0 { return try? WireCoding.decode(d).message } else { return nil } }
    }

    func clockPatches(_ outs: [HostOutput]) -> [PatchField<ClockCard>] {
        sentMessages(outs).compactMap { m in
            if case .statePatch(let b) = m { return b.changes["clock"]?.clock } else { return nil }
        }
    }

    func testPromptCountFollowsShowAndClear() {
        let core = makeCore()
        let host = connect(core, paired(core))
        let p = open(core)
        let waiting = ClockCard(summary: [SummaryItem(symbol: SummarySymbol.waiting, text: "1 waiting for permission",
                                                      tone: SummaryTone.critical)])
        XCTAssertEqual(clockPatches(host.showPrompt(p, now: 0)), [.set(waiting)])
        XCTAssertEqual(clockPatches(host.clearPrompt(p.promptID, reason: .cancelled)), [.set(ClockCard(summary: []))])
    }

    func testAnsweringLowersTheCount() throws {
        let core = makeCore()
        let host = connect(core, paired(core))
        let p = open(core)
        _ = host.showPrompt(p, now: 0)
        let frame = try WireCoding.encode(Envelope(.promptAnswer(PromptAnswerBody(promptID: p.promptID, allow: false))))
        let out = host.receive(frame, now: 1)
        XCTAssertTrue(out.contains { if case .promptAnswered = $0 { return true } else { return false } })
        XCTAssertEqual(clockPatches(out), [.set(ClockCard(summary: []))])
    }

    func testDeviceNotShownThePromptCountsNothing() {
        let core = makeCore()
        let host = connect(core, paired(core, flagged: false))
        XCTAssertFalse(host.canShowPrompts)
        XCTAssertEqual(host.showPrompt(open(core), now: 0), [])
        XCTAssertEqual(core.controlStates(promptsShown: 0)["clock"]?.clock, ClockCard(summary: []))
    }
}
