import XCTest
@testable import DeckCore

/// Phase 6: dynamic app and audio pages (protocol.md 7.5, security.md 5.1).
final class DynamicPagesTests: XCTestCase {
    let grid = Grid(columns: 5, rows: 3)
    let remoteApp = AppInfo(name: "DeckRemote", version: "0.1.0", build: "1")
    let safari = RunningApp(pid: 101, bundleID: "com.apple.Safari", name: "Safari")
    let music = RunningApp(pid: 102, bundleID: "com.apple.Music", name: "Müzik")
    let finder = RunningApp(pid: 103, bundleID: "com.apple.finder", name: "Finder")
    let chrome = RunningApp(pid: 104, bundleID: "com.google.Chrome", name: "Chrome")
    let lg = DisplayInfo(id: 1, name: "LG HDR 4K", isBuiltin: false, frame: Rect(x: 0, y: 25, width: 2560, height: 1415))
    let builtin = DisplayInfo(id: 2, name: "Built-in Retina Display", isBuiltin: true,
                              frame: Rect(x: 2560, y: 25, width: 1512, height: 957))

    func config() -> HostConfig {
        HostConfig(pages: [
            PageConfig(pageID: "main", title: "Ana", controls: [
                ControlConfig(controlID: "toApps", kind: .key, col: 0, row: 0, action: .page(.go(pageID: "apps"))),
                ControlConfig(controlID: "toAudio", kind: .key, col: 1, row: 0, action: .page(.go(pageID: "audio"))),
            ]),
            PageConfig(pageID: "apps", title: "Uygulamalar", controls: [], dynamic: .apps),
            PageConfig(pageID: "audio", title: "Ses", controls: [], dynamic: .audio),
        ])
    }

    func makeCore() -> HostCore {
        let core = HostCore(hostID: DeckCrypto.newHostID(), registry: DeviceRegistry(), config: config(), grid: grid,
                            app: AppInfo(name: "DeckHost", version: "0", build: "0"),
                            supportedActions: HostCore.mixrActions.union([.openApp]))
        core.desktop = DesktopState(apps: [safari, music, finder, chrome], displays: [lg, builtin])
        return core
    }

    func connected(_ core: HostCore) -> (HostConnection, RemoteSession) {
        let signer = SoftwareDeviceSigner()
        core.registryAddForTests(signer)
        let cb = DeckCrypto.randomBytes(32)
        let host = HostConnection(core: core, channelBinding: cb, address: "192.168.1.5", now: 0)
        let remote = RemoteSession(mode: .connect(hostID: core.hostID), signer: signer, channelBinding: cb,
                                   app: remoteApp, device: DeviceInfo(kind: "ipad", name: "iPad"), now: 0)
        _ = deliver(remote.start(), host, remote)
        XCTAssertTrue(remote.isAuthenticated)
        return (host, remote)
    }

    @discardableResult
    func deliver(_ start: [RemoteOutput], _ host: HostConnection, _ remote: RemoteSession)
        -> (host: [HostOutput], sent: [Message]) {
        var toHost: [Data] = [], toRemote: [Data] = []
        var hostOut: [HostOutput] = []
        var sent: [Message] = []
        func takeRemote(_ outs: [RemoteOutput]) { for case .send(let d) in outs { toHost.append(d) } }
        func takeHost(_ outs: [HostOutput]) {
            for o in outs {
                if case .send(let d) = o {
                    toRemote.append(d)
                    if let m = try? WireCoding.decode(d).message { sent.append(m) }
                } else {
                    hostOut.append(o)
                }
            }
        }
        takeRemote(start)
        while !toHost.isEmpty || !toRemote.isEmpty {
            if !toHost.isEmpty { takeHost(host.receive(toHost.removeFirst(), now: 1)) }
            if !toRemote.isEmpty { takeRemote(remote.receive(toRemote.removeFirst(), now: 1)) }
        }
        return (hostOut, sent)
    }

    @discardableResult
    func tap(_ id: String, _ host: HostConnection, _ remote: RemoteSession, t: Double = 1)
        -> (host: [HostOutput], sent: [Message]) {
        let down = deliver(remote.press(controlID: id, event: .down, t: t), host, remote)
        _ = deliver(remote.press(controlID: id, event: .up, t: t + 0.1), host, remote)
        return down
    }

    func state(_ remote: RemoteSession, _ slot: DynamicSlot) -> ControlState? {
        remote.view?.states[slot.controlID]
    }

    // MARK: Config and layout

    func testDynamicPagesDecodeWithoutControlsAndValidate() throws {
        let json = #"{"schemaVersion":1,"pages":[{"pageID":"apps","title":"Uygulamalar","dynamic":"apps"}]}"#
        let config = try HostConfig.decode(Data(json.utf8))
        XCTAssertEqual(config.pages[0].dynamic, .apps)
        XCTAssertEqual(config.pages[0].controls, [])
        XCTAssertNoThrow(try config.validate(grid: grid))
        XCTAssertEqual(try HostConfig.decode(config.encoded()), config)
        // A normal page still needs `controls`.
        XCTAssertThrowsError(try HostConfig.decode(Data(#"{"schemaVersion":1,"pages":[{"pageID":"a","title":"A"}]}"#.utf8)))
    }

    func testValidationRejectsReservedIDsAndBadDynamicPages() {
        var c = config()
        c.pages[1].controls = [ControlConfig(controlID: "x", kind: .key, col: 0, row: 0)]
        XCTAssertThrowsError(try c.validate(grid: grid)) {
            XCTAssertEqual($0 as? ConfigError, .dynamicPageHasControls(pageID: "apps"))
        }
        c = config()
        c.pages.append(PageConfig(pageID: "apps2", title: "B", controls: [], dynamic: .apps))
        XCTAssertThrowsError(try c.validate(grid: grid)) { XCTAssertEqual($0 as? ConfigError, .duplicateDynamicPage(.apps)) }
        c = config()
        c.pages[0].controls.append(ControlConfig(controlID: "deckos.apps.0", kind: .key, col: 4, row: 2))
        XCTAssertThrowsError(try c.validate(grid: grid)) { XCTAssertEqual($0 as? ConfigError, .reservedID("deckos.apps.0")) }
        c = config()
        c.pages[0].controls.append(ControlConfig(controlID: "m", kind: .key, col: 4, row: 2,
                                                 action: .page(.go(pageID: DynamicLayout.appMenuPageID))))
        XCTAssertThrowsError(try c.validate(grid: grid), "menu pages are not config pages")
        XCTAssertThrowsError(try config().validate(grid: Grid(columns: 2, rows: 2))) {
            XCTAssertEqual($0 as? ConfigError, .gridTooSmallForDynamicPage)
        }
    }

    func testLayoutHasFixedSlotsInsideTheGridAndHiddenMenus() {
        let layout = config().layout(grid: grid)
        XCTAssertEqual(layout.pages.map(\.pageID), ["main", "apps", "audio", DynamicLayout.appMenuPageID,
                                                    DynamicLayout.audioMenuPageID])
        XCTAssertEqual(layout.pages.map { $0.hidden ?? false }, [false, false, false, true, true])
        for page in layout.pages {
            var cells = Set<Int>()
            for c in page.controls {
                XCTAssertTrue(c.controlID.hasPrefix("deckos.") || page.pageID == "main")
                XCTAssertTrue((0..<5).contains(c.col) && (0..<3).contains(c.row), c.controlID)
                XCTAssertTrue(cells.insert(c.row * 5 + c.col).inserted, "overlap at \(c.controlID)")
            }
        }
        let apps = layout.pages[1].controls
        XCTAssertEqual(apps.count, 15)
        XCTAssertEqual(apps.last?.controlID, "deckos.apps.back")
        let audio = layout.pages[2].controls
        XCTAssertEqual(audio.filter { $0.kind == .fader }.count, 5, "4 apps + system output")
        // Layout depends only on the file: lists never bump layoutRevision.
        let core = makeCore()
        let before = core.layoutRevision
        core.desktop.apps.removeFirst()
        core.mixr = MixrState(connected: true, apps: [MixrApp(appID: "com.google.Chrome", name: "Chrome", volume: 1, muted: false)])
        XCTAssertEqual(core.layoutRevision, before)
    }

    func testControlIDsCarryNoPidOrName() {
        let core = makeCore()
        let (_, remote) = connected(core)
        let ids = remote.view?.layout.pages.flatMap { $0.controls.map(\.controlID) } ?? []
        for id in ids where id.hasPrefix("deckos.") {
            XCTAssertFalse(id.contains("101") || id.contains("Safari") || id.contains("com."), id)
        }
    }

    // MARK: Sticky slots

    func testStickySlotsKeepPlacesAndFillHoles() {
        var s = StickySlots<String>()
        s.update(["a", "b", "c"])
        XCTAssertEqual(s.slots, ["a", "b", "c"])
        s.update(["c", "a"])
        XCTAssertEqual(s.slots, ["a", nil, "c"], "items keep their slot")
        s.update(["d", "a", "c", "e"])
        XCTAssertEqual(s.slots, ["a", "d", "c", "e"], "new items fill holes first")
        s.update(["a"])
        XCTAssertEqual(s.slots, ["a"], "trailing holes are trimmed")
        s.update(["a", "a", "b"])
        XCTAssertEqual(s.slots, ["a", "b"], "duplicates are placed once")
        XCTAssertEqual(s.groupCount(perGroup: 1), 2)
        XCTAssertEqual(s.item(group: 1, index: 0, perGroup: 1), "b")
        XCTAssertEqual(s.item(group: 3, index: 0, perGroup: 1), "b", "groups wrap")
    }

    // MARK: Apps page

    func testAppsPageListsAppsAndMenuActsOnBoundTarget() {
        let core = makeCore()
        let (host, remote) = connected(core)
        XCTAssertEqual(state(remote, .app(0))?.title, "Safari")
        XCTAssertEqual(state(remote, .app(3))?.title, "Chrome")
        XCTAssertEqual(state(remote, .app(4))?.hidden, true, "empty slot is hidden")
        XCTAssertEqual(state(remote, .appsMore)?.hidden, true)

        tap("toApps", host, remote)
        let open = tap(DynamicSlot.app(0).controlID, host, remote)
        XCTAssertEqual(open.host, [], "opening the menu runs nothing on the Mac")
        XCTAssertEqual(remote.view?.layout.currentPageID, DynamicLayout.appMenuPageID)
        XCTAssertEqual(state(remote, .appMenuTitle)?.title, "Safari")
        XCTAssertEqual(state(remote, .appMenuDisplay(0))?.title, "→ LG HDR 4K")
        XCTAssertEqual(state(remote, .appMenuDisplay(1))?.title, "→ Mac ekranı")
        XCTAssertEqual(state(remote, .appMenuDisplay(2))?.hidden, true)

        // The list changes while the menu is open: Safari's slot now holds another app, but the
        // menu still acts on Safari (security.md 5.1).
        core.desktop.apps = [chrome, music, finder, RunningApp(pid: 200, bundleID: "com.apple.Notes", name: "Notlar")]
        deliverPatch(host, remote)
        XCTAssertEqual(state(remote, .appMenuTitle)?.title, "Safari")
        XCTAssertEqual(state(remote, .appMenuTitle)?.badge, DynamicText.gone)
        let move = tap(DynamicSlot.appMenuDisplay(0).controlID, host, remote)
        XCTAssertEqual(move.host, [], "Safari quit: nothing runs, no other app is moved")
        XCTAssertTrue(move.sent.contains { if case .error(let e) = $0 { return e.code == .actionFailed }; return false })
        XCTAssertEqual(tap(DynamicSlot.appMenuQuit.controlID, host, remote).host, [])
    }

    func testMenuActionsRunAgainstTheRunningAppAndGoBack() {
        let core = makeCore()
        let (host, remote) = connected(core)
        tap("toApps", host, remote)
        tap(DynamicSlot.app(3).controlID, host, remote)
        XCTAssertEqual(state(remote, .appMenuTitle)?.title, "Chrome")

        let move = tap(DynamicSlot.appMenuDisplay(1).controlID, host, remote)
        guard case .runDynamic(.app(.moveWindows(chrome, to: builtin)), _)? = move.host.first, move.host.count == 1
        else { return XCTFail("\(move.host)") }
        XCTAssertEqual(remote.view?.layout.currentPageID, DynamicLayout.appMenuPageID,
                       "after a move the menu stays open")

        tap(DynamicSlot.app(3).controlID, host, remote)
        let quit = tap(DynamicSlot.appMenuQuit.controlID, host, remote)
        guard case .runDynamic(.app(.quit(let app)), _)? = quit.host.first else { return XCTFail("\(quit.host)") }
        XCTAssertEqual(app, chrome)

        tap(DynamicSlot.app(2).controlID, host, remote)
        XCTAssertEqual(state(remote, .appMenuTitle)?.title, "Finder")
        XCTAssertEqual(state(remote, .appMenuQuit)?.enabled, false, "Finder is never quit")
        XCTAssertEqual(tap(DynamicSlot.appMenuQuit.controlID, host, remote).host, [])

        let front = tap(DynamicSlot.appMenuFront.controlID, host, remote)
        guard case .runDynamic(.app(.activate(finder)), _)? = front.host.first else { return XCTFail("\(front.host)") }
    }

    func testPidReuseDisablesTheMenu() {
        let core = makeCore()
        let (host, remote) = connected(core)
        tap("toApps", host, remote)
        tap(DynamicSlot.app(0).controlID, host, remote)
        // Same pid, another app (pid reuse after Safari quit).
        core.desktop.apps[0] = RunningApp(pid: 101, bundleID: "com.example.Other", name: "Other")
        deliverPatch(host, remote)
        XCTAssertEqual(state(remote, .appMenuFront)?.enabled, false)
        XCTAssertEqual(state(remote, .appMenuTitle)?.badge, DynamicText.gone)
        XCTAssertEqual(tap(DynamicSlot.appMenuQuit.controlID, host, remote).host, [])
    }

    func testMoveNeedsAccessibility() {
        let core = makeCore()
        core.grantedPermissions = [.automation]
        let (host, remote) = connected(core)
        tap("toApps", host, remote)
        tap(DynamicSlot.app(0).controlID, host, remote)
        XCTAssertEqual(state(remote, .appMenuDisplay(0))?.badge, HostCore.permissionBadge)
        XCTAssertEqual(tap(DynamicSlot.appMenuDisplay(0).controlID, host, remote).host, [])
        XCTAssertTrue(config().requiredPermissions.contains(.accessibility))
    }

    func testMoreShowsTheNextGroupPerConnection() {
        let core = makeCore()
        core.desktop.apps = (0..<15).map { RunningApp(pid: Int32(300 + $0), bundleID: "b\($0)", name: "App \($0)") }
        let (host, remote) = connected(core)
        let (host2, remote2) = connected(core)
        XCTAssertEqual(state(remote, .appsMore)?.badge, "1/2")
        tap("toApps", host, remote)
        tap(DynamicSlot.appsMore.controlID, host, remote)
        XCTAssertEqual(state(remote, .app(0))?.title, "App 13")
        XCTAssertEqual(state(remote, .app(2))?.hidden, true)
        XCTAssertEqual(state(remote, .appsMore)?.badge, "2/2")
        XCTAssertEqual(state(remote2, .app(0))?.title, "App 0", "the other iPad keeps its own group")
        _ = host2
        tap(DynamicSlot.appsMore.controlID, host, remote)
        XCTAssertEqual(state(remote, .app(0))?.title, "App 0", "wraps around")
    }

    // MARK: Audio page

    func mixr(_ apps: [MixrApp]) -> MixrState {
        MixrState(connected: true, apps: apps,
                  output: MixrOutput(name: "Hoparlör", volume: 0.5, muted: false, canSetVolume: true, canMute: true),
                  devices: [MixrDevice(uid: "spk", name: "Hoparlör"), MixrDevice(uid: "hp", name: "Kulaklık")])
    }

    func testAudioColumnsFollowMixrAndStoppedAppsStayWhileOpen() {
        let core = makeCore()
        core.mixr = mixr([MixrApp(appID: "com.google.Chrome", name: "Chrome", bundleID: "com.google.Chrome",
                                  volume: 0.8, muted: false, outputUID: "hp")])
        let (host, remote) = connected(core)
        // Music was open before Chrome played: it got the first column (sticky slots) and is
        // listed for play/pause although it does not play.
        XCTAssertEqual(state(remote, .audioVolume(0))?.title, "Müzik")
        XCTAssertEqual(state(remote, .audioVolume(0))?.enabled, false)
        XCTAssertEqual(state(remote, .audioVolume(0))?.badge, MixrAPI.notPlayingBadge)
        XCTAssertEqual(state(remote, .audioVolume(1))?.title, "Chrome")
        XCTAssertEqual(state(remote, .audioVolume(1))?.value, 0.8)
        XCTAssertEqual(state(remote, .audioMenu(1))?.title, "Kulaklık")
        XCTAssertEqual(state(remote, .audioVolume(2))?.hidden, true)
        XCTAssertEqual(state(remote, .audioMaster)?.value, 0.5)

        // Chrome stops playing but stays open: it keeps its column, disabled.
        core.mixr = mixr([])
        deliverPatch(host, remote)
        XCTAssertEqual(state(remote, .audioVolume(1))?.title, "Chrome")
        XCTAssertEqual(state(remote, .audioVolume(1))?.enabled, false)
        // Chrome quits: its column goes; Music keeps its own.
        core.desktop.apps.removeAll { $0.pid == chrome.pid }
        deliverPatch(host, remote)
        XCTAssertEqual(state(remote, .audioVolume(1))?.hidden, true)
        XCTAssertEqual(state(remote, .audioVolume(0))?.title, "Müzik")
    }

    func testAudioFaderMuteAndOutputMenu() {
        let core = makeCore()
        core.mixr = mixr([MixrApp(appID: "com.apple.Music", name: "Müzik", bundleID: "com.apple.Music",
                                  volume: 0.3, muted: false)])
        let (host, remote) = connected(core)
        tap("toAudio", host, remote)
        let begin = deliver(remote.fader(controlID: DynamicSlot.audioVolume(0).controlID, phase: .begin, value: 0.6, t: 2),
                            host, remote)
        guard case .runDynamic(.mixr(.mixrAppVolume("com.apple.Music", nil), .fader(.begin, 0.6)), _)? = begin.host.first
        else { return XCTFail("\(begin.host)") }
        let end = deliver(remote.fader(controlID: DynamicSlot.audioVolume(0).controlID, phase: .end, value: 0.7, t: 2.1),
                          host, remote)
        XCTAssertEqual(end.host.count, 1)

        let mute = tap(DynamicSlot.audioMute(0).controlID, host, remote)
        guard case .runDynamic(.mixr(.mixrAppMute("com.apple.Music"), .key(.down)), _)? = mute.host.first
        else { return XCTFail("\(mute.host)") }

        tap(DynamicSlot.audioMenu(0).controlID, host, remote)
        XCTAssertEqual(remote.view?.layout.currentPageID, DynamicLayout.audioMenuPageID)
        XCTAssertEqual(state(remote, .audioMenuTitle)?.title, "Müzik")
        XCTAssertEqual(state(remote, .audioMenuPlayPause)?.badge, DynamicText.playing)
        XCTAssertEqual(state(remote, .audioMenuDevice(0))?.title, DynamicText.systemOutput)
        XCTAssertEqual(state(remote, .audioMenuDevice(0))?.badge, DynamicText.selected)
        XCTAssertEqual(state(remote, .audioMenuDevice(2))?.title, "Kulaklık")
        XCTAssertEqual(state(remote, .audioMenuDevice(3))?.hidden, true)

        let play = tap(DynamicSlot.audioMenuPlayPause.controlID, host, remote)
        guard case .runDynamic(.app(.playPause(.music)), _)? = play.host.first else { return XCTFail("\(play.host)") }
        XCTAssertEqual(remote.view?.layout.currentPageID, DynamicLayout.audioMenuPageID, "play/pause stays")

        let pick = tap(DynamicSlot.audioMenuDevice(2).controlID, host, remote)
        guard case .runDynamic(.mixr(.mixrAppOutput("com.apple.Music", "hp"), _), _)? = pick.host.first
        else { return XCTFail("\(pick.host)") }
        XCTAssertEqual(remote.view?.layout.currentPageID, DynamicLayout.audioMenuPageID, "output pick stays")
    }

    func testDragStaysBoundToTheAppItStartedOn() {
        let core = makeCore()
        let chromeAudio = MixrApp(appID: "com.google.Chrome", name: "Chrome", bundleID: "com.google.Chrome",
                                  volume: 0.5, muted: false)
        core.desktop.apps = [chrome]
        core.mixr = mixr([chromeAudio])
        let (host, remote) = connected(core)
        let id = DynamicSlot.audioVolume(0).controlID
        XCTAssertEqual(deliver(remote.fader(controlID: id, phase: .begin, value: 0.4, t: 2), host, remote).host.count, 1)
        // Chrome quits mid-drag and another app takes its slot.
        let other = MixrApp(appID: "com.other", name: "Other", bundleID: "com.other", volume: 0.9, muted: false)
        core.desktop.apps = [RunningApp(pid: 5, bundleID: "com.other", name: "Other")]
        core.mixr = mixr([other])
        XCTAssertEqual(core.audioSlots.slots, ["com.other"])
        let change = deliver(remote.fader(controlID: id, phase: .change, value: 0.1, t: 2.2), host, remote)
        XCTAssertEqual(change.host, [], "the drag does not move to the other app")
        XCTAssertEqual(deliver(remote.fader(controlID: id, phase: .end, value: 0.1, t: 2.3), host, remote).host, [])
    }

    func testMixrOffDisablesAudioControls() {
        let core = makeCore()
        let (_, remote) = connected(core)
        XCTAssertEqual(state(remote, .audioVolume(0))?.title, "Müzik")
        XCTAssertEqual(state(remote, .audioVolume(0))?.badge, MixrAPI.offBadge)
        XCTAssertEqual(state(remote, .audioMaster)?.enabled, false)
    }

    func testPlaybackScriptsAreFixedText() {
        XCTAssertEqual(PlaybackApp.music.appleScriptSource, #"tell application id "com.apple.Music" to playpause"#)
        XCTAssertEqual(PlaybackApp.spotify.appleScriptSource, #"tell application id "com.spotify.client" to playpause"#)
    }

    // MARK: app.open display, window geometry

    func testOpenAppDisplayField() throws {
        let a = Action.openApp(bundleID: "com.apple.Safari", display: "LG")
        XCTAssertEqual(try JSONDecoder().decode(Action.self, from: JSONEncoder().encode(a)), a)
        XCTAssertTrue(a.hasValidFields)
        XCTAssertEqual(a.requiredPermissions, [.accessibility])
        XCTAssertEqual(Action.openApp(bundleID: "com.apple.Safari").requiredPermissions, [])
        XCTAssertFalse(Action.openApp(bundleID: "com.apple.Safari", display: "").hasValidFields)
        XCTAssertFalse(Action.openApp(bundleID: "com.apple.Safari", display: "a\nb").hasValidFields)
        XCTAssertFalse(Action.openApp(bundleID: "com.apple.Safari", display: String(repeating: "x", count: 65)).hasValidFields)
        let json = #"{"type":"app.open","bundleID":"com.apple.Safari","display":"gigabyte"}"#
        XCTAssertEqual(try JSONDecoder().decode(Action.self, from: Data(json.utf8)),
                       .openApp(bundleID: "com.apple.Safari", display: "gigabyte"))
    }

    func testDisplayMatch() {
        let gb = DisplayInfo(id: 3, name: "GIGABYTE M27Q", isBuiltin: false, frame: Rect(x: 0, y: 0, width: 1, height: 1))
        let displays = [lg, gb, builtin]
        XCTAssertEqual(DisplayMatch.find("lg", in: displays), lg)
        XCTAssertEqual(DisplayMatch.find("Gigabyte", in: displays), gb)
        XCTAssertEqual(DisplayMatch.find("builtin", in: displays), builtin)
        XCTAssertEqual(DisplayMatch.find("Mac", in: displays), builtin)
        XCTAssertNil(DisplayMatch.find("builtin", in: [lg, gb]), "closed lid: no match, app only opens")
        XCTAssertNil(DisplayMatch.find("Dell", in: displays))
        XCTAssertNil(DisplayMatch.find("  ", in: displays))
    }

    func testWindowPlacement() {
        XCTAssertEqual(WindowPlacement.axRect(fromScreen: Rect(x: 0, y: 0, width: 100, height: 40), primaryHeight: 100),
                       Rect(x: 0, y: 60, width: 100, height: 40))
        let left = Rect(x: 0, y: 0, width: 1000, height: 800)
        let right = Rect(x: 1000, y: 0, width: 500, height: 400)
        let window = Rect(x: 100, y: 50, width: 600, height: 300)
        XCTAssertEqual(WindowPlacement.displayIndex(of: window, in: [left, right]), 0)
        XCTAssertEqual(WindowPlacement.displayIndex(of: Rect(x: 900, y: 0, width: 400, height: 10), in: [left, right]), 1)
        XCTAssertNil(WindowPlacement.displayIndex(of: Rect(x: -500, y: 0, width: 100, height: 10), in: [left, right]))
        // Same offset, shrunk to fit, kept inside.
        XCTAssertEqual(WindowPlacement.moved(window, from: left, to: right), Rect(x: 1000, y: 50, width: 500, height: 300))
        XCTAssertEqual(WindowPlacement.moved(Rect(x: 0, y: 0, width: 100, height: 100), from: nil, to: right),
                       Rect(x: 1200, y: 150, width: 100, height: 100))
    }

    // MARK: Helpers

    /// The host noticed a list change: send this connection's patch to the remote.
    func deliverPatch(_ host: HostConnection, _ remote: RemoteSession) {
        for case .send(let d) in host.statesChanged() { _ = remote.receive(d, now: 1) }
    }
}

/// Review follow-ups: per-connection menu targets and lists bound when a menu opens.
extension DynamicPagesTests {
    func testEachConnectionHasItsOwnMenuTarget() {
        let core = makeCore()
        let (h1, r1) = connected(core)
        let (h2, r2) = connected(core)
        tap("toApps", h1, r1)
        tap("toApps", h2, r2)
        tap(DynamicSlot.app(0).controlID, h1, r1)
        tap(DynamicSlot.app(3).controlID, h2, r2)
        XCTAssertEqual(state(r1, .appMenuTitle)?.title, "Safari")
        XCTAssertEqual(state(r2, .appMenuTitle)?.title, "Chrome")
        let quit = tap(DynamicSlot.appMenuQuit.controlID, h1, r1)
        guard case .runDynamic(.app(.quit(let app)), _)? = quit.host.first else { return XCTFail("\(quit.host)") }
        XCTAssertEqual(app, safari)
    }

    func testDisplayKeysKeepTheDisplayTheyShowed() {
        let core = makeCore()
        let (host, remote) = connected(core)
        tap("toApps", host, remote)
        tap(DynamicSlot.app(0).controlID, host, remote)
        XCTAssertEqual(state(remote, .appMenuDisplay(0))?.title, "→ LG HDR 4K")
        // A display connects on the left: the list reorders, the open menu does not.
        let left = DisplayInfo(id: 9, name: "GIGABYTE", isBuiltin: false, frame: Rect(x: -1920, y: 0, width: 1920, height: 1080))
        core.desktop.displays.insert(left, at: 0)
        deliverPatch(host, remote)
        let move = tap(DynamicSlot.appMenuDisplay(0).controlID, host, remote)
        guard case .runDynamic(.app(.moveWindows(_, let d)), _)? = move.host.first else { return XCTFail("\(move.host)") }
        XCTAssertEqual(d.id, lg.id)
    }
}
