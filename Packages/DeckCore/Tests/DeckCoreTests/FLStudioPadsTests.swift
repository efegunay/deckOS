import XCTest
@testable import DeckCore

/// The Pads area of the FL Studio page (FLStudioPads.swift, protocol.md 6.1 and 7.5, security.md 5.13 and K7).
final class FLStudioPadsTests: XCTestCase {
    let app = AppInfo(name: "DeckHost", version: "0.1.0", build: "1")
    let grid = Grid(columns: 5, rows: 3)

    private func core() throws -> HostCore {
        let base = HostConfig(pages: [PageConfig(pageID: "home", title: "Home", controls: [
            ControlConfig(controlID: "k", kind: .key, col: 0, row: 0, title: "k",
                          action: .midi(.note(channel: 1, note: 60, velocity: 100)))])])
        return HostCore(hostID: DeckCrypto.newHostID(), registry: DeviceRegistry(),
                        config: try base.applying(.addTemplate(.flStudioMixer), grid: grid),
                        grid: grid, app: app, supportedActions: HostCore.outputActions)
    }

    private static func hex(_ text: String) -> [UInt8] {
        Array(text.utf8.map { String(format: "%02x", $0) }.joined().utf8)
    }

    private static func sysEx(_ data: [UInt8]) -> [UInt32] {
        FLStudioMixerTests.ump([0xF0] + FLStudioFeedback.sysExHeader + data + [0xF7])
    }

    static func rack(_ names: [String]) -> [UInt32] {
        sysEx([15, 0, 127, UInt8(names.count)]) + names.enumerated().flatMap { i, name in
            sysEx([16, 0, UInt8(i), UInt8(i), 60] + Array("ff8000".utf8) + hex(name))
        }
    }

    private func pads(_ core: HostCore, _ view: DynamicView = DynamicView()) -> [String: ControlState] {
        core.controlStates(view: view).filter { $0.key.hasPrefix("deckos.flStudio.pad") }
            .reduce(into: [:]) { $0[String($1.key.dropFirst("deckos.flStudio.".count))] = $1.value }
    }

    func testReportsBecomeThePads() throws {
        let core = try core()
        XCTAssertEqual(pads(core)["pad.0"]?.hidden, true, "nothing until FL Studio reports")
        XCTAssertTrue(core.receiveFLStudio(Self.rack(["Kick", "Snare", ""]), now: 1))
        var s = pads(core)
        XCTAssertEqual(s["pad.0"], ControlState(title: "Kick", enabled: true, subtitle: "1", color: 0xFF8000))
        XCTAssertEqual(s["pad.1"]?.title, "Snare")
        XCTAssertEqual(s["pad.2"]?.title, "Pad 3", "a channel without a name")
        XCTAssertEqual(s["pad.3"]?.hidden, true)
        XCTAssertEqual(s["padBank.0"]?.hidden, true, "one bank: no bank keys")

        // The selected channel is an FPC: its pads replace the rack's.
        let fpc = Self.sysEx([15, 1, 5, 32]) + Self.sysEx([16, 1, 0, 5, 37] + Array("4591a1".utf8))
            + Self.sysEx([16, 1, 17, 5, 61] + Array("9fa3a6".utf8))
        XCTAssertTrue(core.receiveFLStudio(fpc, now: 2))
        s = pads(core)
        XCTAssertEqual(s["pad.0"], ControlState(title: "Pad 1", enabled: true, subtitle: "C#3", color: 0x4591A1))
        XCTAssertEqual(s["pad.1"]?.hidden, true, "the rack's pads are gone")
        XCTAssertEqual(s["padBank.1"], ControlState(title: "B", enabled: true, subtitle: "FPC"))
        var view = DynamicView()
        view.flStudioPadBank = 1
        XCTAssertEqual(pads(core, view)["pad.1"]?.title, "Pad 18")
        XCTAssertEqual(pads(core, view)["padBank.1"]?.active, true)

        // A rack pad report while FPC pads are shown, and malformed reports, change nothing.
        for bad in [Self.sysEx([16, 0, 1, 1, 60] + Array("000000".utf8)), Self.sysEx([15, 0, 3, 4]),
                    Self.sysEx([15, 1, 127, 4]), Self.sysEx([15, 0, 127, 65]), Self.sysEx([16, 1, 64, 5, 60] + Array("000000".utf8)),
                    Self.sysEx([16, 1, 1, 5, 60] + Array("00".utf8))] {
            XCTAssertFalse(core.receiveFLStudio(bad, now: 2.5))
        }
        XCTAssertFalse(core.expireFLStudio(now: 3))
        XCTAssertTrue(core.expireFLStudio(now: 2.5 + FLStudioState.timeout))
        XCTAssertEqual(pads(core)["pad.0"]?.hidden, true, "FL Studio gone: no pads")
    }

    /// The frequent FL Studio update path shows the same pads as a full snapshot (Codex P1 on #144).
    func testFrequentUpdatesShowThePads() throws {
        let core = try core()
        XCTAssertTrue(core.receiveFLStudio(Self.rack(["Kick"] + Array(repeating: "", count: 16)), now: 1))
        var view = DynamicView()
        view.flStudioPadBank = 1
        let frequent = core.flStudioStates(view: view)
        let full = core.controlStates(view: view)
        for id in ["pad.0", "pad.1", "padBank.0", "padBank.1"] {
            let key = "deckos.flStudio." + id
            XCTAssertNotNil(frequent[key], id)
            XCTAssertEqual(frequent[key], full[key], id)
        }
        XCTAssertEqual(frequent["deckos.flStudio.padBank.1"]?.active, true)
        XCTAssertEqual(frequent["deckos.flStudio.pad.0"]?.title, "Pad 17")
    }

    func testVelocity() {
        XCTAssertEqual(FLStudioPads.velocity(nil), 100)
        XCTAssertEqual(FLStudioPads.velocity(0), 1, "never a note off")
        XCTAssertEqual(FLStudioPads.velocity(1), 127)
        XCTAssertEqual(FLStudioPads.velocity(0.5), 64)
        XCTAssertEqual(FLStudioPads.velocity(.nan), 100)
    }

    func testVelocityOnlyOnKeyDown() throws {
        let down = try WireCoding.encode(Envelope(id: 1, .input(InputBody(layoutRevision: 1, controlID: "x",
                                                                           event: .key(.down), t: 1, velocity: 0.5))))
        guard case .input(let body) = try WireCoding.decode(down).message else { return XCTFail("not input") }
        XCTAssertEqual(body.velocity, 0.5)
        let up = String(decoding: down, as: UTF8.self).replacingOccurrences(of: "\"down\"", with: "\"up\"")
        XCTAssertThrowsError(try WireCoding.decode(Data(up.utf8)), "velocity on up")
        for bad in [-0.1, 1.5, .infinity] {
            let body = InputBody(layoutRevision: 1, controlID: "x", event: .key(.down), t: 1, velocity: bad)
            XCTAssertThrowsError(try body.validate(currentLayoutRevision: 1, controlKinds: ["x": .key]))
        }
    }

    // MARK: Holding pads (K7)

    private func connected(_ core: HostCore) -> HostConnection {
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

    private func press(_ host: HostConnection, _ core: HostCore, _ id: String, _ event: KeyEvent,
                       velocity: Double? = nil, msg: Int) -> [[UInt8]]? {
        let data = try! WireCoding.encode(Envelope(id: msg, .input(InputBody(
            layoutRevision: core.layoutRevision, controlID: id, event: .key(event), t: 1, velocity: velocity))))
        var sent: [[UInt8]]?
        for case .runDynamic(.output(let messages), _) in host.receive(data, now: 1) {
            sent = (sent ?? []) + messages.compactMap { if case .midi(let b) = $0 { return b } else { return nil } }
        }
        return sent
    }

    func testPadSoundsUntilUpAndEndsWithTheConnection() throws {
        let core = try core()
        XCTAssertTrue(core.receiveFLStudio(Self.rack(["Kick", "Snare"]), now: 1))
        let host = connected(core)
        let kick = DynamicSlot.flStudioPad(.pad(0)).controlID
        let snare = DynamicSlot.flStudioPad(.pad(1)).controlID

        XCTAssertEqual(press(host, core, kick, .down, velocity: 1, msg: 10), [[0xB9, 118, 0], [0x99, 60, 127]])
        XCTAssertNil(press(host, core, kick, .down, velocity: 1, msg: 11), "already sounding")
        XCTAssertEqual(press(host, core, snare, .down, msg: 12), [[0xB9, 118, 1], [0x99, 60, 100]], "fixed velocity")
        XCTAssertEqual(press(host, core, kick, .up, msg: 13), [[0xB9, 118, 0], [0x89, 60, 0]])
        XCTAssertNil(press(host, core, kick, .up, msg: 14), "ended once")

        // The rack changes under a held pad: its note still ends on the channel it started on.
        XCTAssertTrue(core.receiveFLStudio(Self.sysEx([15, 1, 7, 16]) + Self.sysEx([16, 1, 1, 7, 38] + Array("000000".utf8)),
                                           now: 2))
        XCTAssertEqual(press(host, core, snare, .cancel, msg: 15), [[0xB9, 118, 1], [0x89, 60, 0]])

        // A velocity on anything but a pad is refused, and nothing runs.
        XCTAssertNil(press(host, core, DynamicSlot.flStudioPad(.bank(0)).controlID, .down, velocity: 0.5, msg: 16))
        XCTAssertNil(press(host, core, "k", .down, velocity: 0.5, msg: 17))
        XCTAssertFalse(host.isPressing("k"))
        let both = try WireCoding.encode(Envelope(id: 30, .input(InputBody(
            layoutRevision: core.layoutRevision, controlID: kick, event: .key(.down), t: 1, part: .next, velocity: 1))))
        XCTAssertFalse(host.receive(both, now: 1).contains { if case .runDynamic = $0 { return true } else { return false } },
                       "a velocity with a card button")
        XCTAssertNil(press(host, core, kick, .up, msg: 31), "never started")

        // Held when the connection ends: DeckHost sends the note-off then.
        XCTAssertEqual(press(host, core, snare, .down, velocity: 0, msg: 18), [[0xB9, 118, 7], [0x99, 38, 1]])
        XCTAssertEqual(core.takeFLPadOutput(), [])
        _ = host.transportClosed()
        XCTAssertEqual(core.takeFLPadOutput(), [.midi([0xB9, 118, 7]), .midi([0x89, 38, 0])])
        XCTAssertEqual(core.takeFLPadOutput(), [], "once")
    }

    /// Two remotes hold the same pad: only the last one to let go ends the note (K7, Codex P2 on #144).
    func testPadHeldOnTwoConnectionsEndsWithTheLast() throws {
        let core = try core()
        XCTAssertTrue(core.receiveFLStudio(Self.rack(["Kick"]), now: 1))
        let one = connected(core)
        let two = connected(core)
        let kick = DynamicSlot.flStudioPad(.pad(0)).controlID
        XCTAssertEqual(press(one, core, kick, .down, msg: 10), [[0xB9, 118, 0], [0x99, 60, 100]])
        XCTAssertEqual(press(two, core, kick, .down, msg: 10), [[0xB9, 118, 0], [0x99, 60, 100]])
        XCTAssertNil(press(one, core, kick, .up, msg: 11), "the other remote still holds it")
        _ = one.transportClosed()
        XCTAssertEqual(core.takeFLPadOutput(), [])
        XCTAssertEqual(press(two, core, kick, .up, msg: 11), [[0xB9, 118, 0], [0x89, 60, 0]])

        // The same through closed connections.
        let three = connected(core)
        XCTAssertNotNil(press(two, core, kick, .down, msg: 12))
        XCTAssertNotNil(press(three, core, kick, .down, msg: 10))
        _ = two.transportClosed()
        XCTAssertEqual(core.takeFLPadOutput(), [])
        _ = three.transportClosed()
        XCTAssertEqual(core.takeFLPadOutput(), [.midi([0xB9, 118, 0]), .midi([0x89, 60, 0])])
        XCTAssertTrue(core.flPadHolders.isEmpty)
    }

    func testBankKeyShowsAnotherBank() throws {
        let core = try core()
        XCTAssertTrue(core.receiveFLStudio(Self.rack((1...20).map { "Ch \($0)" }), now: 1))
        let host = connected(core)
        XCTAssertNil(press(host, core, DynamicSlot.flStudioPad(.bank(1)).controlID, .down, msg: 10))
        XCTAssertEqual(press(host, core, DynamicSlot.flStudioPad(.pad(0)).controlID, .down, msg: 11),
                       [[0xB9, 118, 16], [0x99, 60, 100]])
    }

    func testPadsAreOnTheFLPageAndNotTap() throws {
        let layout = try core().config.layout(grid: grid)
        let controls = layout.pages.flatMap(\.controls)
        for slot in FLPadSlot.all {
            let control = try XCTUnwrap(controls.first { $0.controlID == DynamicSlot.flStudioPad(slot).controlID })
            if case .pad = slot { XCTAssertNil(control.tap, "a pad sounds on touch down") }
        }
        XCTAssertEqual(Set(FLPadSlot.all.map(\.id)).count, FLPadSlot.all.count)
    }

    func testScriptPlaysPadsOnTheirOwnChannel() {
        let script = FLStudioMixer.script
        XCTAssertTrue(script.contains("PAD_CHANNEL = 9"))
        XCTAssertTrue(script.contains("PAD_TARGET_CC = 118"))
        XCTAssertTrue(script.contains("PAD_LEASE_CC = 117"))
        XCTAssertTrue(script.contains("def OnDeInit():"), "notes from deckOS end with the script")
        XCTAssertEqual(FLStudioPads.leaseMessages, [.midi([0xB9, 117, 127])])
        XCTAssertTrue(script.contains("channels.midiNoteOn(channel, event.data1, velocity)"))
        XCTAssertFalse(FLStudioSwitch.allCases.contains { $0.channel == FLStudioPads.channel })
        XCTAssertNotEqual(FLStudioPlugin.channel, FLStudioPads.channel)
    }
}
