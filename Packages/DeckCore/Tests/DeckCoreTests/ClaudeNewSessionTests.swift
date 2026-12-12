import XCTest
@testable import DeckCore

/// `claude.newSession` (security.md 5.18): config coding and checks, the script DeckHost writes,
/// gates per connection, rate, key state, import, and layout update 3 for the Claude page.
final class ClaudeNewSessionTests: XCTestCase {
    let app = AppInfo(name: "DeckHost", version: "0.1.0", build: "1")
    let remoteApp = AppInfo(name: "DeckRemote", version: "0.1.0", build: "1")
    let grid = Grid(columns: 5, rows: 3)

    // MARK: Config

    func testCodingDefaultsAndWireShape() throws {
        let plain = try JSONDecoder().decode(Action.self, from: Data(#"{"type":"claude.newSession"}"#.utf8))
        XCTAssertEqual(plain, .claudeNewSession(folder: nil, terminal: .terminal))
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        XCTAssertEqual(String(decoding: try encoder.encode(plain), as: UTF8.self), #"{"type":"claude.newSession"}"#)
        let full = Action.claudeNewSession(folder: "~/Developer/deckOS", terminal: .iterm)
        XCTAssertEqual(String(decoding: try encoder.encode(full), as: UTF8.self),
                       #"{"folder":"~\/Developer\/deckOS","terminal":"iterm","type":"claude.newSession"}"#)
        XCTAssertThrowsError(try JSONDecoder().decode(Action.self, from: Data(
            #"{"type":"claude.newSession","terminal":"warp"}"#.utf8)))
        XCTAssertTrue(plain.runsOnce)
        XCTAssertFalse(plain.acceptsValue)
        XCTAssertFalse(plain.isClaudeChannel)
        XCTAssertTrue(plain.needsClaudeReplyDevice)
        XCTAssertTrue(plain.isEditorWritable)
        XCTAssertEqual(plain.requiredPermissions, [])
        XCTAssertEqual(KeySymbols.symbol(for: plain), KeySymbols.claudeNewSession)
        XCTAssertTrue(KeySymbols.all.contains(KeySymbols.claudeNewSession))
        XCTAssertEqual(ClaudeTerminal.terminal.bundleID, "com.apple.Terminal")
        XCTAssertEqual(ClaudeTerminal.iterm.bundleID, "com.googlecode.iterm2")
    }

    func testFolderRule() {
        for good in ["/", "/Users/efe/Developer/deckOS", "~", "~/", "~/Developer/my project", "/tmp/it's"] {
            XCTAssertTrue(ClaudeNewSession.isValidFolder(good), good)
            XCTAssertTrue(Action.claudeNewSession(folder: good, terminal: .terminal).hasValidFields, good)
        }
        for bad in ["", "Developer", "./x", "~efe/x", "-rf", "/a\nb", "/a\rb", "/a\u{0}b", "/a\u{7}",
                    "/" + String(repeating: "a", count: 1024)] {
            XCTAssertFalse(ClaudeNewSession.isValidFolder(bad), bad.debugDescription)
            XCTAssertFalse(Action.claudeNewSession(folder: bad, terminal: .terminal).hasValidFields)
        }
        XCTAssertThrowsError(try HostConfig(pages: [PageConfig(pageID: "p", title: "P", controls: [
            ControlConfig(controlID: "n", kind: .key, col: 0, row: 0,
                          action: .claudeNewSession(folder: "relative", terminal: .terminal)),
        ])]).validate(grid: grid))
        // No tile on it: the key shows its folder.
        XCTAssertThrowsError(try HostConfig(pages: [PageConfig(pageID: "p", title: "P", controls: [
            ControlConfig(controlID: "n", kind: .key, col: 0, row: 0,
                          action: .claudeNewSession(folder: nil, terminal: .terminal), show: .claudeSessions),
        ])]).validate(grid: grid))
        // A key only.
        XCTAssertThrowsError(try HostConfig(pages: [PageConfig(pageID: "p", title: "P", controls: [
            ControlConfig(controlID: "n", kind: .fader, col: 0, row: 0,
                          action: .claudeNewSession(folder: nil, terminal: .terminal)),
        ])]).validate(grid: grid))
    }

    func testResolvedFolderAndLabel() {
        let home = "/Users/efe"
        XCTAssertEqual(ClaudeNewSession.resolvedFolder(nil, home: home), home)
        XCTAssertEqual(ClaudeNewSession.resolvedFolder("~", home: home), home)
        XCTAssertEqual(ClaudeNewSession.resolvedFolder("~/", home: home), home + "/")
        XCTAssertEqual(ClaudeNewSession.resolvedFolder("~/Developer/deckOS", home: home), "/Users/efe/Developer/deckOS")
        XCTAssertEqual(ClaudeNewSession.resolvedFolder("/opt/x", home: home), "/opt/x")
        XCTAssertNil(ClaudeNewSession.resolvedFolder("x", home: home))
        XCTAssertEqual(ClaudeNewSession.label(nil), "Home")
        XCTAssertEqual(ClaudeNewSession.label("~"), "Home")
        XCTAssertEqual(ClaudeNewSession.label("~/"), "Home")
        XCTAssertEqual(ClaudeNewSession.label("~/Developer/deckOS/"), "deckOS")
        XCTAssertEqual(ClaudeNewSession.label("/"), "/")
        XCTAssertEqual(ClaudeNewSession.label("/" + String(repeating: "x", count: 40)).count, 32)
    }

    // The folder is one single-quoted word: nothing in it is expanded or run (K3).
    func testScriptQuotesTheFolder() {
        XCTAssertEqual(ClaudeNewSession.quoted("/a b"), "'/a b'")
        XCTAssertEqual(ClaudeNewSession.quoted("/it's"), #"'/it'\''s'"#)
        let script = ClaudeNewSession.script(folder: "/tmp/$(touch x)`id`;rm -rf ~ 'q'")
        XCTAssertTrue(script.hasPrefix("#!/bin/sh\n"))
        let lines = script.split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
        XCTAssertTrue(lines.contains(#"rm -f -- "$0""#))
        XCTAssertTrue(lines.contains(#"cd -- '/tmp/$(touch x)`id`;rm -rf ~ '\''q'\''' || exit 1"#))
        XCTAssertTrue(lines.contains("claude --dangerously-load-development-channels server:deckos"))
        XCTAssertTrue(lines.contains(#"exec "${SHELL:-/bin/zsh}" -l"#))
        XCTAssertEqual(ClaudeNewSession.command, "claude --dangerously-load-development-channels server:deckos")
    }

    func testScriptRunsInTheFolderUnderSh() throws {
        #if os(Linux) || os(macOS)
        let fm = FileManager.default
        let base = fm.temporaryDirectory.appendingPathComponent("deckos-ns-\(UUID().uuidString)")
        let folder = base.appendingPathComponent("it's $(x) ` folder")
        let bin = base.appendingPathComponent("bin")
        try fm.createDirectory(at: folder, withIntermediateDirectories: true)
        try fm.createDirectory(at: bin, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: base) }
        // A stand-in `claude` that writes where it ran and with what arguments.
        let out = base.appendingPathComponent("out")
        let fake = bin.appendingPathComponent("claude")
        try "#!/bin/sh\npwd > \(ClaudeNewSession.quoted(out.path))\necho \"$@\" >> \(ClaudeNewSession.quoted(out.path))\n"
            .write(to: fake, atomically: true, encoding: .utf8)
        try fm.setAttributes([.posixPermissions: 0o700], ofItemAtPath: fake.path)
        let script = base.appendingPathComponent("s.command")
        try ClaudeNewSession.script(folder: folder.path).write(to: script, atomically: true, encoding: .utf8)
        try fm.setAttributes([.posixPermissions: 0o700], ofItemAtPath: script.path)
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/bin/sh")
        p.arguments = [script.path]
        // The login shell at the end is /usr/bin/true here (macOS has no /bin/true), so the script ends.
        p.environment = ["PATH": bin.path + ":/usr/bin:/bin", "SHELL": "/usr/bin/true"]
        try p.run()
        p.waitUntilExit()
        XCTAssertEqual(p.terminationStatus, 0)
        let text = try String(contentsOf: out, encoding: .utf8)
        XCTAssertEqual(text, folder.path + "\n--dangerously-load-development-channels server:deckos\n")
        XCTAssertFalse(fm.fileExists(atPath: script.path), "the script deletes itself")
        #endif
    }

    func testImportDisablesIt() {
        var config = makeConfig()
        config.settings.claudeReplies = true
        let imported = config.preparedForImport()
        XCTAssertFalse(imported.settings.claudeReplies)
        XCTAssertFalse(imported.control(id: "new")!.enabled)
        XCTAssertEqual(imported.disabledScriptControls.map(\.controlID), ["new"])
    }

    // MARK: Over a connection

    func makeConfig() -> HostConfig {
        HostConfig(pages: [PageConfig(pageID: "p1", title: "Main", controls: [
            ControlConfig(controlID: "new", kind: .key, col: 0, row: 0, title: "New Session",
                          action: .claudeNewSession(folder: "~/Developer/deckOS", terminal: .terminal)),
        ])])
    }

    func makeCore(replies: Bool = true) -> HostCore {
        var config = makeConfig()
        config.settings.claudeReplies = replies
        return HostCore(hostID: DeckCrypto.newHostID(), registry: DeviceRegistry(), config: config,
                        grid: grid, app: app, supportedActions: [.claudeNewSession])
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

        func tap(_ id: String, now: Double) -> [HostOutput] {
            let down = pump(remote.press(controlID: id, event: .down, t: now), now: now)
            pump(remote.press(controlID: id, event: .up, t: now), now: now)
            return down
        }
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

    func runs(_ outs: [HostOutput]) -> Int {
        outs.filter { if case .runAction(let id, _) = $0 { return id == "new" } else { return false } }.count
    }

    func testKeyStateFollowsTheSwitchNotSessions() {
        let core = makeCore(replies: false)
        XCTAssertEqual(core.controlStates()["new"]?.subtitle, "Off on the Mac")
        XCTAssertEqual(core.controlStates()["new"]?.enabled, false)
        var config = core.config
        config.settings.claudeReplies = true
        core.replaceConfig(config)
        // No open Claude session is needed to start one.
        XCTAssertNil(core.claudeChannels.target)
        let state = core.controlStates()["new"]!
        XCTAssertEqual(state.enabled, true)
        XCTAssertEqual(state.subtitle, "in deckOS")
        XCTAssertEqual(state.note, "Confirm the channel prompt on the Mac")
        XCTAssertEqual(state.title, "New Session")
        XCTAssertEqual(core.controlStates(overVPN: true), core.controlStates())
    }

    func testRunsOnlyForMarkedDevicesOffVPNWithTheSwitch() {
        let core = makeCore()
        let link = connect(core, paired(core))
        XCTAssertEqual(runs(link.tap("new", now: 1)), 1)
        let unmarked = connect(core, paired(core, flagged: false))
        XCTAssertEqual(runs(unmarked.tap("new", now: 20)), 0)
        let vpn = connect(core, paired(core), overVPN: true)
        XCTAssertEqual(runs(vpn.tap("new", now: 40)), 0)
        var config = core.config
        config.settings.claudeReplies = false
        core.replaceConfig(config)
        XCTAssertEqual(runs(link.tap("new", now: 60)), 0)
    }

    // One new session per 5 s from all devices together (K8).
    func testRateAcrossDevices() {
        let core = makeCore()
        let a = connect(core, paired(core))
        let b = connect(core, paired(core))
        XCTAssertEqual(runs(a.tap("new", now: 1)), 1)
        XCTAssertEqual(runs(b.tap("new", now: 3)), 0)
        XCTAssertEqual(runs(a.tap("new", now: 5.5)), 0)
        XCTAssertEqual(runs(b.tap("new", now: 6)), 1)
    }

    // MARK: Layout update 3 (config.md "Layouts after an update")

    func testDefaultClaudePageHasTheKey() throws {
        let page = try XCTUnwrap(HostConfig.defaultConfig.pages.first { $0.pageID == "claude" })
        let key = try XCTUnwrap(page.controls.first { $0.controlID == "claudeYeni" })
        XCTAssertEqual(key.action, .claudeNewSession(folder: nil, terminal: .terminal))
        XCTAssertEqual(key.title, "New Session")
        XCTAssertEqual(page.layouts[.padPortrait]?["claudeYeni"], .at(GridSlot(col: 2, row: 4)))
        XCTAssertEqual(page.layouts[.phonePortrait]?["claudeYeni"], .at(GridSlot(col: 2, row: 5, colSpan: 2)))
        XCTAssertEqual(HostConfig.currentLayoutVersion, 4)
    }

    func testUntouchedVersion2ClaudePageGetsTheKey() throws {
        var old = HostConfig.defaultConfig
        let i = try XCTUnwrap(old.pages.firstIndex { $0.pageID == "claude" })
        old.pages[i] = DashboardLayouts.claudePageV2
        old.layoutVersion = 2
        let (updated, added) = old.addingMissingLayouts(grid: grid)
        XCTAssertEqual(added, ["claude: New Session key"])
        XCTAssertEqual(updated.pages, HostConfig.defaultConfig.pages)
        XCTAssertEqual(updated.layoutVersion, HostConfig.currentLayoutVersion)
        XCTAssertNoThrow(try updated.validate(grid: grid))
        // Runs once.
        XCTAssertEqual(updated.addingMissingLayouts(grid: grid).config, updated)
    }

    // The page version 2 wrote, read back from JSON, is the page the update looks for.
    func testVersion2PageFromJSONMatches() throws {
        let json = #"""
        {"pageID":"claude","title":"Claude","controls":[
          {"controlID":"claudeHalkalar","kind":"key","col":0,"row":0,"show":"claude.rings","colSpan":2,"rowSpan":2},
          {"controlID":"claudeOturumlar","kind":"key","col":2,"row":0,"show":"claude.sessionList","colSpan":3,"rowSpan":2},
          {"controlID":"claudeToken","kind":"key","col":0,"row":2,"show":"claude.tokenRate","colSpan":3},
          {"controlID":"claudeMacDisi","kind":"key","col":3,"row":2,"show":"claude.offMac","colSpan":2}],
         "layouts":{
          "padPortrait":{"claudeHalkalar":{"col":0,"row":0,"colSpan":3,"rowSpan":2},
            "claudeOturumlar":{"col":0,"row":2,"colSpan":3},"claudeToken":{"col":0,"row":3,"colSpan":3},
            "claudeMacDisi":{"col":0,"row":4,"colSpan":3}},
          "phonePortrait":{"claudeHalkalar":{"col":0,"row":0,"colSpan":4,"rowSpan":2},
            "claudeToken":{"col":0,"row":2,"colSpan":2,"rowSpan":2},
            "claudeMacDisi":{"col":2,"row":2,"colSpan":2,"rowSpan":2},
            "claudeOturumlar":{"col":0,"row":4,"colSpan":4,"rowSpan":2}}}}
        """#
        let page = try JSONDecoder().decode(PageConfig.self, from: Data(json.utf8))
        XCTAssertEqual(page, DashboardLayouts.claudePageV2)
    }

    func testEditedClaudePageIsLeftAlone() throws {
        var renamed = DashboardLayouts.claudePageV2
        renamed.title = "AI"
        var moved = DashboardLayouts.claudePageV2
        moved.layouts[.padPortrait]?["claudeToken"] = .hidden
        var removed = DashboardLayouts.claudePageV2
        removed.controls.removeLast()
        for v in removed.layouts.keys { removed.layouts[v]?["claudeMacDisi"] = nil }
        for page in [renamed, moved, removed] {
            let old = HostConfig(pages: [page], layoutVersion: 2)
            let (updated, added) = old.addingMissingLayouts(grid: grid)
            XCTAssertEqual(updated.pages, old.pages)
            XCTAssertEqual(added, [])
            XCTAssertEqual(updated.layoutVersion, HostConfig.currentLayoutVersion)
        }
    }

    // A version 2 Claude page with no own layouts (an older file) gets version 2's layouts, not
    // today's with a gap where the New Session key would be.
    func testOlderFileGetsTheLayoutsThatFitItsPage() throws {
        var page = DashboardLayouts.claudePageV2
        page.layouts = [:]
        let (updated, _) = HostConfig(pages: [page], layoutVersion: 0).addingMissingLayouts(grid: grid)
        XCTAssertEqual(updated.pages[0].layouts, DashboardLayouts.claudeV2)
    }
}
