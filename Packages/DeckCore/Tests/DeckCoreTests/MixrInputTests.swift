import XCTest
@testable import DeckCore

/// Microphone off and push-to-talk through Mixr (protocol.md 9.2 `input.*`, 9.4; security.md 8,
/// K7): wire format, state, how the keys look and when a connection holds the talk key.
extension MixrTests {
    func testInputRequestLinesAndReplies() throws {
        let get = try XCTUnwrap(String(data: MixrRequest.inputGet.line(id: 4), encoding: .utf8))
        XCTAssertEqual(get, #"{"body":{},"id":4,"type":"input.get"}"# + "\n")
        let talk = MixrRequest.inputSetMuted(muted: false, holdSeconds: MixrAPI.talkLeaseSeconds).line(id: 5)
        XCTAssertEqual(String(decoding: talk, as: UTF8.self),
                       #"{"body":{"holdSeconds":3,"muted":false},"id":5,"type":"input.setMuted"}"# + "\n")
        // A lease never goes with `muted: true`, and stays inside Mixr's 0.5...10.
        let mute = MixrRequest.inputSetMuted(muted: true, holdSeconds: 3).line(id: 6)
        XCTAssertEqual(String(decoding: mute, as: UTF8.self),
                       #"{"body":{"muted":true},"id":6,"type":"input.setMuted"}"# + "\n")
        let long = MixrRequest.inputSetMuted(muted: false, holdSeconds: 99).line(id: 7)
        XCTAssertTrue(String(decoding: long, as: UTF8.self).contains(#""holdSeconds":10"#))

        let reply = Data(
            #"{"type":"input.changed","body":{"input":{"name":"Mic","muted":true,"canMute":true,"held":false}}}"#.utf8)
        let message = try XCTUnwrap(MixrMessage.decode(reply))
        XCTAssertEqual(message, .input(re: nil, MixrInput(name: "Mic", muted: true, canMute: true)))
        var state = MixrState(connected: true)
        state.apply(message)
        XCTAssertEqual(state.input?.muted, true)
    }

    func testInputKeysLookAndAct() {
        var state = MixrState(connected: true)
        XCTAssertEqual(state.display(for: .mixrInputMute)?.available, false, "older Mixr: no input")
        XCTAssertNil(state.request(for: .mixrInputMute, event: .key(.down)))
        state.input = MixrInput(muted: false, canMute: true)
        XCTAssertEqual(state.display(for: .mixrInputMute), MixrDisplay(available: true, value: nil, badge: nil))
        XCTAssertEqual(state.request(for: .mixrInputMute, event: .key(.down)),
                       .inputSetMuted(muted: true, holdSeconds: nil))
        state.input?.muted = true
        XCTAssertEqual(state.display(for: .mixrInputMute)?.badge, MixrAPI.mutedBadge)
        XCTAssertEqual(state.request(for: .mixrInputMute, event: .key(.down)),
                       .inputSetMuted(muted: false, holdSeconds: nil))
        XCTAssertNil(state.request(for: .mixrInputMute, event: .key(.up)))
        // Talk: shown while held; never a one-shot request (DeckHost holds it).
        XCTAssertNil(state.request(for: .mixrInputTalk, event: .key(.down)))
        XCTAssertNil(state.display(for: .mixrInputTalk)?.badge)
        state.input = MixrInput(muted: false, canMute: true, held: true)
        XCTAssertEqual(state.display(for: .mixrInputTalk)?.badge, MixrAPI.talkingBadge)
        state.input?.canMute = false
        XCTAssertEqual(state.display(for: .mixrInputTalk)?.available, false, "no settable mute")
        XCTAssertEqual(MixrState().display(for: .mixrInputTalk)?.badge, MixrAPI.offBadge)
    }

    func testTalkKeyIsHeldNotTappedAndMuteKeyIsTapped() {
        XCTAssertFalse(Action.mixrInputTalk.runsOnce)
        XCTAssertTrue(Action.mixrInputMute.runsOnce)
        let config = HostConfig(pages: [PageConfig(pageID: "p", title: "P", controls: [
            ControlConfig(controlID: "talk", kind: .key, col: 0, row: 0, action: .mixrInputTalk),
            ControlConfig(controlID: "mic", kind: .key, col: 1, row: 0, action: .mixrInputMute),
        ])])
        XCTAssertEqual(config.layout(grid: grid).pages[0].controls.map(\.tap), [nil, true])
        XCTAssertEqual(KeySymbols.symbol(for: .mixrInputTalk), KeySymbols.mic)
        XCTAssertEqual(KeySymbols.symbol(for: .mixrInputMute, muted: true), KeySymbols.micMuted)
        XCTAssertTrue(KeySymbols.all.contains(KeySymbols.micMuted))
        for action in [Action.mixrInputTalk, .mixrInputMute] {
            let data = try! JSONEncoder().encode(action)
            XCTAssertEqual(try JSONDecoder().decode(Action.self, from: data), action)
        }
    }

    private func talkCore() -> HostCore {
        let config = HostConfig(pages: [PageConfig(pageID: "p1", title: "Main", controls: [
            ControlConfig(controlID: "talk", kind: .key, col: 0, row: 0, title: "Talk", action: .mixrInputTalk),
            ControlConfig(controlID: "mic", kind: .key, col: 1, row: 0, title: "Microphone", action: .mixrInputMute),
        ])])
        let core = HostCore(hostID: DeckCrypto.newHostID(), registry: DeviceRegistry(), config: config, grid: grid,
                            app: app, supportedActions: HostCore.mixrActions)
        core.mixr = MixrState(connected: true, input: MixrInput(muted: true, canMute: true))
        return core
    }

    func testConnectionHoldsTheTalkKeyOnlyWhilePressed() {
        let core = talkCore()
        let (host, remote) = connected(core)
        XCTAssertEqual(core.snapshot().states["talk"]?.enabled, true)
        XCTAssertFalse(host.holdsTalkKey)
        deliver(remote.press(controlID: "talk", event: .down, t: 1), to: host, remote)
        XCTAssertTrue(host.holdsTalkKey)
        deliver(remote.press(controlID: "mic", event: .down, t: 1), to: host, remote)
        deliver(remote.press(controlID: "mic", event: .up, t: 1), to: host, remote)
        XCTAssertTrue(host.holdsTalkKey, "another key does not end it")
        deliver(remote.press(controlID: "talk", event: .up, t: 2), to: host, remote)
        XCTAssertFalse(host.holdsTalkKey)
        // Cancel ends it too.
        deliver(remote.press(controlID: "talk", event: .down, t: 3), to: host, remote)
        deliver(remote.press(controlID: "talk", event: .cancel, t: 3), to: host, remote)
        XCTAssertFalse(host.holdsTalkKey)
    }

    func testClosedConnectionOrChangedKeyEndsTheHold() {
        let core = talkCore()
        let (host, remote) = connected(core)
        deliver(remote.press(controlID: "talk", event: .down, t: 1), to: host, remote)
        XCTAssertTrue(host.holdsTalkKey)
        // The key's action changes on the Mac: the press is cancelled (6.4).
        let previous = core.config
        var changed = core.config
        changed.pages[0].controls[0].action = .mixrInputMute
        core.replaceConfig(changed)
        _ = host.hostChanged(previous: previous)
        XCTAssertFalse(host.holdsTalkKey)

        let (host2, remote2) = connected(talkCore())
        deliver(remote2.press(controlID: "talk", event: .down, t: 1), to: host2, remote2)
        XCTAssertTrue(host2.holdsTalkKey)
        host2.transportClosed()
        XCTAssertFalse(host2.holdsTalkKey, "a dropped iPad never keeps the microphone open (K7)")
    }

    func testConfirmOnMacOrDisabledTalkKeyNeverOpensTheMicrophone() {
        // K8: a confirm prompt cannot gate a held key, so the key does not run at all.
        let core = talkCore()
        var confirming = core.config
        confirming.pages[0].controls[0].confirmOnMac = true
        core.replaceConfig(confirming)
        XCTAssertEqual(core.snapshot().states["talk"]?.enabled, false)
        let (host, remote) = connected(core)
        deliver(remote.press(controlID: "talk", event: .down, t: 1), to: host, remote)
        XCTAssertFalse(host.holdsTalkKey)

        // Disabling the held key on the Mac ends the hold.
        let core2 = talkCore()
        let (host2, remote2) = connected(core2)
        deliver(remote2.press(controlID: "talk", event: .down, t: 1), to: host2, remote2)
        XCTAssertTrue(host2.holdsTalkKey)
        var disabled = core2.config
        disabled.pages[0].controls[0].enabled = false
        core2.replaceConfig(disabled)
        XCTAssertFalse(host2.holdsTalkKey)
    }
}
