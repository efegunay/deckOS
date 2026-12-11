import XCTest
@testable import DeckCore

/// Every way the host closes a connection releases its held keys, once (K7, security.md 5.13;
/// Codex finding B3).
final class HostCloseReleaseTests: XCTestCase {
    let app = AppInfo(name: "DeckHost", version: "0.1.0", build: "1")
    let grid = Grid(columns: 5, rows: 3)
    let note = Action.midi(.note(channel: 1, note: 60, velocity: 100))

    func makeCore() -> HostCore {
        let config = HostConfig(pages: [PageConfig(pageID: "p1", title: "Main", controls: [
            ControlConfig(controlID: "n", kind: .key, col: 0, row: 0, title: "n", action: note),
            ControlConfig(controlID: "m", kind: .key, col: 1, row: 0, title: "m",
                          action: .midi(.note(channel: 1, note: 62, velocity: 100))),
            ControlConfig(controlID: "f", kind: .fader, col: 4, row: 0, title: "f",
                          action: .midi(.cc(channel: 1, controller: 7, value: nil, toggle: false, step: nil))),
        ])])
        return HostCore(hostID: DeckCrypto.newHostID(), registry: DeviceRegistry(), config: config, grid: grid,
                        app: app, supportedActions: HostCore.outputActions)
    }

    func connected(_ core: HostCore, signer: SoftwareDeviceSigner = SoftwareDeviceSigner()) -> HostConnection {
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

    func input(_ id: String, _ event: InputEvent, msg: Int) -> Data {
        try! WireCoding.encode(Envelope(id: msg, .input(InputBody(layoutRevision: 1, controlID: id,
                                                                  event: event, t: 1))))
    }

    /// What DeckHost does with the outputs: run the note, release it, and on `.close` call
    /// `transportClosed()` (ConnectionDriver.finish). Returns the MIDI bytes sent.
    func drive(_ outs: [HostOutput], _ host: HostConnection, _ core: HostCore) -> [[UInt8]] {
        var sent: [[UInt8]] = []
        func release(_ id: String) {
            for case .midi(let b) in core.releaseOutput(controlID: id) { sent.append(b) }
        }
        for o in outs {
            switch o {
            case .runAction(let id, _):
                for case .midi(let b) in core.outputMessages(controlID: id, event: .key(.down)) { sent.append(b) }
            case .releaseAction(let id): release(id)
            case .close: for id in host.transportClosed() { release(id) }
            default: break
            }
        }
        return sent
    }

    func holdBoth(_ host: HostConnection, _ core: HostCore) {
        XCTAssertEqual(drive(host.receive(input("n", .key(.down), msg: 10), now: 1), host, core), [[0x90, 60, 100]])
        XCTAssertEqual(drive(host.receive(input("m", .key(.down), msg: 11), now: 1), host, core), [[0x90, 62, 100]])
        _ = host.receive(input("f", .fader(phase: .begin, value: 0.5), msg: 12), now: 1)
        XCTAssertEqual(core.outputs.notes.count, 2)
    }

    func assertClosedAndQuiet(_ host: HostConnection, _ core: HostCore, file: StaticString = #filePath,
                              line: UInt = #line) {
        XCTAssertEqual(core.outputs.notes.count, 0, "every note ended", file: file, line: line)
        XCTAssertFalse(host.isPressing("n"), file: file, line: line)
        // Closing again, a late frame or the transport drop do nothing more.
        XCTAssertEqual(host.tick(now: 1_000), [], file: file, line: line)
        XCTAssertEqual(host.receive(input("n", .key(.up), msg: 99), now: 1_000), [], file: file, line: line)
        XCTAssertEqual(host.deviceRemoved(host.deviceID ?? ""), [], file: file, line: line)
        XCTAssertEqual(host.transportClosed(), [], file: file, line: line)
    }

    func testHeartbeatTimeoutEndsHeldNotes() {
        let core = makeCore()
        let host = connected(core)
        holdBoth(host, core)
        let outs = host.tick(now: 1 + Limits.deadAfterSilenceSeconds)
        XCTAssertEqual(outs.last, .close)
        XCTAssertEqual(drive(outs, host, core).sorted { $0[1] < $1[1] }, [[0x80, 60, 0], [0x80, 62, 0]])
        assertClosedAndQuiet(host, core)
    }

    func testDeviceRemovedEndsHeldNotes() {
        let core = makeCore()
        let host = connected(core)
        holdBoth(host, core)
        let outs = host.deviceRemoved(host.deviceID!)
        XCTAssertEqual(drive(outs, host, core).count, 2)
        assertClosedAndQuiet(host, core)
    }

    func testOversizedFrameEndsHeldNotes() {
        let core = makeCore()
        let host = connected(core)
        holdBoth(host, core)
        let outs = host.receive(Data(count: Limits.frameBytesAfterAuth + 1), now: 2)
        XCTAssertEqual(outs.last, .close)
        XCTAssertEqual(drive(outs, host, core).count, 2, "one note-off each, not two")
        assertClosedAndQuiet(host, core)
    }

    func testTransportDropStillEndsHeldNotes() {
        let core = makeCore()
        let host = connected(core)
        holdBoth(host, core)
        XCTAssertEqual(drive([.close], host, core).count, 2)
        assertClosedAndQuiet(host, core)
    }

    func testReconnectStartsWithNothingHeld() {
        let core = makeCore()
        let signer = SoftwareDeviceSigner()
        let host = connected(core, signer: signer)
        holdBoth(host, core)
        _ = drive(host.tick(now: 1 + Limits.deadAfterSilenceSeconds), host, core)
        let again = connected(core, signer: signer)
        XCTAssertFalse(again.isPressing("n"))
        XCTAssertEqual(core.outputs.notes.count, 0)
        // An `up` for the old press does nothing; a new down starts a new note.
        XCTAssertEqual(again.receive(input("n", .key(.up), msg: 20), now: 2), [])
        XCTAssertEqual(drive(again.receive(input("n", .key(.down), msg: 21), now: 2), again, core), [[0x90, 60, 100]])
    }

    func testIsPressingOnlyWhileHeld() {
        let core = makeCore()
        let host = connected(core)
        XCTAssertFalse(host.isPressing("n"))
        _ = host.receive(input("n", .key(.down), msg: 10), now: 1)
        XCTAssertTrue(host.isPressing("n"))
        XCTAssertEqual(host.receive(input("n", .key(.up), msg: 11), now: 1), [.releaseAction(controlID: "n")])
        XCTAssertFalse(host.isPressing("n"))
    }
}
