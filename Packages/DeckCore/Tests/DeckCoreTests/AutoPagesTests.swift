import XCTest
@testable import DeckCore

/// Automatic pages and idle return (config.md `autoPages`, `idleHomeMinutes`; protocol.md 7.3).
final class AutoPagesTests: XCTestCase {
    let app = AppInfo(name: "DeckRemote", version: "0.1.0", build: "1")

    func core(rules: [AutoPageRule], idle: Int? = nil) -> HostCore {
        let config = HostConfig(pages: [
            PageConfig(pageID: "main", title: "Home", controls: [
                ControlConfig(controlID: "toMedia", kind: .key, col: 0, row: 0, action: .page(.go(pageID: "media"))),
                ControlConfig(controlID: "toHome", kind: .key, col: 1, row: 0, action: .page(.go(pageID: "home"))),
            ]),
            PageConfig(pageID: "media", title: "Media", controls: [
                ControlConfig(controlID: "toHome2", kind: .key, col: 0, row: 0, action: .page(.go(pageID: "home"))),
                ControlConfig(controlID: "play", kind: .key, col: 1, row: 0, action: .mediaKey(.playPause)),
            ]),
            PageConfig(pageID: "home", title: "House", controls: [
                ControlConfig(controlID: "toMain", kind: .key, col: 0, row: 0, action: .page(.go(pageID: "main"))),
            ]),
        ], settings: HostSettings(idleHomeMinutes: idle), autoPages: rules)
        return HostCore(hostID: DeckCrypto.newHostID(), registry: DeviceRegistry(), config: config,
                        grid: Grid(columns: 5, rows: 3), app: AppInfo(name: "DeckHost", version: "0", build: "0"),
                        supportedActions: [])
    }

    /// A connected iPad with a clock: `advance` ticks the host each second and answers pings.
    final class Link {
        let host: HostConnection
        let remote: RemoteSession
        var t: Double = 0
        var shown: [String] = []

        init(_ core: HostCore, app: AppInfo) {
            let signer = SoftwareDeviceSigner()
            core.registryAddForTests(signer)
            let cb = DeckCrypto.randomBytes(32)
            host = HostConnection(core: core, channelBinding: cb, address: "192.168.1.20", now: 0)
            remote = RemoteSession(mode: .connect(hostID: core.hostID), signer: signer, channelBinding: cb,
                                   app: app, device: DeviceInfo(kind: "ipad", name: "iPad"), now: 0)
            deliver(remote.start())
        }

        func deliver(_ start: [RemoteOutput], hostFirst: [HostOutput] = []) {
            var toHost: [Data] = [], toRemote: [Data] = []
            func takeRemote(_ outs: [RemoteOutput]) { for case .send(let d) in outs { toHost.append(d) } }
            func takeHost(_ outs: [HostOutput]) {
                for case .send(let d) in outs {
                    toRemote.append(d)
                    if case .pageShow(let b)? = try? WireCoding.decode(d).message { shown.append(b.pageID) }
                }
            }
            takeRemote(start)
            takeHost(hostFirst)
            while !toHost.isEmpty || !toRemote.isEmpty {
                if !toHost.isEmpty { takeHost(host.receive(toHost.removeFirst(), now: t)) }
                if !toRemote.isEmpty { takeRemote(remote.receive(toRemote.removeFirst(), now: t)) }
            }
        }

        func advance(to end: Double) {
            while t < end {
                t += 1
                deliver([], hostFirst: host.tick(now: t))
            }
        }

        func tap(_ id: String) {
            deliver(remote.press(controlID: id, event: .down, t: t))
            deliver(remote.press(controlID: id, event: .up, t: t + 0.1))
        }
    }

    func testAppRuleShowsPageAndGoesBack() {
        let c = core(rules: [AutoPageRule(when: .appFront, app: "us.zoom.xos", page: "media")])
        let link = Link(c, app: app)
        link.advance(to: 20)
        XCTAssertEqual(link.shown, [])
        c.frontmostBundleID = "us.zoom.xos"
        link.advance(to: 21)
        XCTAssertEqual(link.shown, ["media"])
        c.frontmostBundleID = "com.apple.Safari"
        link.advance(to: 22)
        XCTAssertEqual(link.shown, ["media", "main"], "back to the page before the rule")
        XCTAssertEqual(link.host.shownPageID, "main")
    }

    func testNeverMovesUnderAFinger() {
        let c = core(rules: [AutoPageRule(when: .appFront, app: "us.zoom.xos", page: "media")])
        let link = Link(c, app: app)
        link.advance(to: 30)
        link.tap("toHome")
        XCTAssertEqual(link.shown, ["home"])
        c.frontmostBundleID = "us.zoom.xos"
        link.advance(to: 44)
        XCTAssertEqual(link.shown, ["home"], "touched less than 15 s ago")
        link.advance(to: 46)
        XCTAssertEqual(link.shown, ["home", "media"])
        // The user leaves the rule's page: when the rule ends the page stays.
        link.tap("toHome2")
        c.frontmostBundleID = nil
        link.advance(to: 80)
        XCTAssertEqual(link.shown, ["home", "media", "home"])
    }

    func testReturnWaitsForQuietInsteadOfBeingDropped() {
        let c = core(rules: [AutoPageRule(when: .appFront, app: "us.zoom.xos", page: "media")])
        let link = Link(c, app: app)
        c.frontmostBundleID = "us.zoom.xos"
        link.advance(to: 20)
        XCTAssertEqual(link.shown, ["media"])
        link.tap("play")  // any input counts as a touch, even one that fails on the Mac
        c.frontmostBundleID = nil
        link.advance(to: 30)
        XCTAssertEqual(link.shown, ["media"], "touched: wait")
        link.advance(to: 40)
        XCTAssertEqual(link.shown, ["media", "main"], "then back to the page before")
    }

    func testSecondRuleRemembersWhereTheUserWent() {
        let c = core(rules: [AutoPageRule(when: .appFront, app: "a", page: "media"),
                             AutoPageRule(when: .mediaPlaying, page: "main")])
        let link = Link(c, app: app)
        link.advance(to: 1)
        link.tap("toHome")                     // the user is on "home"
        link.advance(to: 20)
        c.frontmostBundleID = "a"
        link.advance(to: 21)
        XCTAssertEqual(link.shown, ["home", "media"])
        link.tap("toHome2")                    // leaves the rule's page
        c.frontmostBundleID = "b"
        link.advance(to: 60)
        XCTAssertEqual(link.shown, ["home", "media", "home"], "rule ended off its page: stays")
        c.frontmostBundleID = "a"
        link.advance(to: 61)
        XCTAssertEqual(link.shown.last, "media")
        c.frontmostBundleID = nil
        link.advance(to: 62)
        XCTAssertEqual(link.shown.last, "home", "back to where the user was when this rule began")
    }

    func testLongRuleEndsStraightOnTheFirstPage() {
        let c = core(rules: [AutoPageRule(when: .appFront, app: "a", page: "home")])
        let link = Link(c, app: app)
        link.tap("toMedia")
        link.advance(to: 20)
        c.frontmostBundleID = "a"
        link.advance(to: 21)
        link.advance(to: 400)
        c.frontmostBundleID = nil
        link.advance(to: 405)
        XCTAssertEqual(link.shown, ["media", "home", "main"], "one move, not media then main")
    }

    func testClaudeWaitingAndRuleCap() {
        let c = core(rules: [AutoPageRule(when: .claudeWaiting, page: "home")])
        XCTAssertNil(c.autoPageTarget)
        c.dashboard.sessions = [ClaudeSessionInfo(sessionID: "s", folder: "x", status: .waiting, since: 0, lastSeen: 0)]
        XCTAssertEqual(c.autoPageTarget, "home")
        let many = (0..<20).map { #"{"when": "media.playing", "page": "p\#($0)"}"# }.joined(separator: ",")
        let json = #"{"schemaVersion": 1, "pages": [], "autoPages": [\#(many)]}"#
        let config = try? JSONDecoder().decode(HostConfig.self, from: Data(json.utf8))
        XCTAssertEqual(config?.autoPages.count, AutoPages.maxRules)
    }

    func testFirstMatchingRuleWinsAndMissingPagesAreSkipped() {
        let c = core(rules: [AutoPageRule(when: .appFront, app: "x.y", page: "gone"),
                             AutoPageRule(when: .mediaPlaying, page: "media"),
                             AutoPageRule(when: .appFront, app: "x.y", page: "home")])
        c.frontmostBundleID = "x.y"
        XCTAssertEqual(c.autoPageTarget, "home")
        XCTAssertNil(core(rules: []).autoPageTarget)
    }

    func testIdleReturnsToFirstPage() {
        let c = core(rules: [])
        let link = Link(c, app: app)
        link.advance(to: 10)
        link.tap("toMedia")
        link.advance(to: 10 + 299)
        XCTAssertEqual(link.shown, ["media"])
        link.advance(to: 10 + 301)
        XCTAssertEqual(link.shown, ["media", "main"], "5 minutes by default")
        link.advance(to: 900)
        XCTAssertEqual(link.shown, ["media", "main"], "only once")
    }

    func testIdleOffAndCustomMinutes() {
        let off = Link(core(rules: [], idle: 0), app: app)
        off.tap("toMedia")
        off.advance(to: 1_000)
        XCTAssertEqual(off.shown, ["media"])
        let one = Link(core(rules: [], idle: 1), app: app)
        one.tap("toMedia")
        one.advance(to: 61)
        XCTAssertEqual(one.shown, ["media", "main"])
    }

    func testConfigDecodesRulesLeniently() throws {
        let json = """
        {"schemaVersion": 1, "pages": [], "settings": {"idleHomeMinutes": -3},
         "autoPages": [
           {"when": "claude.waiting", "page": "claude"},
           {"when": "app.front", "page": "zoom"},
           {"when": "lunar.eclipse", "page": "x"},
           {"when": "media.playing"},
           42,
           {"when": "app.front", "app": "us.zoom.xos", "page": "zoom"}
         ]}
        """
        let config = try JSONDecoder().decode(HostConfig.self, from: Data(json.utf8))
        XCTAssertEqual(config.autoPages, [AutoPageRule(when: .claudeWaiting, page: "claude"),
                                          AutoPageRule(when: .appFront, app: "us.zoom.xos", page: "zoom")])
        XCTAssertNil(config.settings.idleHomeMinutes)
        let again = try JSONDecoder().decode(HostConfig.self, from: JSONEncoder().encode(config))
        XCTAssertEqual(again, config)
        let plain = String(decoding: try JSONEncoder().encode(HostConfig(pages: [])), as: UTF8.self)
        XCTAssertFalse(plain.contains("autoPages"), "no rules: the key is not written")
    }
}
