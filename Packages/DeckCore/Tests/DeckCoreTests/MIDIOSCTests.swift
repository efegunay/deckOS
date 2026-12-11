import XCTest
@testable import DeckCore

/// MIDI and OSC output (security.md 5.13, config.md "MIDI", "OSC").
final class MIDIOSCTests: XCTestCase {
    let app = AppInfo(name: "DeckHost", version: "0.1.0", build: "1")
    let grid = Grid(columns: 5, rows: 3)

    func decode(_ action: String, kind: String = "key", confirm: Bool = false) throws -> HostConfig {
        try HostConfig.decode(Data("""
        {"schemaVersion":1,"pages":[{"pageID":"p","title":"P","controls":[
          {"controlID":"a","kind":"\(kind)","col":0,"row":0,"confirmOnMac":\(confirm),"action":\(action)}]}]}
        """.utf8))
    }

    func isValid(_ action: String, kind: String = "key", confirm: Bool = false) -> Bool {
        guard let c = try? decode(action, kind: kind, confirm: confirm) else { return false }
        return (try? c.validate(grid: grid)) != nil
    }

    // MARK: Config (K3)

    func testConfigDecodesAndRoundTrips() throws {
        let json = """
        {"schemaVersion":1,"pages":[{"pageID":"p","title":"P","controls":[
          {"controlID":"n","kind":"key","col":0,"row":0,"action":{"type":"midi.note","channel":1,"note":60}},
          {"controlID":"c","kind":"fader","col":4,"row":0,"rowSpan":3,
           "action":{"type":"midi.cc","channel":2,"controller":74}},
          {"controlID":"t","kind":"key","col":1,"row":0,
           "action":{"type":"midi.cc","channel":1,"controller":64,"toggle":true}},
          {"controlID":"g","kind":"key","col":2,"row":0,"action":{"type":"midi.program","channel":16,"program":5}},
          {"controlID":"o","kind":"key","col":0,"row":1,"action":{"type":"osc.send","host":"192.168.1.20",
           "port":8000,"address":"/cue/1/go","args":[1,0.5,"go",true]}},
          {"controlID":"r","kind":"rotary","col":1,"row":1,"action":{"type":"osc.send","host":"::1",
           "port":9000,"address":"/master","min":-1,"max":1,"step":0.1}}]}]}
        """
        let config = try HostConfig.decode(Data(json.utf8))
        XCTAssertNoThrow(try config.validate(grid: grid))
        XCTAssertEqual(config.control(id: "n")?.action, .midi(.note(channel: 1, note: 60, velocity: 100)))
        XCTAssertEqual(config.control(id: "o")?.action,
                       .osc(OSCAction(host: "192.168.1.20", port: 8000, address: "/cue/1/go",
                                      args: [.int(1), .float(0.5), .string("go"), .bool(true)])))
        XCTAssertEqual(try HostConfig.decode(config.encoded()), config)
        XCTAssertFalse(Action.midi(.note(channel: 1, note: 60, velocity: 100)).runsOnce, "a held note")
    }

    func testBadFieldsAreRefused() {
        XCTAssertTrue(isValid(#"{"type":"midi.note","channel":16,"note":127,"velocity":1}"#))
        XCTAssertFalse(isValid(#"{"type":"midi.note","channel":0,"note":60}"#))
        XCTAssertFalse(isValid(#"{"type":"midi.note","channel":17,"note":60}"#))
        XCTAssertFalse(isValid(#"{"type":"midi.note","channel":1,"note":128}"#))
        XCTAssertFalse(isValid(#"{"type":"midi.note","channel":1,"note":60,"velocity":0}"#))
        XCTAssertFalse(isValid(#"{"type":"midi.cc","channel":1,"controller":128}"#))
        XCTAssertFalse(isValid(#"{"type":"midi.cc","channel":1,"controller":1,"value":200}"#))
        XCTAssertFalse(isValid(#"{"type":"midi.cc","channel":1,"controller":1,"step":0}"#))
        XCTAssertFalse(isValid(#"{"type":"midi.program","channel":1,"program":-1}"#))
        // A note is a key only, and cannot wait for "Run" on the Mac (K7).
        XCTAssertFalse(isValid(#"{"type":"midi.note","channel":1,"note":60}"#, kind: "fader"))
        XCTAssertFalse(isValid(#"{"type":"midi.note","channel":1,"note":60}"#, confirm: true))
        XCTAssertTrue(isValid(#"{"type":"midi.program","channel":1,"program":1}"#, confirm: true))
        XCTAssertTrue(isValid(#"{"type":"midi.cc","channel":1,"controller":7}"#, kind: "rotary"))

        func osc(_ host: String, port: Int = 8000, address: String = "/a", extra: String = "") -> Bool {
            isValid(#"{"type":"osc.send","host":"\#(host)","port":\#(port),"address":"\#(address)"\#(extra)}"#)
        }
        for ok in ["127.0.0.1", "10.1.2.3", "172.16.0.1", "172.31.255.255", "192.168.1.20", "169.254.3.4",
                   "::1", "fd12:3456::1", "::ffff:192.168.1.5"] {
            XCTAssertTrue(osc(ok), ok)
        }
        // Internet, VPN, names and zones are refused (security.md 5.13).
        for bad in ["8.8.8.8", "172.32.0.1", "100.64.0.1", "100.100.100.100", "fd7a:115c:a1e0::1", "2001:db8::1",
                    "::ffff:8.8.8.8", "localhost", "mixer.local", "fe80::1%en0", "fd12::1%en0", "", "0.0.0.0",
                    "255.255.255.255"] {
            XCTAssertFalse(osc(bad), bad)
        }
        XCTAssertFalse(osc("127.0.0.1", port: 1023))
        XCTAssertFalse(osc("127.0.0.1", port: 65536))
        for address in ["a", "/", "/a b", "/a*", "/a?", "/{a}", "/a#", "/a,b", "/ç", "/" + String(repeating: "a", count: 128)] {
            XCTAssertFalse(osc("127.0.0.1", address: address), address)
        }
        XCTAssertTrue(osc("127.0.0.1", address: "/" + String(repeating: "a", count: 127)))
        XCTAssertFalse(osc("127.0.0.1", extra: #","args":["a\u0000b"]"#))
        XCTAssertFalse(osc("127.0.0.1", extra: #","args":["\#(String(repeating: "x", count: 129))"]"#))
        XCTAssertFalse(osc("127.0.0.1", extra: #","args":[1,2,3,4,5,6,7,8,9]"#))
        XCTAssertFalse(osc("127.0.0.1", extra: #","min":1,"max":1"#))
        XCTAssertFalse(osc("127.0.0.1", extra: #","args":[{"x":1}]"#))
        // 8 long strings and a long address would pass 1 KiB.
        let long = String(repeating: "x", count: 128)
        XCTAssertFalse(osc("127.0.0.1", address: "/" + String(repeating: "a", count: 127),
                           extra: #","args":[\#(Array(repeating: "\"\(long)\"", count: 8).joined(separator: ","))]"#))
    }

    // MARK: Encoding

    func testOSCMessageBytes() {
        // "/a" + NUL pad, ",ifsT" + pad, int 1, float 0.5, "go" + pad.
        let data = OSC.message(address: "/a", args: [.int(1), .float(0.5), .string("go"), .bool(true)])
        let expected: [UInt8] = [0x2f, 0x61, 0, 0, 0x2c, 0x69, 0x66, 0x73, 0x54, 0, 0, 0,
                                 0, 0, 0, 1, 0x3f, 0, 0, 0, 0x67, 0x6f, 0, 0]
        XCTAssertEqual(data.map(Array.init), expected)
        // No arguments: "," alone, padded.
        XCTAssertEqual(OSC.message(address: "/abc", args: []).map(Array.init),
                       [0x2f, 0x61, 0x62, 0x63, 0, 0, 0, 0, 0x2c, 0, 0, 0])
    }

    func testMIDIMessages() {
        var s = OutputState()
        let note = Action.midi(.note(channel: 2, note: 60, velocity: 90))
        XCTAssertEqual(s.messages(for: note, controlID: "n", event: .key(.down)), [.midi([0x91, 60, 90])])
        XCTAssertTrue(s.display(for: note, controlID: "n").active)
        XCTAssertEqual(s.messages(for: note, controlID: "n", event: .key(.up)), [.midi([0x81, 60, 0])])
        XCTAssertEqual(s.messages(for: note, controlID: "n", event: .key(.up)), [], "only once")
        XCTAssertFalse(s.display(for: note, controlID: "n").active)

        let program = Action.midi(.program(channel: 16, program: 5))
        XCTAssertEqual(s.messages(for: program, controlID: "g", event: .key(.down)), [.midi([0xCF, 5])])
        XCTAssertEqual(s.messages(for: program, controlID: "g", event: .key(.up)), [])

        let fader = Action.midi(.cc(channel: 1, controller: 74, value: nil, toggle: false, step: nil))
        XCTAssertEqual(s.messages(for: fader, controlID: "f", event: .fader(phase: .change, value: 0.5)),
                       [.midi([0xB0, 74, 64])])
        // Out-of-range and non-finite numbers are clamped (K3).
        XCTAssertEqual(s.messages(for: fader, controlID: "f", event: .fader(phase: .change, value: 7)),
                       [.midi([0xB0, 74, 127])])
        XCTAssertEqual(s.messages(for: fader, controlID: "f", event: .fader(phase: .end, value: .nan)),
                       [.midi([0xB0, 74, 0])])
        XCTAssertEqual(s.display(for: fader, controlID: "f").value, 0)
        XCTAssertEqual(s.messages(for: fader, controlID: "f", event: .rotary(delta: 3)), [.midi([0xB0, 74, 3])])
        XCTAssertEqual(s.messages(for: fader, controlID: "f", event: .rotary(delta: -10)), [.midi([0xB0, 74, 0])])
        XCTAssertEqual(s.messages(for: fader, controlID: "f", event: .key(.down)), [], "no value, toggle or step")

        let toggle = Action.midi(.cc(channel: 1, controller: 64, value: nil, toggle: true, step: nil))
        XCTAssertEqual(s.messages(for: toggle, controlID: "t", event: .key(.down)), [.midi([0xB0, 64, 127])])
        XCTAssertTrue(s.display(for: toggle, controlID: "t").active)
        XCTAssertEqual(s.messages(for: toggle, controlID: "t", event: .key(.down)), [.midi([0xB0, 64, 0])])
        XCTAssertFalse(s.display(for: toggle, controlID: "t").active)

        let stepKey = Action.midi(.cc(channel: 1, controller: 1, value: nil, toggle: false, step: 0.1))
        XCTAssertEqual(s.messages(for: stepKey, controlID: "s", event: .key(.down)), [.midi([0xB0, 1, 13])])
        let fixed = Action.midi(.cc(channel: 1, controller: 1, value: 100, toggle: false, step: nil))
        XCTAssertEqual(s.messages(for: fixed, controlID: "x", event: .key(.down)), [.midi([0xB0, 1, 100])])
    }

    func testOSCInputs() {
        var s = OutputState()
        let key = Action.osc(OSCAction(host: "127.0.0.1", port: 8000, address: "/go", args: [.int(1)], toggle: true))
        XCTAssertEqual(s.messages(for: key, controlID: "k", event: .key(.down)),
                       [.osc(host: "127.0.0.1", port: 8000,
                             packet: OSC.message(address: "/go", args: [.int(1), .bool(true)])!)])
        XCTAssertTrue(s.display(for: key, controlID: "k").active)
        XCTAssertEqual(s.messages(for: key, controlID: "k", event: .key(.down)),
                       [.osc(host: "127.0.0.1", port: 8000,
                             packet: OSC.message(address: "/go", args: [.int(1), .bool(false)])!)])
        XCTAssertEqual(s.messages(for: key, controlID: "k", event: .key(.up)), [])

        let range = Action.osc(OSCAction(host: "::1", port: 9000, address: "/m", min: -1, max: 1, step: 0.25))
        XCTAssertEqual(s.messages(for: range, controlID: "r", event: .fader(phase: .change, value: 0.75)),
                       [.osc(host: "::1", port: 9000, packet: OSC.message(address: "/m", args: [.float(0.5)])!)])
        XCTAssertEqual(s.messages(for: range, controlID: "r", event: .rotary(delta: 1)),
                       [.osc(host: "::1", port: 9000, packet: OSC.message(address: "/m", args: [.float(1)])!)])
        XCTAssertEqual(s.display(for: range, controlID: "r").value, 1)
        XCTAssertEqual(s.messages(for: range, controlID: "r", event: .rotary(delta: -8)),
                       [.osc(host: "::1", port: 9000, packet: OSC.message(address: "/m", args: [.float(-1)])!)])
    }

    func testPruneEndsNotesOfRemovedControls() {
        var s = OutputState()
        _ = s.messages(for: .midi(.note(channel: 1, note: 60, velocity: 100)), controlID: "gone", event: .key(.down))
        _ = s.messages(for: .midi(.note(channel: 1, note: 62, velocity: 100)), controlID: "kept", event: .key(.down))
        XCTAssertEqual(s.prune(keep: ["kept"]), [.midi([0x80, 60, 0])])
        XCTAssertEqual(s.release(controlID: "kept"), [.midi([0x80, 62, 0])])
    }

    // MARK: Session: held notes end on up, cancel, close and change (K7)

    func config(_ action: Action) -> HostConfig {
        HostConfig(pages: [PageConfig(pageID: "p1", title: "Main", controls: [
            ControlConfig(controlID: "n", kind: .key, col: 0, row: 0, title: "n", action: action),
        ])])
    }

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

    func key(_ e: KeyEvent, msg: Int, rev: Int = 1) -> Data {
        try! WireCoding.encode(Envelope(id: msg, .input(InputBody(layoutRevision: rev, controlID: "n",
                                                                  event: .key(e), t: 1))))
    }

    func makeCore(_ action: Action) -> HostCore {
        HostCore(hostID: DeckCrypto.newHostID(), registry: DeviceRegistry(), config: config(action), grid: grid,
                 app: app, supportedActions: HostCore.outputActions)
    }

    func testNoteKeyReleasesOnUpAndCancel() {
        let core = makeCore(.midi(.note(channel: 1, note: 60, velocity: 100)))
        let host = connected(core)
        XCTAssertEqual(host.receive(key(.down, msg: 10), now: 1), [.runAction(controlID: "n", inputID: 10)])
        XCTAssertEqual(host.receive(key(.up, msg: 11), now: 1), [.releaseAction(controlID: "n")])
        XCTAssertEqual(host.receive(key(.up, msg: 12), now: 1), [], "not pressed any more")
        XCTAssertEqual(host.receive(key(.down, msg: 13), now: 2), [.runAction(controlID: "n", inputID: 13)])
        XCTAssertEqual(host.receive(key(.cancel, msg: 14), now: 2), [.releaseAction(controlID: "n")])
        XCTAssertEqual(host.receive(key(.down, msg: 15), now: 3), [.runAction(controlID: "n", inputID: 15)])
        XCTAssertEqual(host.transportClosed(), ["n"], "DeckHost ends the note of a closed connection")
    }

    func testOtherKeysDoNotRelease() {
        let core = makeCore(.midi(.program(channel: 1, program: 1)))
        let host = connected(core)
        XCTAssertEqual(host.receive(key(.down, msg: 10), now: 1), [.runAction(controlID: "n", inputID: 10)])
        XCTAssertEqual(host.receive(key(.up, msg: 11), now: 1), [])
    }

    func testChangedHeldNoteIsReleased() {
        let before = config(.midi(.note(channel: 1, note: 60, velocity: 100)))
        let core = makeCore(.midi(.note(channel: 1, note: 60, velocity: 100)))
        let host = connected(core)
        XCTAssertEqual(host.receive(key(.down, msg: 10), now: 1), [.runAction(controlID: "n", inputID: 10)])
        XCTAssertEqual(core.outputMessages(controlID: "n", event: .key(.down)), [.midi([0x90, 60, 100])])
        core.replaceConfig(config(.midi(.note(channel: 1, note: 64, velocity: 100))))
        let out = host.hostChanged(previous: before)
        XCTAssertEqual(out.first, .releaseAction(controlID: "n"))
        // The old note ends, not the new one.
        XCTAssertEqual(core.releaseOutput(controlID: "n"), [.midi([0x80, 60, 0])])
    }

    func testStateShowsValueAndToggle() {
        let core = makeCore(.midi(.cc(channel: 1, controller: 64, value: nil, toggle: true, step: nil)))
        XCTAssertNil(core.snapshot().states["n"]?.active)
        _ = core.outputMessages(controlID: "n", event: .key(.down))
        XCTAssertEqual(core.snapshot().states["n"]?.active, true)
        XCTAssertEqual(core.snapshot().states["n"]?.value, 1)
    }
}

/// Review follow-ups: removed controls, changed actions, toggles on keys only.
final class MIDIOSCFollowUpTests: XCTestCase {
    let grid = Grid(columns: 5, rows: 3)

    func testChangedActionStartsFromNothing() {
        var s = OutputState()
        let cc = Action.midi(.cc(channel: 1, controller: 7, value: nil, toggle: false, step: nil))
        _ = s.messages(for: cc, controlID: "r", event: .rotary(delta: 50))
        XCTAssertEqual(s.display(for: cc, controlID: "r").value, 50.0 / 127)
        let other = Action.midi(.cc(channel: 1, controller: 8, value: nil, toggle: false, step: nil))
        XCTAssertNil(s.display(for: other, controlID: "r").value)
        XCTAssertEqual(s.messages(for: other, controlID: "r", event: .rotary(delta: 1)), [.midi([0xB0, 8, 1])])
    }

    func testToggleOnlyOnKeys() throws {
        func valid(_ kind: String, _ action: String) -> Bool {
            let c = try? HostConfig.decode(Data("""
            {"schemaVersion":1,"pages":[{"pageID":"p","title":"P","controls":[
              {"controlID":"a","kind":"\(kind)","col":0,"row":0,"action":\(action)}]}]}
            """.utf8))
            return c.map { (try? $0.validate(grid: grid)) != nil } ?? false
        }
        let osc = #"{"type":"osc.send","host":"127.0.0.1","port":8000,"address":"/a","toggle":true}"#
        let cc = #"{"type":"midi.cc","channel":1,"controller":64,"toggle":true}"#
        XCTAssertTrue(valid("key", osc))
        XCTAssertTrue(valid("key", cc))
        XCTAssertFalse(valid("fader", osc))
        XCTAssertFalse(valid("rotary", cc))
    }
}

extension MIDIOSCTests {
    func testRemovedHeldNoteIsReleased() {
        let before = HostConfig(pages: [PageConfig(pageID: "p1", title: "Main", controls: [
            ControlConfig(controlID: "n", kind: .key, col: 0, row: 0, title: "n",
                          action: .midi(.note(channel: 1, note: 60, velocity: 100))),
            ControlConfig(controlID: "x", kind: .key, col: 1, row: 0, title: "x",
                          action: .midi(.program(channel: 1, program: 1))),
        ])])
        let core = HostCore(hostID: DeckCrypto.newHostID(), registry: DeviceRegistry(), config: before, grid: grid,
                            app: app, supportedActions: HostCore.outputActions)
        let host = connected(core)
        let down = try! WireCoding.encode(Envelope(id: 10, .input(InputBody(layoutRevision: 1, controlID: "n",
                                                                            event: .key(.down), t: 1))))
        XCTAssertEqual(host.receive(down, now: 1), [.runAction(controlID: "n", inputID: 10)])
        _ = core.outputMessages(controlID: "n", event: .key(.down))
        var after = before
        after.pages[0].controls.remove(at: 0)
        core.replaceConfig(after)
        XCTAssertEqual(core.pruneOutputs(), [.midi([0x80, 60, 0])])
        XCTAssertEqual(host.hostChanged(previous: before).first, .releaseAction(controlID: "n"))
    }
}
