import XCTest
@testable import DeckCore

/// `mac.topApps` (protocol.md 7.6, security.md 5.8 "İstisna, `mac.topApps`").
final class TopAppsTests: XCTestCase {
    let xcode = RegularApp(id: "/Applications/Xcode.app", bundleID: "com.apple.dt.Xcode", name: "Xcode",
                           roots: ["/Applications/Xcode.app"])
    let chrome = RegularApp(id: "/Applications/Google Chrome.app", bundleID: "com.google.Chrome",
                            name: "Google Chrome", roots: ["/Applications/Google Chrome.app/"])
    let safari = RegularApp(id: "/Applications/Safari.app", bundleID: "com.apple.Safari", name: "Safari",
                            roots: ["/Applications/Safari.app",
                                    "/System/Volumes/Preboot/Cryptexes/App/System/Applications/Safari.app"])

    func proc(_ pid: Int32, _ cpu: Double, _ path: String, started: Double = 0) -> ProcessCPUSample {
        ProcessCPUSample(pid: pid, started: started, cpuSeconds: cpu, path: path)
    }

    // MARK: Attribution

    func testProcessInsideBundleBelongsToTheApp() {
        let apps = [xcode, chrome, safari]
        let main = "/Applications/Xcode.app/Contents/MacOS/Xcode"
        XCTAssertEqual(TopAppsTracker.owner(of: main, among: apps), xcode)
        // Helpers deep in the bundle count (Chrome's renderers).
        let helper = "/Applications/Google Chrome.app/Contents/Frameworks/Google Chrome Framework.framework/"
            + "Helpers/Google Chrome Helper (Renderer).app/Contents/MacOS/Google Chrome Helper (Renderer)"
        XCTAssertEqual(TopAppsTracker.owner(of: helper, among: apps), chrome)
        // The kernel's path of an app in a cryptex.
        XCTAssertEqual(TopAppsTracker.owner(
            of: "/System/Volumes/Preboot/Cryptexes/App/System/Applications/Safari.app/Contents/MacOS/Safari",
            among: apps), safari)
    }

    func testProcessOutsideAnyBundleIsIgnored() {
        let apps = [xcode, safari]
        // XPC services outside the bundle (Safari's WebKit), tools, daemons.
        XCTAssertNil(TopAppsTracker.owner(
            of: "/System/Library/Frameworks/WebKit.framework/Versions/A/XPCServices/"
                + "com.apple.WebKit.WebContent.xpc/Contents/MacOS/com.apple.WebKit.WebContent", among: apps))
        XCTAssertNil(TopAppsTracker.owner(of: "/usr/bin/swift", among: apps))
        // A name that only starts like the bundle is not inside it.
        XCTAssertNil(TopAppsTracker.owner(of: "/Applications/Xcode.app2/Contents/MacOS/x", among: apps))
        XCTAssertNil(TopAppsTracker.owner(of: "/Applications/Xcode.app", among: apps))
    }

    func testNestedAppWinsOverItsHost() {
        let inner = RegularApp(id: "inner", bundleID: "com.example.inner", name: "Inner",
                               roots: ["/Applications/Xcode.app/Contents/Applications/Inner.app"])
        XCTAssertEqual(TopAppsTracker.owner(
            of: "/Applications/Xcode.app/Contents/Applications/Inner.app/Contents/MacOS/Inner",
            among: [xcode, inner]), inner)
    }

    // MARK: Averaging

    func testFirstSampleHasNoData() {
        var t = TopAppsTracker()
        t.add(processes: [proc(1, 100, "/Applications/Xcode.app/Contents/MacOS/Xcode")], apps: [xcode],
              cores: 4, now: 1000)
        XCTAssertFalse(t.hasData)
        XCTAssertEqual(t.top, [])
    }

    func testShareIsOfTheWholeMac() {
        var t = TopAppsTracker()
        let x = "/Applications/Xcode.app/Contents/MacOS/Xcode"
        let c = "/Applications/Google Chrome.app/Contents/MacOS/Google Chrome"
        let h = "/Applications/Google Chrome.app/Contents/Frameworks/Helper.app/Contents/MacOS/Helper"
        t.add(processes: [proc(1, 100, x), proc(2, 10, c), proc(3, 5, h)], apps: [xcode, chrome],
              cores: 10, now: 1000)
        // 5 s on 10 cores = 50 CPU seconds of capacity.
        t.add(processes: [proc(1, 110, x), proc(2, 11, c), proc(3, 6.5, h)], apps: [xcode, chrome],
              cores: 10, now: 1005)
        XCTAssertTrue(t.hasData)
        let top = t.top
        XCTAssertEqual(top.map(\.name), ["Xcode", "Google Chrome"])
        XCTAssertEqual(top[0].share, 10.0 / 50, accuracy: 1e-9)
        XCTAssertEqual(top[0].bundleID, "com.apple.dt.Xcode")
        XCTAssertEqual(top[1].share, 2.5 / 50, accuracy: 1e-9)  // main process + helper
    }

    func testAverageCoversTheLastMinute() {
        var t = TopAppsTracker()
        let x = "/Applications/Xcode.app/Contents/MacOS/Xcode"
        var cpu = 0.0
        t.add(processes: [proc(1, cpu, x)], apps: [xcode], cores: 1, now: 0)
        // One busy interval (full core), then 12 idle ones: the busy one leaves the window.
        cpu += 5
        t.add(processes: [proc(1, cpu, x)], apps: [xcode], cores: 1, now: 5)
        XCTAssertEqual(t.top.first?.share ?? 0, 1, accuracy: 1e-9)
        for i in 2...12 {
            t.add(processes: [proc(1, cpu, x)], apps: [xcode], cores: 1, now: Double(i) * 5)
        }
        // 5 s of 60 s.
        XCTAssertEqual(t.top.first?.share ?? 0, 5.0 / 60, accuracy: 1e-9)
        t.add(processes: [proc(1, cpu, x)], apps: [xcode], cores: 1, now: 65)
        XCTAssertEqual(t.top, [], "the busy interval is older than 60 s")
        XCTAssertTrue(t.hasData)
    }

    func testNewProcessCountsAllItsTimeOldUnseenOneNothing() {
        var t = TopAppsTracker()
        let x = "/Applications/Xcode.app/Contents/MacOS/Xcode"
        t.add(processes: [], apps: [xcode], cores: 1, now: 100)
        // pid 7 started after the last sample: all of its 2 s are new. pid 8 started before and
        // was not read then: its 50 s total is not this interval's.
        t.add(processes: [proc(7, 2, x, started: 102), proc(8, 50, x, started: 10)], apps: [xcode],
              cores: 1, now: 105)
        XCTAssertEqual(t.top.first?.share ?? 0, 2.0 / 5, accuracy: 1e-9)
    }

    func testReusedPidIsANewProcess() {
        var t = TopAppsTracker()
        let x = "/Applications/Xcode.app/Contents/MacOS/Xcode"
        t.add(processes: [proc(7, 40, x, started: 1)], apps: [xcode], cores: 1, now: 100)
        // Same pid, another process that started at 103 with 1 s so far: no negative delta.
        t.add(processes: [proc(7, 1, x, started: 103)], apps: [xcode], cores: 1, now: 105)
        XCTAssertEqual(t.top.first?.share ?? 0, 1.0 / 5, accuracy: 1e-9)
    }

    func testBadValuesAndBackwardClockAreSkipped() {
        var t = TopAppsTracker()
        let x = "/Applications/Xcode.app/Contents/MacOS/Xcode"
        t.add(processes: [proc(1, 10, x)], apps: [xcode], cores: 1, now: 100)
        t.add(processes: [proc(1, 5, x)], apps: [xcode], cores: 1, now: 90)
        t.add(processes: [proc(1, .nan, x), proc(2, -1, x, started: 101)], apps: [xcode], cores: 0, now: 105)
        XCTAssertFalse(t.hasData)
        // A delta over the interval's whole capacity is cut to it.
        t.add(processes: [proc(1, 1000, x)], apps: [xcode], cores: 1, now: 105)
        XCTAssertEqual(t.top.first?.share ?? 0, 1, accuracy: 1e-9)
    }

    func testBackgroundProcessesAreNotListed() {
        var t = TopAppsTracker()
        t.add(processes: [proc(1, 0, "/usr/libexec/daemon")], apps: [xcode], cores: 1, now: 0)
        t.add(processes: [proc(1, 5, "/usr/libexec/daemon")], apps: [xcode], cores: 1, now: 5)
        XCTAssertTrue(t.hasData)
        XCTAssertEqual(t.top, [])
    }

    func testQuitAppKeepsItsNameWhileInWindow() {
        var t = TopAppsTracker()
        let x = "/Applications/Xcode.app/Contents/MacOS/Xcode"
        t.add(processes: [proc(1, 0, x)], apps: [xcode], cores: 1, now: 0)
        t.add(processes: [proc(1, 1, x)], apps: [xcode], cores: 1, now: 5)
        t.add(processes: [], apps: [], cores: 1, now: 10)
        XCTAssertEqual(t.top.map(\.name), ["Xcode"])
        XCTAssertEqual(t.top.first?.share ?? 0, 1.0 / 10, accuracy: 1e-9)
    }

    func testRankingLimitsAndTies() {
        var t = TopAppsTracker()
        let names = ["Beta", "Alpha", "Gamma", "Delta", "Eps", "Zeta", "Tiny"]
        let apps = names.map { RegularApp(id: $0, bundleID: "b.\($0)", name: $0, roots: ["/A/\($0).app"]) }
        let paths = names.map { "/A/\($0).app/Contents/MacOS/x" }
        t.add(processes: paths.indices.map { proc(Int32($0), 0, paths[$0]) }, apps: apps, cores: 1, now: 0)
        // 100 s: Beta and Alpha tie; Tiny is under %0,1 (0.04 s of 100 s).
        let cpu: [Double] = [10, 10, 8, 6, 4, 2, 0.04]
        t.add(processes: paths.indices.map { proc(Int32($0), cpu[$0], paths[$0]) }, apps: apps, cores: 1,
              now: 100)
        XCTAssertEqual(t.top.map(\.name), ["Alpha", "Beta", "Gamma", "Delta", "Eps"])
    }

    // MARK: Text and tile

    func testPercentText() {
        XCTAssertEqual(TopAppsTracker.percent(0.0714), "%7,1")
        XCTAssertEqual(TopAppsTracker.percent(0.057), "%5,7")
        XCTAssertEqual(TopAppsTracker.percent(0.001), "%0,1")
        XCTAssertEqual(TopAppsTracker.percent(1), "%100,0")
        XCTAssertEqual(TopAppsTracker.percent(3), "%100,0")
    }

    func testNamesAreCleanedAndCut() {
        XCTAssertEqual(TopAppsTracker.cleanName(" Xcode\n\u{7} "), "Xcode")
        XCTAssertEqual(TopAppsTracker.cleanName(String(repeating: "a", count: 40)).count, 32)
        XCTAssertEqual(TopAppsTracker.cleanName("\n"), "Adsız uygulama")
    }

    func testTileState() {
        XCTAssertEqual(TopAppsTracker.state(apps: nil, title: "En çok CPU"),
                       ControlState(title: "En çok CPU", subtitle: "Veri bekleniyor"))
        XCTAssertEqual(TopAppsTracker.state(apps: [], title: "T"),
                       ControlState(title: "T", subtitle: "CPU kullanan uygulama yok", bars: []))
        let apps = [TopAppUsage(bundleID: "com.apple.dt.Xcode", name: "Xcode", share: 0.07142),
                    TopAppUsage(bundleID: nil, name: "Safari", share: 0.057),
                    TopAppUsage(bundleID: "x", name: "Notes", share: 0.01)]
        let state = TopAppsTracker.state(apps: apps, title: "T") { $0 == "com.apple.dt.Xcode" ? "h1" : nil }
        XCTAssertEqual(state.subtitle, "Xcode %7,1\nSafari %5,7")
        XCTAssertEqual(state.bars, [TileBar(label: "Xcode", value: 0.071, text: "%7,1", iconHash: "h1"),
                                    TileBar(label: "Safari", value: 0.057, text: "%5,7"),
                                    TileBar(label: "Notes", value: 0.01, text: "%1,0")])
        XCTAssertNil(state.value)
        XCTAssertNil(state.series)
    }

    func testBarLimitsApplyOnDecode() throws {
        let json = #"{"label":"\#(String(repeating: "n", count: 40))","value":7,"text":"%1234567890123"}"#
        let bar = try JSONDecoder().decode(TileBar.self, from: Data(json.utf8))
        XCTAssertEqual(bar.label.count, TileBar.maxLabel)
        XCTAssertEqual(bar.value, 1)
        XCTAssertEqual(bar.text.count, TileBar.maxText)
        XCTAssertNil(bar.iconHash)
        XCTAssertEqual(TileBar(label: "a", value: -.infinity, text: "").value, 0)
    }

    func testPatchCarriesAndDeletesBars() throws {
        let bars = [TileBar(label: "Xcode", value: 0.071, text: "%7,1", iconHash: "abc")]
        let patch = ControlStatePatch(diff: ControlState(), ControlState(bars: bars))
        XCTAssertEqual(patch.bars, .set(bars))
        let encoded = try JSONEncoder().encode(patch)
        let decoded = try JSONDecoder().decode(ControlStatePatch.self, from: encoded)
        XCTAssertEqual(ControlState().applying(decoded).bars, bars)
        let data = try JSONEncoder().encode(ControlStatePatch(diff: ControlState(bars: bars), ControlState()))
        XCTAssertEqual(String(decoding: data, as: UTF8.self), #"{"bars":null}"#)
        let back = try JSONDecoder().decode(ControlStatePatch.self, from: data)
        XCTAssertNil(ControlState(bars: bars).applying(back).bars)
    }

    func testSourceNameAndTitle() throws {
        XCTAssertEqual(DashboardSource.macTopApps.rawValue, "mac.topApps")
        XCTAssertEqual(DashboardSource.macTopApps.defaultTitle, "En çok CPU")
        XCTAssertFalse(DashboardSource.macTopApps.isSystemStat, "sampled by its own monitor, every 5 s")
        let control = try JSONDecoder().decode(ControlConfig.self, from: Data(
            #"{"controlID":"top","kind":"key","col":0,"row":0,"rowSpan":2,"show":"mac.topApps"}"#.utf8))
        XCTAssertEqual(control.show, .macTopApps)
    }

    // MARK: Host

    func makeCore() -> HostCore {
        let config = HostConfig(pages: [PageConfig(pageID: "p1", title: "Main", controls: [
            ControlConfig(controlID: "top", kind: .key, col: 0, row: 0, colSpan: 2, rowSpan: 2,
                          show: .macTopApps),
        ])])
        return HostCore(hostID: DeckCrypto.newHostID(), registry: DeviceRegistry(), config: config,
                        grid: Grid(columns: 5, rows: 3),
                        app: AppInfo(name: "DeckHost", version: "0.1.0", build: "1"))
    }

    func testHostStateCarriesBarsWithIcons() {
        let core = makeCore()
        XCTAssertEqual(core.controlStates()["top"]?.subtitle, "Veri bekleniyor")
        XCTAssertNil(core.controlStates()["top"]?.bars)
        core.dashboard.topApps = [TopAppUsage(bundleID: "com.apple.dt.Xcode", name: "Xcode", share: 0.2),
                                  TopAppUsage(bundleID: "com.apple.Safari", name: "Safari", share: 0.1)]
        XCTAssertEqual(core.appsMissingIcons, ["com.apple.dt.Xcode", "com.apple.Safari"])
        let png = Data([0x89, 0x50, 0x4E, 0x47, 1, 2, 3])
        XCTAssertTrue(core.icons.setAppIcon(bundleID: "com.apple.dt.Xcode", png: png))
        XCTAssertEqual(core.appsMissingIcons, ["com.apple.Safari"])
        let state = core.controlStates()["top"]
        XCTAssertEqual(state?.title, "En çok CPU")
        XCTAssertEqual(state?.subtitle, "Xcode %20,0\nSafari %10,0")
        XCTAssertEqual(state?.bars?.map(\.iconHash), [IconStore.hash(png), nil])
        // Nothing on the wire names a path or bundle ID (security.md 5.8).
        let json = String(decoding: try! JSONEncoder().encode(state), as: UTF8.self)
        XCTAssertFalse(json.contains("com.apple"))
    }

    func testNoTopAppsIconsWithoutTheTile() {
        let core = HostCore(hostID: DeckCrypto.newHostID(), registry: DeviceRegistry(),
                            config: HostConfig(pages: [PageConfig(pageID: "p1", title: "Main", controls: [])]),
                            grid: Grid(columns: 5, rows: 3),
                            app: AppInfo(name: "DeckHost", version: "0.1.0", build: "1"))
        core.dashboard.topApps = [TopAppUsage(bundleID: "com.apple.dt.Xcode", name: "Xcode", share: 0.2)]
        XCTAssertEqual(core.appsMissingIcons, [])
    }
}
