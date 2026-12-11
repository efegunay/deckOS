import XCTest
@testable import DeckCore

/// Mac stats tiles (protocol.md 7.6 `mac.*`, `tint`; security.md 5.8).
final class SystemStatsTests: XCTestCase {
    func testCPUUsageFromTicks() throws {
        let a = CPUTicks(user: 100, system: 50, idle: 850, nice: 0)
        let b = CPUTicks(user: 160, system: 70, idle: 1_010, nice: 10)
        let u = try XCTUnwrap(b.usage(since: a))
        XCTAssertEqual(u.busy, 90.0 / 250, accuracy: 1e-9)
        XCTAssertEqual(u.user, 70.0 / 250, accuracy: 1e-9)
        XCTAssertEqual(u.system, 20.0 / 250, accuracy: 1e-9)
        XCTAssertNil(a.usage(since: b), "counters went back")
        XCTAssertNil(a.usage(since: a), "no ticks passed")
    }

    func testNetworkRate() throws {
        let a = NetworkBytes(received: 1_000, sent: 500)
        let b = NetworkBytes(received: 17_000, sent: 1_500)
        let r = try XCTUnwrap(b.rate(since: a, seconds: 2))
        XCTAssertEqual(r.down, 8_000)
        XCTAssertEqual(r.up, 500)
        XCTAssertNil(a.rate(since: b, seconds: 2), "interface went away: no negative rate")
        XCTAssertNil(b.rate(since: a, seconds: 0))
    }

    func testWindowKeepsTwoMinutes() {
        var s = SystemStats()
        for i in 0..<100 { s.addCPU(busy: Double(i) / 100, user: 0, system: 0) }
        XCTAssertEqual(s.cpu.count, SystemStats.window)
        XCTAssertEqual(s.cpu.last, 0.99)
        s.addCPU(busy: .nan, user: 0, system: 0)
        XCTAssertEqual(s.cpu.count, SystemStats.window, "non-finite dropped")
        s.addCPU(busy: 7, user: 0, system: 0)
        XCTAssertEqual(s.cpu.last, 1, "clamped")
    }

    func testTiles() {
        var s = SystemStats()
        XCTAssertEqual(s.state(for: .macCPU, title: "CPU"), ControlState(title: "CPU", subtitle: "Waiting for data"))
        XCTAssertEqual(s.state(for: .macGPU, title: "GPU").subtitle, "Waiting for data", "not asked yet")
        s.gpuNotReported()
        XCTAssertEqual(s.state(for: .macGPU, title: "GPU").subtitle, "No data\nThis Mac does not report GPU usage")
        s.addCPU(busy: 0.1, user: 0.06, system: 0.04)
        XCTAssertNil(s.state(for: .macCPU, title: "CPU").series, "one point is no chart")
        s.addCPU(busy: 0.14, user: 0.09, system: 0.05)
        let cpu = s.state(for: .macCPU, title: "CPU")
        XCTAssertEqual(cpu.subtitle, "14%\nUser 9% · System 5%")
        XCTAssertEqual(cpu.series, [0.1, 0.14])
        XCTAssertEqual(cpu.tint, .green)

        s.addGPU(percent: 6)
        s.addGPU(percent: 250)
        XCTAssertEqual(s.state(for: .macGPU, title: "GPU").series, [0.06, 1])

        let gib = 1_073_741_824.0
        s.addMemory(used: 16 * gib, total: 64 * gib)
        s.addMemory(used: 21.2 * gib, total: 64 * gib)
        let mem = s.state(for: .macMemory, title: "Memory")
        XCTAssertEqual(mem.subtitle, "21.2 GB\nof 64.0 GB", "binary GB like Activity Monitor")
        XCTAssertEqual(mem.series, [0.25, 0.331])
        XCTAssertEqual(mem.tint, .blue)

        s.addNetwork(down: 4_000_000, up: 1_000)
        s.addNetwork(down: 7_900_000, up: 245_000)
        let net = s.state(for: .macNetwork, title: "Network")
        XCTAssertEqual(net.subtitle, "↓ 7.9 MB/s\n↑ 245 KB/s")
        XCTAssertEqual(net.series?.last, 1, "scaled to the window's peak")
    }

    func testFormats() {
        XCTAssertEqual(SystemStats.rate(850), "850 B/s")
        XCTAssertEqual(SystemStats.rate(1_200_000_000), "1.2 GB/s")
        XCTAssertEqual(SystemStats.memory(128 * 1_073_741_824), "128 GB")
    }

    func testTintCodingAndHostTile() throws {
        XCTAssertEqual(try JSONDecoder().decode([TileTint].self, from: Data(#"["blue","neon"]"#.utf8)), [.blue, .orange])
        let core = HostCore(hostID: DeckCrypto.newHostID(), registry: DeviceRegistry(), config: HostConfig(pages: [
            PageConfig(pageID: "pano", title: "Dashboard", controls: [
                ControlConfig(controlID: "cpu", kind: .key, col: 0, row: 0, show: .macCPU),
            ]),
        ]), grid: Grid(columns: 5, rows: 3), app: AppInfo(name: "DeckHost", version: "0", build: "0"))
        core.dashboard.system.addCPU(busy: 0.2, user: 0.1, system: 0.1)
        core.dashboard.system.addCPU(busy: 0.3, user: 0.2, system: 0.1)
        let s = core.controlStates()["cpu"]
        XCTAssertEqual(s?.title, "CPU")
        XCTAssertEqual(s?.tint, .green)
        let patch = ControlStatePatch(diff: ControlState(title: "CPU"), s!)
        let back = try JSONDecoder().decode(ControlStatePatch.self, from: JSONEncoder().encode(patch))
        XCTAssertEqual(ControlState(title: "CPU").applying(back), s)
        XCTAssertTrue(DashboardSource.macNetwork.isSystemStat)
        XCTAssertFalse(DashboardSource.weather.isSystemStat)
    }
}
