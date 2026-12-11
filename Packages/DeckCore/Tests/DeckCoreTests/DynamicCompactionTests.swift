import XCTest
@testable import DeckCore

/// Apps and Audio slots compact when an app leaves (protocol.md 7.5).
final class DynamicCompactionTests: XCTestCase {
    let grid = Grid(columns: 5, rows: 3)

    func app(_ pid: Int32, _ name: String) -> RunningApp {
        RunningApp(pid: pid, bundleID: "com.test.\(name)", name: name)
    }

    func audio(_ name: String) -> MixrApp {
        MixrApp(appID: "com.test.\(name)", name: name, bundleID: "com.test.\(name)",
                volume: 0.5, muted: false)
    }

    func makeCore() -> HostCore {
        let config = HostConfig(pages: [
            PageConfig(pageID: "apps", title: "Apps", controls: [], dynamic: .apps),
            PageConfig(pageID: "audio", title: "Audio", controls: [], dynamic: .audio),
        ])
        return HostCore(hostID: DeckCrypto.newHostID(), registry: DeviceRegistry(), config: config,
                        grid: grid,
                        app: AppInfo(name: "DeckHost", version: "0", build: "0"),
                        supportedActions: HostCore.mixrActions)
    }

    func titles(_ core: HostCore, _ slots: [DynamicSlot]) -> [String?] {
        slots.map { slot in
            let control = core.dynamicControl(slot, view: DynamicView())
            return control.state.hidden == true ? nil : control.state.title
        }
    }

    func testCompactingSlotsMoveUpInOrderAndAppendNewItems() {
        var s = StickySlots<String>(compacting: true)
        s.update(["a", "b", "c", "d"])
        s.update(["a", "c", "d"])
        XCTAssertEqual(s.slots, ["a", "c", "d"], "no hole; later items move up in order")
        s.update(["e", "d", "a", "c"])
        XCTAssertEqual(s.slots, ["a", "c", "d", "e"], "kept items keep their order, new go to the end")
        s.update(["e"])
        XCTAssertEqual(s.slots, ["e"])
        s.update([])
        XCTAssertEqual(s.slots, [])
    }

    func testDefaultSlotsStillKeepHoles() {
        var s = StickySlots<String>()
        s.update(["a", "b", "c"])
        s.update(["a", "c"])
        XCTAssertEqual(s.slots, ["a", nil, "c"])
    }

    func testQuittingAnAppShiftsTheOthersUp() {
        let core = makeCore()
        let a = app(1, "A"), b = app(2, "B"), c = app(3, "C"), d = app(4, "D")
        core.desktop = DesktopState(apps: [a, b, c, d], displays: [])
        let slots = (0..<5).map { DynamicSlot.app($0) }
        XCTAssertEqual(titles(core, slots), ["A", "B", "C", "D", nil])

        core.desktop.apps = [a, c, d]
        XCTAssertEqual(core.appSlots.slots, [1, 3, 4])
        XCTAssertEqual(titles(core, slots), ["A", "C", "D", nil, nil],
                       "B's slot is filled, empties at the end")

        core.desktop.apps = [app(5, "E"), a, c, d]
        XCTAssertEqual(titles(core, slots), ["A", "C", "D", "E", nil], "a new app goes after the last one")
    }

    func testAudioColumnsShiftWhenAnAppStops() {
        let core = makeCore()
        let names = ["A", "B", "C"]
        core.desktop = DesktopState(apps: [], displays: [])
        core.mixr = MixrState(connected: true, apps: names.map(audio),
                              output: MixrOutput(name: "Speakers", volume: 0.5, muted: false,
                                                 canSetVolume: true, canMute: true))
        let columns = (0..<3).map { DynamicSlot.audioVolume($0) }
        XCTAssertEqual(titles(core, columns), ["A", "B", "C"])

        core.mixr.apps = [audio("A"), audio("C")]
        XCTAssertEqual(core.audioSlots.slots, ["com.test.A", "com.test.C"])
        XCTAssertEqual(titles(core, columns), ["A", "C", nil], "C moves into B's column")
    }
}
