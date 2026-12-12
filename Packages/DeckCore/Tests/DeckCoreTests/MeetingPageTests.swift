import XCTest
@testable import DeckCore

/// The meeting page in the App tab (security.md 5.20, protocol.md 7.3, 7.5).
final class MeetingPageTests: XCTestCase {
    let grid = Grid(columns: 5, rows: 3)
    let base = HostConfig(pages: [PageConfig(pageID: "home", title: "Home", controls: []),
                                  PageConfig(pageID: "deck", title: "Deck", controls: [])])
    let zoomCall = MeetingCall(bundleID: Meeting.zoomBundleID,
                               state: MeetingState(app: .zoom, mic: false, camera: true, hand: nil, sharing: false))

    private func core(_ config: HostConfig? = nil) throws -> HostCore {
        HostCore(hostID: "h", registry: DeviceRegistry(),
                 config: try config ?? base.applying(.addTemplate(.meeting), grid: grid),
                 grid: grid, app: AppInfo(name: "t", version: "1", build: "1"), supportedActions: [])
    }

    func testTemplateAddsOneAppPageThatNeedsAccessibility() throws {
        let c = try base.applying(.addTemplate(.meeting), grid: grid)
        XCTAssertTrue(c.hasMeetingPage)
        XCTAssertEqual(c.pages.map(\.title), ["Home", "Deck", "Meeting"])
        XCTAssertEqual(try HostConfig.decode(c.encoded()), c)
        XCTAssertThrowsError(try c.applying(.addTemplate(.meeting), grid: grid), "one is enough")
        XCTAssertEqual(c.requiredPermissions, [.accessibility])
        let layout = c.layout(grid: grid)
        XCTAssertEqual(layout.pages.count, 3, "no menu page")
        XCTAssertEqual(layout.pages.map(\.app), [nil, nil, true])
        XCTAssertEqual(layout.pages[2].controls.map(\.controlID),
                       ["deckos.meeting.mic", "deckos.meeting.camera", "deckos.meeting.hand",
                        "deckos.meeting.share", "deckos.meeting.leave"])
    }

    func testTabShowsTheMeetingOnlyDuringACallAndAnAppPageInFrontWins() throws {
        var config = try base.applying(.addTemplate(.meeting), grid: grid)
        config = try config.applying(.addTemplate(.flStudioMixer), grid: grid)
        let c = try core(config)
        let meeting = try XCTUnwrap(config.pages.first { $0.dynamic == .meeting }?.pageID)
        let fl = try XCTUnwrap(config.pages.first { $0.dynamic == .flStudio }?.pageID)
        c.frontmostBundleID = "com.apple.Notes"
        XCTAssertNil(c.appTabPageID)
        c.meeting = zoomCall
        XCTAssertEqual(c.appTabPageID, meeting, "the call goes on while another app is in front")
        c.frontmostBundleID = FLStudioMixer.bundleID
        XCTAssertEqual(c.appTabPageID, fl)
        c.frontmostBundleID = nil
        XCTAssertEqual(c.appTabPageID, meeting)
        let tab = c.controlStates()[AppTab.stateID(pageID: meeting)]
        XCTAssertEqual(tab?.title, "Zoom")
        c.meeting = nil
        XCTAssertNil(c.appTabPageID)
        XCTAssertEqual(c.controlStates()[AppTab.stateID(pageID: meeting)]?.title, MeetingText.page)
    }

    func testKeysFollowTheCall() throws {
        let c = try core()
        func state(_ k: MeetingKey) -> ControlState? { c.controlStates()[DynamicSlot.meeting(k).controlID] }
        XCTAssertEqual(state(.mic)?.badge, MeetingText.noCall)
        XCTAssertEqual(state(.mic)?.enabled, false)
        c.meeting = zoomCall
        XCTAssertEqual(state(.mic)?.active, false, "muted")
        XCTAssertEqual(state(.mic)?.enabled, true)
        XCTAssertEqual(state(.camera)?.active, true)
        XCTAssertEqual(state(.hand)?.badge, MeetingText.unknown)
        XCTAssertEqual(state(.share)?.enabled, false, "nothing to stop")
        XCTAssertEqual(state(.leave)?.enabled, true)
        XCTAssertNil(state(.leave)?.badge)
        c.meeting?.state.sharing = true
        XCTAssertEqual(state(.share)?.enabled, true)
        c.grantedPermissions.remove(.accessibility)
        XCTAssertEqual(state(.mic)?.badge, HostCore.permissionBadge)
        XCTAssertEqual(state(.mic)?.enabled, false)
    }

    func testOnlyTheMeetingAppIconIsLoaded() throws {
        let c = try core()
        XCTAssertFalse(c.appsMissingIcons.contains(Meeting.zoomBundleID))
        c.meeting = zoomCall
        XCTAssertTrue(c.appsMissingIcons.contains(Meeting.zoomBundleID))
    }

    func testPressFindsTheAppsOwnButton() {
        let zoom = ["About Zoom", "Unmute Audio", "Stop Video", "Raise Hand", "Start Share", "Leave Meeting"]
        XCTAssertEqual(Meeting.pressIndex(.mic, app: .zoom, labels: zoom), 1)
        XCTAssertEqual(Meeting.pressIndex(.camera, app: .zoom, labels: zoom), 2)
        XCTAssertEqual(Meeting.pressIndex(.hand, app: .zoom, labels: zoom), 3)
        XCTAssertNil(Meeting.pressIndex(.share, app: .zoom, labels: zoom), "never presses Start Share")
        XCTAssertEqual(Meeting.pressIndex(.leave, app: .zoom, labels: zoom), 5)
        XCTAssertEqual(Meeting.pressIndex(.share, app: .zoom, labels: zoom + ["Stop Share"]), 6)
        let meet = ["Turn on microphone (⌘ + d)", "Leave call", "Stop presenting"]
        XCTAssertEqual(Meeting.pressIndex(.mic, app: .meet, labels: meet), 0)
        XCTAssertEqual(Meeting.pressIndex(.leave, app: .meet, labels: meet), 1)
        XCTAssertEqual(Meeting.pressIndex(.share, app: .meet, labels: meet), 2)
        XCTAssertNil(Meeting.pressIndex(.hand, app: .meet, labels: meet))
        XCTAssertEqual(Meeting.classify("Hang up", app: .teams), .leave)
        XCTAssertEqual(Meeting.classify("Mute mic", app: .teams), .state(.mic, true))
        XCTAssertNil(Meeting.classify("Mute mic", app: .meet))
    }
}

/// A meeting key over a real connection runs the fixed meeting action, nothing else (K1).
extension AutoPagesTests {
    func testMeetingKeyRunsTheMeetingAction() throws {
        let c = core(rules: [])
        let config = try c.config.applying(.addTemplate(.meeting), grid: c.grid)
        let core = HostCore(hostID: c.hostID, registry: c.registry, config: config, grid: c.grid, app: c.app,
                            supportedActions: [])
        let page = try XCTUnwrap(config.pages.last?.pageID)
        let link = Link(core, app: app)
        core.meeting = MeetingCall(bundleID: Meeting.zoomBundleID, state: MeetingState(app: .zoom, mic: true))
        link.advance(to: 2)
        link.deliver(link.remote.requestPage(PageRequestBody(pageID: page)))
        XCTAssertEqual(link.host.shownPageID, page)
        let id = DynamicSlot.meeting(.mic).controlID
        var runs: [DynamicRun] = []
        for out in link.remote.press(controlID: id, event: .down, t: 3) {
            guard case .send(let d) = out else { continue }
            for case .runDynamic(let run, _) in link.host.receive(d, now: 3) { runs.append(run) }
        }
        XCTAssertEqual(runs, [.meeting(.mic)])
        core.meeting = nil
        var refused: [DynamicRun] = []
        for out in link.remote.press(controlID: id, event: .down, t: 4) {
            guard case .send(let d) = out else { continue }
            for case .runDynamic(let run, _) in link.host.receive(d, now: 4) { refused.append(run) }
        }
        XCTAssertEqual(refused, [], "no call, nothing runs")
    }

    private func meetingLink(mic: Bool?) throws -> (Link, HostCore, String) {
        let c = core(rules: [])
        let config = try c.config.applying(.addTemplate(.meeting), grid: c.grid)
        let core = HostCore(hostID: c.hostID, registry: c.registry, config: config, grid: c.grid, app: c.app,
                            supportedActions: [])
        let page = try XCTUnwrap(config.pages.last?.pageID)
        let link = Link(core, app: app)
        core.meeting = MeetingCall(bundleID: Meeting.zoomBundleID, state: MeetingState(app: .zoom, mic: mic))
        link.advance(to: 2)
        link.deliver(link.remote.requestPage(PageRequestBody(pageID: page)))
        return (link, core, DynamicSlot.meeting(.mic).controlID)
    }

    private func runs(_ link: Link, _ id: String, _ event: KeyEvent, t: Double) -> [DynamicRun] {
        var runs: [DynamicRun] = []
        for out in link.remote.press(controlID: id, event: event, t: t) {
            guard case .send(let d) = out else { continue }
            for case .runDynamic(let run, _) in link.host.receive(d, now: t) { runs.append(run) }
        }
        return runs
    }

    /// security.md 5.20, K7: a hold on a muted mic talks; the host times it and mutes on lift.
    func testMutedMicHoldTalksAndTapToggles() throws {
        let (link, _, id) = try meetingLink(mic: false)
        XCTAssertEqual(runs(link, id, .down, t: 3), [.meeting(.mic)])
        XCTAssertEqual(runs(link, id, .up, t: 3 + Meeting.talkHold + 0.1), [.meetingMute], "hold: mute again")
        XCTAssertEqual(runs(link, id, .down, t: 5), [.meeting(.mic)])
        XCTAssertEqual(runs(link, id, .up, t: 5.1), [], "short tap: the mic stays open")
    }

    /// The cached state can be stale: every mic hold ends with a mute that only closes an open mic.
    func testAnyMicHoldEndsWithAConditionalMute() throws {
        for mic in [true, false, nil] as [Bool?] {
            let (link, _, id) = try meetingLink(mic: mic)
            XCTAssertEqual(runs(link, id, .down, t: 3), [.meeting(.mic)])
            XCTAssertEqual(runs(link, id, .up, t: 4), [.meetingMute], "\(String(describing: mic))")
            XCTAssertEqual(runs(link, id, .down, t: 5), [.meeting(.mic)])
            XCTAssertEqual(runs(link, id, .up, t: 5.1), [], "short tap")
        }
    }

    func testLostConnectionDuringTalkMutes() throws {
        let (link, _, id) = try meetingLink(mic: false)
        XCTAssertEqual(runs(link, id, .down, t: 3), [.meeting(.mic)])
        XCTAssertFalse(link.host.endedMeetingTalk)
        _ = link.host.transportClosed()
        XCTAssertTrue(link.host.endedMeetingTalk)
    }

    func testCancelMutesEvenAfterAShortHold() throws {
        let (link, _, id) = try meetingLink(mic: false)
        XCTAssertEqual(runs(link, id, .down, t: 3), [.meeting(.mic)])
        XCTAssertEqual(runs(link, id, .cancel, t: 3.05), [.meetingMute])
    }
}
