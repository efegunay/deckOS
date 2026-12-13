import XCTest
@testable import DeckCore

/// Discord voice channels on the meeting page (security.md 5.20, config.md "Meetings").
final class MeetingDiscordTests: XCTestCase {
    let discord = "com.hnc.Discord"
    let grid = Grid(columns: 5, rows: 3)

    func testDetectsTheAppAndDiscordInABrowser() {
        XCTAssertEqual(Meeting.app(bundleID: discord, windowTitle: nil), .discord)
        XCTAssertEqual(Meeting.app(bundleID: "com.hnc.DiscordPTB", windowTitle: "x"), .discord)
        let chrome = "com.google.Chrome"
        XCTAssertEqual(Meeting.app(bundleID: chrome, windowTitle: "Discord | #general | Friends - Google Chrome"),
                       .discord)
        XCTAssertEqual(Meeting.app(bundleID: chrome, windowTitle: "(3) Arkadaşlar - Discord"), .discord)
        XCTAssertEqual(Meeting.app(bundleID: "com.apple.Safari", windowTitle: "Discord"), .discord)
        XCTAssertNil(Meeting.app(bundleID: chrome, windowTitle: "Discord tips and tricks - YouTube"))
        XCTAssertNil(Meeting.app(bundleID: "com.example.notes", windowTitle: "Friends - Discord"))
        XCTAssertNil(Meeting.app(bundleID: chrome, windowTitle: "Friends - Discord\u{7}"))
        XCTAssertEqual(Meeting.name(.discord), "Discord")
    }

    func testNoVoiceChannelWithoutDisconnect() {
        XCTAssertNil(Meeting.state(app: .discord, labels: ["Mute", "Deafen", "User Settings"]),
                     "Mute and Deafen are always shown; only Disconnect means a voice channel")
    }

    func testStateFromChangingLabels() {
        let open = Meeting.state(app: .discord, labels: ["Mute", "Deafen", "Turn On Camera",
                                                         "Share Your Screen", "Disconnect"])
        XCTAssertEqual(open, MeetingState(app: .discord, mic: true, camera: false, hand: nil, sharing: false,
                                          deafened: false))
        let off = Meeting.state(app: .discord, labels: ["Unmute", "Undeafen", "Turn Off Camera",
                                                        "Stop Streaming", "Disconnect"])
        XCTAssertEqual(off, MeetingState(app: .discord, mic: false, camera: true, hand: nil, sharing: true,
                                         deafened: true))
    }

    func testStateFromSwitchValues() {
        let labels = ["Mute", "Deafen", "Disconnect"]
        let muted = Meeting.state(app: .discord, labels: labels, checked: [true, false, nil])
        XCTAssertEqual(muted?.mic, false)
        XCTAssertEqual(muted?.deafened, false)
        let deaf = Meeting.state(app: .discord, labels: labels, checked: [true, true, nil])
        XCTAssertEqual(deaf?.mic, false)
        XCTAssertEqual(deaf?.deafened, true)
        let open = Meeting.state(app: .discord, labels: labels, checked: [false, false])
        XCTAssertEqual(open?.mic, true)
        // A switch value never changes the meaning of a label that is not a switch.
        let stream = Meeting.state(app: .discord, labels: ["Stop Streaming", "Disconnect"], checked: [false, nil])
        XCTAssertEqual(stream?.sharing, true)
    }

    func testTurkishLabels() {
        let s = Meeting.state(app: .discord, labels: ["Sustur", "Sağırlaştır", "Kamerayı Aç", "Bağlantıyı Kes"],
                              checked: [true, nil, nil, nil])
        XCTAssertEqual(s?.mic, false)
        XCTAssertEqual(s?.deafened, false)
        XCTAssertEqual(s?.camera, false)
        XCTAssertEqual(Meeting.classify("Bağlantıyı Kes", app: .discord), .leave)
    }

    func testOtherAppsHaveNoDeafenAndDiscordNoHand() {
        let zoom = Meeting.state(app: .zoom, labels: ["Mute audio", "Deafen", "Undeafen"])
        XCTAssertNil(zoom?.deafened)
        let d = Meeting.state(app: .discord, labels: ["Raise Hand", "Disconnect"])
        XCTAssertNil(d?.hand)
        XCTAssertNil(Meeting.state(app: .meet, labels: ["Disconnect"]))
    }

    func testKeysAndPresses() {
        XCTAssertEqual(Meeting.shortcut(.mic, app: .discord, bundleID: discord, sharing: nil)?.keyCode, 46)
        XCTAssertEqual(Meeting.shortcut(.hand, app: .discord, bundleID: discord, sharing: nil)?.keyCode, 2,
                       "Deafen is ⌘⇧D")
        for key in [MeetingKey.camera, .leave] {
            XCTAssertNil(Meeting.shortcut(key, app: .discord, bundleID: discord, sharing: nil), "\(key)")
        }
        XCTAssertNil(Meeting.shortcut(.share, app: .discord, bundleID: discord, sharing: true), "never a stream")
        XCTAssertTrue(Meeting.isWeb(.discord, bundleID: "com.apple.Safari"))
        for key in MeetingKey.allCases {
            XCTAssertNil(Meeting.shortcut(key, app: .discord, bundleID: "com.apple.Safari", sharing: true))
        }
        let labels = ["Share Your Screen", "Mute", "Deafen", "Disconnect"]
        XCTAssertEqual(Meeting.pressIndex(.hand, app: .discord, labels: labels), 2)
        XCTAssertEqual(Meeting.pressIndex(.mic, app: .discord, labels: labels), 1)
        XCTAssertEqual(Meeting.pressIndex(.leave, app: .discord, labels: labels), 3)
        XCTAssertNil(Meeting.pressIndex(.share, app: .discord, labels: labels), "share starts nothing")
        XCTAssertEqual(Meeting.pressIndex(.share, app: .discord, labels: ["Stop Streaming"]), 0)
    }

    func testPageKeysSayDeafenAndDisconnect() throws {
        let base = HostConfig(pages: [PageConfig(pageID: "home", title: "Home", controls: [])])
        let config = try base.applying(.addTemplate(.meeting), grid: grid)
        let c = HostCore(hostID: "h", registry: DeviceRegistry(), config: config, grid: grid,
                         app: AppInfo(name: "t", version: "1", build: "1"), supportedActions: [])
        c.grantedPermissions = [.accessibility]
        c.meeting = MeetingCall(bundleID: discord,
                                state: MeetingState(app: .discord, mic: true, sharing: false, deafened: true))
        func state(_ k: MeetingKey) -> ControlState? { c.controlStates()[DynamicSlot.meeting(k).controlID] }
        XCTAssertEqual(state(.hand)?.title, MeetingText.deafen)
        XCTAssertEqual(state(.hand)?.active, true)
        XCTAssertEqual(state(.hand)?.enabled, true)
        XCTAssertEqual(state(.leave)?.title, MeetingText.disconnect)
        XCTAssertEqual(state(.share)?.enabled, false)
        let page = try XCTUnwrap(config.pages.first { $0.dynamic == .meeting }?.pageID)
        XCTAssertEqual(c.appTabPageID, page)
        XCTAssertEqual(c.controlStates()[AppTab.stateID(pageID: page)]?.title, "Discord")
    }
}

/// A "Disconnect" outside the voice panel (a linked account in Settings) is not a voice channel.
final class MeetingDiscordWindowTests: XCTestCase {
    func testCallWindowNeedsMuteAndDeafen() {
        XCTAssertNil(Meeting.callWindowState(app: .discord, labels: ["Disconnect", "Steam"]))
        XCTAssertNil(Meeting.callWindowState(app: .discord, labels: ["Disconnect", "Mute"]))
        let s = Meeting.callWindowState(app: .discord, labels: ["Mute", "Deafen", "Disconnect"],
                                        checked: [true, false, nil])
        XCTAssertEqual(s?.mic, false)
        XCTAssertEqual(s?.deafened, false)
    }
}

/// Discord's camera toggle has no label: the key stays off rather than doing nothing when tapped.
final class MeetingDiscordCameraTests: XCTestCase {
    func testCameraKeyOffWhileUnknown() throws {
        let grid = Grid(columns: 5, rows: 3)
        let base = HostConfig(pages: [PageConfig(pageID: "home", title: "Home", controls: [])])
        let c = HostCore(hostID: "h", registry: DeviceRegistry(),
                         config: try base.applying(.addTemplate(.meeting), grid: grid), grid: grid,
                         app: AppInfo(name: "t", version: "1", build: "1"), supportedActions: [])
        let id = DynamicSlot.meeting(.camera).controlID
        c.meeting = MeetingCall(bundleID: "com.hnc.Discord", state: MeetingState(app: .discord, mic: true))
        XCTAssertEqual(c.controlStates()[id]?.enabled, false)
        XCTAssertEqual(c.controlStates()[id]?.badge, MeetingText.unknown)
        c.meeting = MeetingCall(bundleID: "com.hnc.Discord",
                                state: MeetingState(app: .discord, mic: true, camera: false))
        XCTAssertEqual(c.controlStates()[id]?.enabled, true)
        c.meeting = MeetingCall(bundleID: "us.zoom.xos", state: MeetingState(app: .zoom, mic: true))
        XCTAssertEqual(c.controlStates()[id]?.enabled, true, "other apps keep the shortcut fallback")
    }
}
