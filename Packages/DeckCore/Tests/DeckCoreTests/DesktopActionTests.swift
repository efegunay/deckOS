import XCTest
@testable import DeckCore

/// Phase 3 core desktop actions: action field checks, macOS permission badges, config reload
/// and running-action limits (security.md 5, 10, K2, K3, K8; protocol.md 6.4, 7.1).
final class DesktopActionTests: XCTestCase {
    let app = AppInfo(name: "DeckHost", version: "0.1.0", build: "1")
    let grid = Grid(columns: 5, rows: 3)

    func config(_ controls: [ControlConfig]) -> HostConfig {
        HostConfig(pages: [PageConfig(pageID: "p1", title: "Main", controls: controls)])
    }

    func key(_ id: String, col: Int, _ action: Action?) -> ControlConfig {
        ControlConfig(controlID: id, kind: .key, col: col, row: 0, title: id, action: action)
    }

    // MARK: Field checks (K3)

    func testActionFieldChecks() {
        XCTAssertTrue(Action.openApp(bundleID: "com.apple.Safari").hasValidFields)
        XCTAssertTrue(Action.openApp(bundleID: "org.mozilla.firefox-dev").hasValidFields)
        XCTAssertFalse(Action.openApp(bundleID: "").hasValidFields)
        XCTAssertFalse(Action.openApp(bundleID: "com.apple.Safari; rm").hasValidFields)
        XCTAssertFalse(Action.openApp(bundleID: "/Applications/Safari.app").hasValidFields)
        XCTAssertFalse(Action.openApp(bundleID: String(repeating: "a", count: 256)).hasValidFields)

        XCTAssertTrue(Action.appleShortcut(name: "Işıkları kapat").hasValidFields)
        XCTAssertTrue(Action.appleShortcut(name: "Living room - movie mode").hasValidFields)
        XCTAssertFalse(Action.appleShortcut(name: "").hasValidFields)
        XCTAssertFalse(Action.appleShortcut(name: "--input-path").hasValidFields)
        XCTAssertFalse(Action.appleShortcut(name: "-i").hasValidFields)
        XCTAssertFalse(Action.appleShortcut(name: "a\nb").hasValidFields)
        XCTAssertFalse(Action.appleShortcut(name: "a\u{0}b").hasValidFields)

        XCTAssertTrue(Action.keyboardShortcut(KeyboardShortcut(keyCode: 0)).hasValidFields)
        XCTAssertTrue(Action.keyboardShortcut(KeyboardShortcut(keyCode: 127, modifiers: [.command])).hasValidFields)
        XCTAssertFalse(Action.keyboardShortcut(KeyboardShortcut(keyCode: 128)).hasValidFields)
        XCTAssertFalse(Action.keyboardShortcut(KeyboardShortcut(keyCode: -1)).hasValidFields)

        XCTAssertTrue(Action.system(.restart).hasValidFields)
    }

    func testValidateRejectsMalformedActionFields() {
        let bad = config([key("a", col: 0, .appleShortcut(name: "-x"))])
        XCTAssertThrowsError(try bad.validate(grid: grid)) {
            XCTAssertEqual($0 as? ConfigError, .invalidAction(controlID: "a"))
        }
        let good = config([
            key("a", col: 0, .openApp(bundleID: "com.apple.Safari")),
            key("b", col: 1, .keyboardShortcut(KeyboardShortcut(keyCode: 21, modifiers: [.command, .shift]))),
            key("c", col: 2, .appleShortcut(name: "Işıkları aç")),
            key("d", col: 3, .system(.lockScreen)),
        ])
        XCTAssertNoThrow(try good.validate(grid: grid))
    }

    func testDecodedIrreversibleSystemActionConfirmsOnMac() throws {
        // A hand-written config without "confirmOnMac" gets the K8 default.
        let json = """
        { "schemaVersion": 1, "pages": [ { "pageID": "p", "title": "Main", "controls": [
          { "controlID": "r", "kind": "key", "col": 0, "row": 0,
            "action": { "type": "system", "action": "restart" } },
          { "controlID": "s", "kind": "key", "col": 1, "row": 0,
            "action": { "type": "system", "action": "sleep" } },
          { "controlID": "k", "kind": "key", "col": 2, "row": 0,
            "action": { "type": "shortcuts.run", "name": "Işıkları kapat" } } ] } ] }
        """
        let c = try HostConfig.decode(Data(json.utf8))
        XCTAssertNoThrow(try c.validate(grid: grid))
        XCTAssertEqual(c.control(id: "r")?.confirmOnMac, true)
        XCTAssertEqual(c.control(id: "s")?.confirmOnMac, false)
        XCTAssertEqual(c.control(id: "k")?.confirmOnMac, false)
    }

    // MARK: Permissions (security.md 10)

    func testRequiredPermissions() {
        XCTAssertEqual(Action.keyboardShortcut(KeyboardShortcut(keyCode: 1)).requiredPermissions, [.accessibility])
        XCTAssertEqual(Action.system(.lockScreen).requiredPermissions, [.accessibility])
        XCTAssertEqual(Action.system(.restart).requiredPermissions, [.automation])
        XCTAssertEqual(Action.system(.shutDown).requiredPermissions, [.automation])
        XCTAssertEqual(Action.system(.logOut).requiredPermissions, [.automation])
        XCTAssertEqual(Action.system(.sleep).requiredPermissions, [])
        XCTAssertEqual(Action.system(.quitAllApps).requiredPermissions, [])
        XCTAssertEqual(Action.openApp(bundleID: "a").requiredPermissions, [])
        XCTAssertEqual(Action.appleShortcut(name: "a").requiredPermissions, [])

        var c = config([
            key("a", col: 0, .openApp(bundleID: "a")),
            key("k", col: 1, .keyboardShortcut(KeyboardShortcut(keyCode: 1))),
            key("r", col: 2, .system(.restart)),
        ])
        XCTAssertEqual(c.requiredPermissions, [.accessibility, .automation])
        c.pages[0].controls[1].enabled = false
        XCTAssertEqual(c.requiredPermissions, [.automation])
    }

    func testMissingPermissionDisablesControlWithBadge() {
        let core = HostCore(hostID: DeckCrypto.newHostID(), registry: DeviceRegistry(), config: config([
            key("a", col: 0, .openApp(bundleID: "a")),
            key("k", col: 1, .keyboardShortcut(KeyboardShortcut(keyCode: 1))),
        ]), grid: grid, app: app, supportedActions: [.openApp, .keyboardShortcut])
        XCTAssertEqual(core.snapshot().states["k"], ControlState(title: "k", enabled: true))

        core.grantedPermissions = []
        let s = core.snapshot()
        XCTAssertEqual(s.states["a"], ControlState(title: "a", enabled: true))
        XCTAssertEqual(s.states["k"], ControlState(title: "k", badge: HostCore.permissionBadge, enabled: false))
        XCTAssertFalse(core.isRunnable(core.config.control(id: "k")!))
    }

    // MARK: Reload and permission changes on a live connection (protocol.md 6.4, 7.1)

    func connected(_ core: HostCore) -> HostConnection {
        let signer = SoftwareDeviceSigner()
        core.registryAddForTests(signer)
        let cb = DeckCrypto.randomBytes(32)
        let host = HostConnection(core: core, channelBinding: cb, address: "10.0.0.2", now: 0)
        let remote = RemoteSession(mode: .connect(hostID: core.hostID), signer: signer, channelBinding: cb,
                                   app: app, device: DeviceInfo(kind: "ipad", name: "iPad"), now: 0)
        var toHost: [Data] = [], toRemote: [Data] = []
        func take(_ outs: [RemoteOutput]) { for o in outs { if case .send(let d) = o { toHost.append(d) } } }
        take(remote.start())
        while !toHost.isEmpty || !toRemote.isEmpty {
            if !toHost.isEmpty {
                for o in host.receive(toHost.removeFirst(), now: 0) { if case .send(let d) = o { toRemote.append(d) } }
            }
            if !toRemote.isEmpty { take(remote.receive(toRemote.removeFirst(), now: 0)) }
        }
        XCTAssertTrue(host.isAuthenticated)
        return host
    }

    func down(_ id: String, rev: Int, msg: Int, _ e: KeyEvent = .down) -> Data {
        try! WireCoding.encode(Envelope(id: msg, .input(InputBody(layoutRevision: rev, controlID: id,
                                                                  event: .key(e), t: 1))))
    }

    func snapshots(_ outs: [HostOutput]) -> [SnapshotBody] {
        outs.compactMap {
            guard case .send(let d) = $0, case .snapshot(let s)? = try? WireCoding.decode(d).message else { return nil }
            return s
        }
    }

    func testHostChangedSendsSnapshotAndCancelsChangedPressedKeys() {
        let before = config([
            key("a", col: 0, .openApp(bundleID: "a")),
            key("b", col: 1, .openApp(bundleID: "b")),
            key("c", col: 2, .openApp(bundleID: "c")),
        ])
        let core = HostCore(hostID: DeckCrypto.newHostID(), registry: DeviceRegistry(), config: before,
                            grid: grid, app: app)
        let host = connected(core)
        for (i, id) in ["a", "b", "c"].enumerated() {
            XCTAssertEqual(host.receive(down(id, rev: 1, msg: 10 + i), now: 1),
                           [.runAction(controlID: id, inputID: 10 + i)])
        }
        // "a" unchanged, "b" gets another action, "c" is removed: same layout positions for a, b.
        var after = before
        after.pages[0].controls[1].action = .openApp(bundleID: "other")
        after.pages[0].controls.remove(at: 2)
        core.replaceConfig(after)
        let rev = core.layoutRevision
        XCTAssertEqual(rev, 2, "removing a control changes the layout")

        let out = host.hostChanged(previous: before)
        XCTAssertEqual(snapshots(out).map(\.layoutRevision), [rev])
        // "a" is still pressed: a repeated down is a no-op. "b" was cancelled: a new down runs.
        XCTAssertEqual(host.receive(down("a", rev: rev, msg: 20), now: 2), [])
        XCTAssertEqual(host.receive(down("b", rev: rev, msg: 21), now: 2), [.runAction(controlID: "b", inputID: 21)])
    }

    func testPermissionGrantedLaterEnablesKey() {
        let c = config([key("k", col: 0, .keyboardShortcut(KeyboardShortcut(keyCode: 1)))])
        let core = HostCore(hostID: DeckCrypto.newHostID(), registry: DeviceRegistry(), config: c,
                            grid: grid, app: app, supportedActions: [.keyboardShortcut])
        core.grantedPermissions = []
        let host = connected(core)
        XCTAssertEqual(host.receive(down("k", rev: 1, msg: 1), now: 1).count, 1, "action_failed")
        _ = host.receive(down("k", rev: 1, msg: 2, .up), now: 1)

        core.grantedPermissions = [.accessibility]
        let out = host.hostChanged(previous: c)
        XCTAssertEqual(snapshots(out).first?.states["k"], ControlState(title: "k", enabled: true))
        XCTAssertEqual(host.receive(down("k", rev: 1, msg: 3), now: 2), [.runAction(controlID: "k", inputID: 3)])
    }

    func testHostChangedIgnoresUnauthenticated() {
        let core = HostCore(hostID: DeckCrypto.newHostID(), registry: DeviceRegistry(),
                            config: config([key("a", col: 0, .openApp(bundleID: "a"))]), grid: grid, app: app)
        let host = HostConnection(core: core, channelBinding: DeckCrypto.randomBytes(32), address: "x", now: 0)
        XCTAssertEqual(host.hostChanged(previous: core.config), [])
    }

    // MARK: Running-action limits (K8)

    func testRunningActionsLimits() {
        var r = RunningActions()
        XCTAssertTrue(r.begin("a"))
        XCTAssertFalse(r.begin("a"), "same action while running is ignored")
        XCTAssertTrue(r.begin("b"))
        XCTAssertTrue(r.begin("c"))
        XCTAssertTrue(r.begin("d"))
        XCTAssertFalse(r.begin("e"), "at most 4 at once")
        r.end("a")
        XCTAssertFalse(r.isRunning("a"))
        XCTAssertTrue(r.begin("e"))
        XCTAssertEqual(RunningActions.timeoutSeconds, 30)
    }
}
