import XCTest
@testable import DeckCore

/// "Confirm on Mac" is for keys only: a fader or rotary has no prompt per value, so one that
/// asks for it is refused at load and never runs (security.md K8, Codex finding B1).
final class ContinuousConfirmTests: XCTestCase {
    let app = AppInfo(name: "DeckHost", version: "0.1.0", build: "1")
    let grid = Grid(columns: 5, rows: 3)

    let valueActions = [
        #"{"type":"midi.cc","channel":2,"controller":74}"#,
        #"{"type":"osc.send","host":"127.0.0.1","port":8000,"address":"/a","min":0,"max":1}"#,
        #"{"type":"mixr.app.volume","appID":"com.apple.Music"}"#,
        #"{"type":"mixr.output.volume"}"#,
        #"{"type":"system.volume"}"#,
    ]

    func validated(_ action: String, kind: String, confirm: Bool?) throws -> HostConfig {
        let confirmField = confirm.map { #""confirmOnMac":\#($0),"# } ?? ""
        let config = try HostConfig.decode(Data("""
        {"schemaVersion":1,"pages":[{"pageID":"p","title":"P","controls":[
          {"controlID":"a","kind":"\(kind)","col":0,"row":0,\(confirmField)"action":\(action)}]}]}
        """.utf8))
        try config.validate(grid: grid)
        return config
    }

    func testFaderOrRotaryWithConfirmIsRefused() {
        for action in valueActions {
            for kind in ["fader", "rotary"] {
                XCTAssertThrowsError(try validated(action, kind: kind, confirm: true), "\(kind) \(action)") {
                    XCTAssertEqual($0 as? ConfigError, .invalidAction(controlID: "a"))
                }
                XCTAssertNoThrow(try validated(action, kind: kind, confirm: false), "\(kind) \(action)")
                XCTAssertNoThrow(try validated(action, kind: kind, confirm: nil), "\(kind) \(action)")
            }
        }
    }

    func testKeysKeepConfirm() throws {
        for action in valueActions + [#"{"type":"system","action":"shutDown"}"#, #"{"type":"midi.program","channel":1,"program":1}"#] {
            let c = try validated(action, kind: "key", confirm: true)
            XCTAssertEqual(c.control(id: "a")?.confirmOnMac, true, action)
        }
    }

    // MARK: Session: a control built in code is not run either

    func makeCore(kind: ControlKind, action: Action, confirm: Bool) -> HostCore {
        let config = HostConfig(pages: [PageConfig(pageID: "p1", title: "Main", controls: [
            ControlConfig(controlID: "f", kind: kind, col: 0, row: 0, title: "f", action: action,
                          confirmOnMac: confirm),
        ])])
        let core = HostCore(hostID: DeckCrypto.newHostID(), registry: DeviceRegistry(), config: config, grid: grid,
                            app: app, supportedActions: HostCore.outputActions.union(HostCore.mixrActions))
        let music = MixrApp(appID: "com.apple.Music", name: "Music", bundleID: "com.apple.Music",
                            volume: 0.5, muted: false)
        core.mixr = MixrState(connected: true, apps: [music],
                              output: MixrOutput(volume: 0.7, canSetVolume: true, canMute: true))
        return core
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

    func input(_ event: InputEvent, msg: Int) -> Data {
        try! WireCoding.encode(Envelope(id: msg, .input(InputBody(layoutRevision: 1, controlID: "f",
                                                                  event: event, t: 1))))
    }

    func runs(_ outs: [HostOutput]) -> Bool {
        outs.contains { if case .runInput = $0 { return true }; return false }
    }

    func testConfirmingFaderAndRotarySendNothing() {
        let actions: [Action] = [.midi(.cc(channel: 1, controller: 7, value: nil, toggle: false, step: nil)),
                                 .mixrAppVolume(appID: "com.apple.Music", step: nil),
                                 .mixrOutputVolume(step: nil),
                                 .osc(OSCAction(host: "127.0.0.1", port: 8000, address: "/a", min: 0, max: 1))]
        for action in actions {
            let fader = connected(makeCore(kind: .fader, action: action, confirm: true))
            XCTAssertFalse(runs(fader.receive(input(.fader(phase: .begin, value: 1), msg: 10), now: 1)), "\(action)")
            XCTAssertFalse(runs(fader.receive(input(.fader(phase: .change, value: 0.5), msg: 11), now: 1)))
            XCTAssertEqual(fader.receive(input(.fader(phase: .end, value: 0.2), msg: 12), now: 1), [])
            XCTAssertEqual(fader.transportClosed(), [])

            let rotary = connected(makeCore(kind: .rotary, action: action, confirm: true))
            XCTAssertFalse(runs(rotary.receive(input(.rotary(delta: 3), msg: 10), now: 1)), "\(action)")

            // The same control without confirm still runs, and its end goes through.
            let plain = connected(makeCore(kind: .fader, action: action, confirm: false))
            XCTAssertTrue(runs(plain.receive(input(.fader(phase: .begin, value: 1), msg: 10), now: 1)), "\(action)")
            XCTAssertTrue(runs(plain.receive(input(.fader(phase: .end, value: 0.2), msg: 11), now: 1)))
            let plainRotary = connected(makeCore(kind: .rotary, action: action, confirm: false))
            XCTAssertTrue(runs(plainRotary.receive(input(.rotary(delta: 3), msg: 10), now: 1)), "\(action)")
        }
    }
}
