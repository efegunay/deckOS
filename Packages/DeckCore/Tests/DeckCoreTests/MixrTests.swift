import XCTest
@testable import DeckCore

/// Phase 4, Mixr keys: Mixr's local API wire format, the Mixr state and how Mixr controls are
/// shown and driven, and fader/rotary input on the host (protocol.md 6.2-6.4, 7.2, 9;
/// security.md 8, K3).
final class MixrTests: XCTestCase {
    let app = AppInfo(name: "DeckHost", version: "0.1.0", build: "1")
    let grid = Grid(columns: 5, rows: 3)
    let music = MixrApp(appID: "com.apple.Music", name: "Music", bundleID: "com.apple.Music",
                        volume: 0.5, muted: false)

    private func object(_ data: Data) throws -> [String: Any] {
        XCTAssertEqual(data.last, 0x0A)
        return try XCTUnwrap(try JSONSerialization.jsonObject(with: data.dropLast()) as? [String: Any])
    }

    // MARK: Wire format (protocol.md 9.2)

    func testRequestLines() throws {
        let hello = try object(MixrRequest.hello(client: "DeckHost/0.1.0").line(id: 1))
        XCTAssertEqual(hello["type"] as? String, "hello")
        XCTAssertEqual(hello["id"] as? Int, 1)
        let body = try XCTUnwrap(hello["body"] as? [String: Any])
        XCTAssertEqual(body["api"] as? [String: Int], ["min": 1, "max": 1])
        XCTAssertEqual(body["client"] as? String, "DeckHost/0.1.0")

        let volume = try object(MixrRequest.appSetVolume(appID: "a", volume: 1.7).line(id: 2))
        XCTAssertEqual((volume["body"] as? [String: Any])?["volume"] as? Double, 1, "clamped before sending")
        let nan = try object(MixrRequest.outputSetVolume(.nan).line(id: 3))
        XCTAssertEqual((nan["body"] as? [String: Any])?["volume"] as? Double, 1, "never sends a non-number")

        let output = try object(MixrRequest.appSetOutput(appID: "a", outputUID: nil).line(id: 4))
        let outputBody = try XCTUnwrap(output["body"] as? [String: Any])
        XCTAssertTrue(outputBody.keys.contains("outputUID"))
        XCTAssertTrue(outputBody["outputUID"] is NSNull, "null = follow the system output")

        let list = try object(MixrRequest.appsList.line(id: 5))
        XCTAssertEqual(list["type"] as? String, "apps.list")
        XCTAssertEqual((list["body"] as? [String: Any])?.isEmpty, true)

        let subscribe = try object(MixrRequest.subscribe(MixrTopic.allCases).line(id: 6))
        XCTAssertEqual((subscribe["body"] as? [String: Any])?["topics"] as? [String], ["apps", "output", "devices"])
    }

    func testDecodesRepliesEventsAndErrors() {
        func decode(_ s: String) -> MixrMessage? { MixrMessage.decode(Data(s.utf8)) }
        XCTAssertEqual(decode(#"{"type":"hello","re":1,"body":{"api":1,"server":"Mixr/0.1"}}"#),
                       .hello(re: 1, api: 1))
        XCTAssertEqual(decode(#"{"type":"apps.changed","body":{"apps":[{"appID":"com.apple.Music","name":"Music","bundleID":"com.apple.Music","volume":0.5,"muted":false}]}}"#),
                       .apps(re: nil, [music]))
        XCTAssertEqual(decode(#"{"type":"app.setMuted","re":4,"body":{"app":{"appID":"x","name":"X","volume":1,"muted":true,"outputUID":"BuiltIn"}}}"#),
                       .app(re: 4, MixrApp(appID: "x", name: "X", volume: 1, muted: true, outputUID: "BuiltIn")))
        XCTAssertEqual(decode(#"{"type":"output.changed","body":{"output":{"name":"AirPods","volume":0.3,"muted":false,"canSetVolume":true,"canMute":true}}}"#),
                       .output(re: nil, MixrOutput(name: "AirPods", volume: 0.3, muted: false, canSetVolume: true, canMute: true)))
        XCTAssertEqual(decode(#"{"type":"devices.list","re":2,"body":{"devices":[{"uid":"u","name":"n"}]}}"#),
                       .devices(re: 2, [MixrDevice(uid: "u", name: "n")]))
        XCTAssertEqual(decode(#"{"type":"error","re":9,"body":{"code":"app_not_running"}}"#),
                       .error(re: 9, code: "app_not_running"))
        XCTAssertEqual(decode(#"{"type":"something.new","re":3,"body":{}}"#), .other(re: 3))
        XCTAssertNil(decode("not json"))
        XCTAssertNil(decode(#"{"type":"apps.changed","body":{"apps":"x"}}"#))
    }

    func testLineBuffer() {
        var buffer = MixrLineBuffer()
        XCTAssertEqual(buffer.append(Data("{\"a\":1}\n{\"b\"".utf8)), [Data("{\"a\":1}".utf8)])
        XCTAssertEqual(buffer.append(Data(":2}\n\n".utf8)), [Data("{\"b\":2}".utf8)])
        XCTAssertNil(buffer.append(Data(repeating: 0x61, count: MixrAPI.maxLineBytes)))
    }

    // MARK: State and display (protocol.md 9.1, 9.3)

    func testStateAppliesMessages() {
        var state = MixrState(connected: true)
        state.apply(.apps(re: nil, [music]))
        var muted = music
        muted.muted = true
        state.apply(.app(re: 3, muted))
        XCTAssertEqual(state.app("com.apple.Music")?.muted, true)
        // A reply for an app that left the list does not bring it back.
        state.apply(.app(re: 4, MixrApp(appID: "gone", name: "Gone", volume: 1, muted: false)))
        XCTAssertNil(state.app("gone"))
        state.apply(.output(re: nil, MixrOutput(volume: 0.2, canSetVolume: true)))
        XCTAssertEqual(state.output?.volume, 0.2)
    }

    func testDisplayFollowsMixr() {
        let volume = Action.mixrAppVolume(appID: "com.apple.Music", step: nil)
        let mute = Action.mixrAppMute(appID: "com.apple.Music")
        var state = MixrState()
        XCTAssertEqual(state.display(for: volume), MixrDisplay(available: false, value: nil, badge: "Mixr kapalı"))
        XCTAssertEqual(state.display(for: .mixrOutputMute)?.badge, MixrAPI.offBadge)
        XCTAssertNil(state.display(for: .openApp(bundleID: "x")))

        state.connected = true
        XCTAssertEqual(state.display(for: mute), MixrDisplay(available: false, value: nil, badge: "Çalmıyor"))
        state.apps = [music]
        XCTAssertEqual(state.display(for: volume), MixrDisplay(available: true, value: 0.5, badge: nil))
        state.apps[0].muted = true
        XCTAssertEqual(state.display(for: mute), MixrDisplay(available: true, value: nil, badge: "Sessiz"))

        XCTAssertEqual(state.display(for: .mixrOutputVolume(step: nil))?.available, false, "no output yet")
        state.output = MixrOutput(name: "Speakers", volume: 0.4, muted: false, canSetVolume: true, canMute: false)
        XCTAssertEqual(state.display(for: .mixrOutputVolume(step: nil)),
                       MixrDisplay(available: true, value: 0.4, badge: nil))
        XCTAssertEqual(state.display(for: .mixrOutputMute)?.available, false, "device has no mute")

        state.devices = [MixrDevice(uid: "BuiltIn", name: "Speakers")]
        XCTAssertEqual(state.display(for: .mixrAppOutput(appID: "com.apple.Music", outputUID: "BuiltIn"))?.available, true)
        XCTAssertEqual(state.display(for: .mixrAppOutput(appID: "com.apple.Music", outputUID: "AirPods"))?.available, false)
        XCTAssertEqual(state.display(for: .mixrAppOutput(appID: "com.apple.Music", outputUID: nil))?.available, true)
    }

    func testRequestsForInput() {
        var state = MixrState(connected: true, apps: [music],
                              output: MixrOutput(volume: 0.9, muted: true, canSetVolume: true, canMute: true))
        let id = "com.apple.Music"
        // Mute keys set the opposite of what Mixr reports (absolute, so a resend is harmless).
        XCTAssertEqual(state.request(for: .mixrAppMute(appID: id), event: .key(.down)),
                       .appSetMuted(appID: id, muted: true))
        XCTAssertNil(state.request(for: .mixrAppMute(appID: id), event: .key(.up)))
        XCTAssertEqual(state.request(for: .mixrOutputMute, event: .key(.down)), .outputSetMuted(false))
        // Faders set the value; rotaries and keys step it, clamped to 0...1.
        XCTAssertEqual(state.request(for: .mixrAppVolume(appID: id, step: nil), event: .fader(phase: .change, value: 0.3)),
                       .appSetVolume(appID: id, volume: 0.3))
        XCTAssertEqual(state.request(for: .mixrAppVolume(appID: id, step: nil), event: .rotary(delta: 5)),
                       .appSetVolume(appID: id, volume: 0.5 + 5 * MixrAPI.defaultRotaryStep))
        XCTAssertEqual(state.request(for: .mixrAppVolume(appID: id, step: 0.1), event: .rotary(delta: -10)),
                       .appSetVolume(appID: id, volume: 0))
        XCTAssertEqual(state.request(for: .mixrOutputVolume(step: 0.25), event: .key(.down)), .outputSetVolume(1))
        XCTAssertNil(state.request(for: .mixrOutputVolume(step: nil), event: .key(.down)), "a key needs a step")
        XCTAssertEqual(state.request(for: .mixrAppOutput(appID: id, outputUID: nil), event: .key(.down)),
                       .appSetOutput(appID: id, outputUID: nil))
        // Nothing for apps that do not play, or while Mixr is off.
        XCTAssertNil(state.request(for: .mixrAppMute(appID: "other"), event: .key(.down)))
        state.connected = false
        XCTAssertNil(state.request(for: .mixrAppMute(appID: id), event: .key(.down)))
        XCTAssertNil(state.request(for: .openApp(bundleID: "x"), event: .key(.down)))
    }

    func testMixrActionFieldChecks() {
        XCTAssertTrue(Action.mixrAppMute(appID: "com.apple.Music").hasValidFields)
        XCTAssertTrue(Action.mixrAppMute(appID: "pid:123").hasValidFields)
        XCTAssertFalse(Action.mixrAppMute(appID: "").hasValidFields)
        XCTAssertFalse(Action.mixrAppMute(appID: "a\nb").hasValidFields)
        XCTAssertFalse(Action.mixrAppMute(appID: String(repeating: "a", count: 513)).hasValidFields)
        XCTAssertTrue(Action.mixrAppVolume(appID: "a", step: -0.1).hasValidFields)
        XCTAssertFalse(Action.mixrAppVolume(appID: "a", step: .nan).hasValidFields)
        XCTAssertFalse(Action.mixrAppVolume(appID: "a", step: 0).hasValidFields)
        XCTAssertFalse(Action.mixrOutputVolume(step: 2).hasValidFields)
        XCTAssertFalse(Action.mixrAppOutput(appID: "a", outputUID: "").hasValidFields)
        XCTAssertTrue(Action.mixrAppOutput(appID: "a", outputUID: nil).hasValidFields)
    }

    // MARK: Host: states and patches (protocol.md 7.2, 9.3)

    func mixrCore() -> HostCore {
        let config = HostConfig(pages: [PageConfig(pageID: "p1", title: "Main", controls: [
            ControlConfig(controlID: "open", kind: .key, col: 0, row: 0, title: "Safari",
                          action: .openApp(bundleID: "com.apple.Safari")),
            ControlConfig(controlID: "mute", kind: .key, col: 1, row: 0, title: "Müzik",
                          action: .mixrAppMute(appID: "com.apple.Music")),
            ControlConfig(controlID: "fader", kind: .fader, col: 4, row: 0, rowSpan: 3, title: "Müzik",
                          action: .mixrAppVolume(appID: "com.apple.Music", step: nil)),
            ControlConfig(controlID: "knob", kind: .rotary, col: 3, row: 0, title: "Ses",
                          action: .mixrOutputVolume(step: nil)),
            ControlConfig(controlID: "shortcut", kind: .key, col: 2, row: 0, title: "K",
                          action: .keyboardShortcut(KeyboardShortcut(keyCode: 1))),
        ])])
        return HostCore(hostID: DeckCrypto.newHostID(), registry: DeviceRegistry(), config: config, grid: grid,
                        app: app, supportedActions: HostCore.mixrActions.union([.openApp, .keyboardShortcut]))
    }

    func testSnapshotShowsMixrOffAndPlainControlsUnchanged() {
        let core = mixrCore()
        let states = core.snapshot().states
        XCTAssertEqual(states["open"], ControlState(title: "Safari", enabled: true))
        XCTAssertEqual(states["mute"], ControlState(title: "Müzik", badge: "Mixr kapalı", enabled: false))
        XCTAssertEqual(states["fader"], ControlState(title: "Müzik", badge: "Mixr kapalı", enabled: false))

        core.mixr = MixrState(connected: true, apps: [music],
                              output: MixrOutput(volume: 0.7, canSetVolume: true, canMute: true))
        let on = core.snapshot().states
        XCTAssertEqual(on["mute"], ControlState(title: "Müzik", enabled: true))
        XCTAssertEqual(on["fader"], ControlState(title: "Müzik", value: 0.5, enabled: true))
        XCTAssertEqual(on["knob"], ControlState(title: "Ses", value: 0.7, enabled: true))

        // A missing macOS permission wins over Mixr's badge.
        core.grantedPermissions = []
        XCTAssertEqual(core.snapshot().states["shortcut"]?.badge, HostCore.permissionBadge)
    }

    func testUnsupportedMixrActionShowsNoMixrState() {
        let core = mixrCore()
        core.supportedActions = [.openApp]
        XCTAssertEqual(core.snapshot().states["mute"], ControlState(title: "Müzik", enabled: false))
    }

    /// An authenticated host connection plus the remote that applies what it sends.
    func connected(_ core: HostCore) -> (HostConnection, RemoteSession) {
        let signer = SoftwareDeviceSigner()
        core.registryAddForTests(signer)
        let cb = DeckCrypto.randomBytes(32)
        let host = HostConnection(core: core, channelBinding: cb, address: "10.0.0.2", now: 0)
        let remote = RemoteSession(mode: .connect(hostID: core.hostID), signer: signer, channelBinding: cb,
                                   app: app, device: DeviceInfo(kind: "ipad", name: "iPad"), now: 0)
        deliver(remote.start(), to: host, remote)
        XCTAssertTrue(host.isAuthenticated)
        return (host, remote)
    }

    /// Delivers frames both ways until neither side sends more. Returns the last remote view.
    @discardableResult
    func deliver(_ start: [RemoteOutput], to host: HostConnection, _ remote: RemoteSession,
                 hostFirst: [HostOutput] = []) -> RemoteViewState? {
        var toHost: [Data] = [], toRemote: [Data] = []
        var view: RemoteViewState?
        func takeRemote(_ outs: [RemoteOutput]) {
            for o in outs {
                if case .send(let d) = o { toHost.append(d) }
                if case .view(let v) = o { view = v }
            }
        }
        func takeHost(_ outs: [HostOutput]) { for o in outs { if case .send(let d) = o { toRemote.append(d) } } }
        takeRemote(start)
        takeHost(hostFirst)
        while !toHost.isEmpty || !toRemote.isEmpty {
            if !toHost.isEmpty { takeHost(host.receive(toHost.removeFirst(), now: 0)) }
            if !toRemote.isEmpty { takeRemote(remote.receive(toRemote.removeFirst(), now: 0)) }
        }
        return view
    }

    func patches(_ outs: [HostOutput]) -> [StatePatchBody] {
        outs.compactMap {
            guard case .send(let d) = $0, case .statePatch(let p)? = try? WireCoding.decode(d).message else { return nil }
            return p
        }
    }

    func testMixrChangesBecomeStatePatches() {
        let core = mixrCore()
        let (host, remote) = connected(core)
        XCTAssertEqual(host.statesChanged(), [], "nothing changed since the snapshot")

        core.mixr = MixrState(connected: true, apps: [music])
        let first = host.statesChanged()
        let patch = try! XCTUnwrap(patches(first).first)
        XCTAssertEqual(patch.revision, 2)
        XCTAssertEqual(patch.changes["fader"], ControlStatePatch(value: .set(0.5), badge: .delete, enabled: .set(true)))
        XCTAssertNil(patch.changes["open"], "unchanged controls are left out")
        // Mixr runs but reported no output yet: the knob stays disabled without the "off" badge.
        XCTAssertEqual(patch.changes["knob"], ControlStatePatch(badge: .delete))
        let view = deliver([], to: host, remote, hostFirst: first)
        XCTAssertEqual(view?.states["fader"], ControlState(title: "Müzik", value: 0.5, enabled: true))
        XCTAssertEqual(view?.revision, 2, "the remote applied it without asking for resync")

        core.mixr.apps[0].volume = 0.25
        let secondOut = host.statesChanged()
        let second = patches(secondOut)
        XCTAssertEqual(second.map(\.revision), [3])
        XCTAssertEqual(second.first?.changes, ["fader": ControlStatePatch(value: .set(0.25))])
        XCTAssertEqual(deliver([], to: host, remote, hostFirst: secondOut)?.revision, 3)

        // Mixr quits: Mixr controls go back to "Mixr kapalı".
        core.mixr = MixrState()
        let off = deliver([], to: host, remote, hostFirst: host.statesChanged())
        XCTAssertEqual(off?.states["mute"], ControlState(title: "Müzik", badge: "Mixr kapalı", enabled: false))
        XCTAssertEqual(off?.revision, 4)
    }

    func testSnapshotRestartsPatchRevision() {
        let core = mixrCore()
        let (host, _) = connected(core)
        core.mixr = MixrState(connected: true, apps: [music])
        XCTAssertEqual(patches(host.statesChanged()).map(\.revision), [2])
        _ = host.hostChanged(previous: core.config)     // sends a snapshot (revision 1)
        core.mixr.apps[0].muted = true
        XCTAssertEqual(patches(host.statesChanged()).map(\.revision), [2])
    }

    func testStatesChangedIgnoresUnauthenticated() {
        let core = mixrCore()
        let host = HostConnection(core: core, channelBinding: DeckCrypto.randomBytes(32), address: "x", now: 0)
        core.mixr = MixrState(connected: true, apps: [music])
        XCTAssertEqual(host.statesChanged(), [])
    }

    // MARK: Host: fader, rotary and Mixr keys (protocol.md 2, 6.2-6.4)

    func input(_ id: String, _ event: InputEvent, msg: Int, rev: Int = 1) -> Data {
        try! WireCoding.encode(Envelope(id: msg, .input(InputBody(layoutRevision: rev, controlID: id,
                                                                  event: event, t: 1))))
    }

    func errorCodes(_ outs: [HostOutput]) -> [ErrorCode] {
        outs.compactMap {
            guard case .send(let d) = $0, case .error(let e)? = try? WireCoding.decode(d).message else { return nil }
            return e.code
        }
    }

    func testMixrKeyRunsOnlyWhileMixrRuns() {
        let core = mixrCore()
        let (host, _) = connected(core)
        XCTAssertEqual(errorCodes(host.receive(input("mute", .key(.down), msg: 1), now: 1)), [.actionFailed])
        _ = host.receive(input("mute", .key(.up), msg: 2), now: 1)
        core.mixr = MixrState(connected: true, apps: [music])
        XCTAssertEqual(host.receive(input("mute", .key(.down), msg: 3), now: 2), [.runAction(controlID: "mute", inputID: 3)])
    }

    func testFaderNeedsBeginAndEndsOnce() {
        let core = mixrCore()
        core.mixr = MixrState(connected: true, apps: [music])
        let (host, _) = connected(core)
        // `change` and `end` without an accepted `begin` are ignored (protocol.md 6.2).
        XCTAssertEqual(host.receive(input("fader", .fader(phase: .change, value: 0.2), msg: 1), now: 1), [])
        XCTAssertEqual(host.receive(input("fader", .fader(phase: .end, value: 0.2), msg: 2), now: 1), [])

        let begin = InputEvent.fader(phase: .begin, value: 0.3)
        XCTAssertEqual(host.receive(input("fader", begin, msg: 3), now: 1),
                       [.runInput(controlID: "fader", event: begin, inputID: 3)])
        let change = InputEvent.fader(phase: .change, value: 0.4)
        XCTAssertEqual(host.receive(input("fader", change, msg: 4), now: 1.1),
                       [.runInput(controlID: "fader", event: change, inputID: 4)])
        let end = InputEvent.fader(phase: .end, value: 0.45)
        XCTAssertEqual(host.receive(input("fader", end, msg: 5), now: 1.2),
                       [.runInput(controlID: "fader", event: end, inputID: 5)])
        XCTAssertEqual(host.receive(input("fader", end, msg: 6), now: 1.3), [], "a second end is ignored")
    }

    func testContinuousInputIsLimitedPerControlButEndIsNot() {
        let core = mixrCore()
        core.mixr = MixrState(connected: true, apps: [music], output: MixrOutput(volume: 0.5, canSetVolume: true))
        let (host, _) = connected(core)
        var accepted = 0
        _ = host.receive(input("fader", .fader(phase: .begin, value: 0.1), msg: 1), now: 1)
        for i in 0..<40 {
            let out = host.receive(input("fader", .fader(phase: .change, value: 0.5), msg: 10 + i), now: 1.5)
            if case .runInput? = out.first { accepted += 1 }
        }
        XCTAssertEqual(accepted, Limits.continuousEventsPerSecondPerControl - 1, "begin counts too")
        let end = host.receive(input("fader", .fader(phase: .end, value: 0.6), msg: 60), now: 1.5)
        XCTAssertEqual(end, [.runInput(controlID: "fader", event: .fader(phase: .end, value: 0.6), inputID: 60)])

        // The limit is per control: the rotary still works, and a second later the fader too.
        let turn = InputEvent.rotary(delta: 3)
        XCTAssertEqual(host.receive(input("knob", turn, msg: 70), now: 1.5),
                       [.runInput(controlID: "knob", event: turn, inputID: 70)])
        let begin = InputEvent.fader(phase: .begin, value: 0.2)
        XCTAssertEqual(host.receive(input("fader", begin, msg: 71), now: 2.6),
                       [.runInput(controlID: "fader", event: begin, inputID: 71)])
    }

    func testContinuousInputOnDisabledControlFails() {
        let core = mixrCore()     // Mixr off
        let (host, _) = connected(core)
        XCTAssertEqual(errorCodes(host.receive(input("knob", .rotary(delta: 1), msg: 1), now: 1)), [.actionFailed])
        XCTAssertEqual(errorCodes(host.receive(input("fader", .fader(phase: .begin, value: 0.1), msg: 2), now: 1)),
                       [.actionFailed])
        XCTAssertEqual(host.receive(input("fader", .fader(phase: .end, value: 0.1), msg: 3), now: 1), [],
                       "a refused begin leaves nothing to end")
    }

    func testRefusedContinuousInputIsRateLimitedToo() {
        let core = mixrCore()     // Mixr off: every rotary input is refused
        let (host, _) = connected(core)
        var errors = 0
        for i in 0..<40 { errors += errorCodes(host.receive(input("knob", .rotary(delta: 1), msg: i), now: 1)).count }
        XCTAssertEqual(errors, Limits.continuousEventsPerSecondPerControl)
    }

    func testReloadStopsDraggedFaderWhoseActionChanged() {
        let core = mixrCore()
        core.mixr = MixrState(connected: true, apps: [music])
        let (host, _) = connected(core)
        _ = host.receive(input("fader", .fader(phase: .begin, value: 0.1), msg: 1), now: 1)
        let before = core.config
        var after = before
        after.pages[0].controls[2].action = .mixrAppVolume(appID: "com.spotify.client", step: nil)
        core.replaceConfig(after)
        _ = host.hostChanged(previous: before)
        XCTAssertEqual(host.receive(input("fader", .fader(phase: .end, value: 0.9), msg: 2), now: 1.1), [],
                       "the old drag's end must not set the new app's volume")
    }

    // MARK: Remote: fader and rotary input (protocol.md 6.2, 6.3)

    func testRemoteSendsClampedFaderAndRotary() throws {
        let core = mixrCore()
        let (_, remote) = connected(core)
        func body(_ outs: [RemoteOutput]) throws -> InputBody? {
            guard case .send(let d)? = outs.first, case .input(let b) = try WireCoding.decode(d).message else {
                return nil
            }
            return b
        }
        XCTAssertEqual(try body(remote.fader(controlID: "fader", phase: .change, value: 1.4, t: 1))?.event,
                       .fader(phase: .change, value: 1))
        XCTAssertEqual(remote.fader(controlID: "fader", phase: .change, value: .nan, t: 1), [])
        XCTAssertEqual(try body(remote.rotary(controlID: "knob", delta: -500, t: 1))?.event, .rotary(delta: -100))
        XCTAssertEqual(remote.rotary(controlID: "knob", delta: 0, t: 1), [])
    }
}
