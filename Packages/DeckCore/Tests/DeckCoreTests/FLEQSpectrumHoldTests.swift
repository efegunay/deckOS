import XCTest
@testable import DeckCore

/// The EQ page asks for FL Studio's spectrum by holding its header (protocol.md 7.5, 9.2 `spectrum.*`,
/// security.md 8): only while held, on the FL Studio page, with FL Studio answering, and not over VPN.
extension MixrTests {
    private func eqCore() throws -> HostCore {
        let base = HostConfig(pages: [PageConfig(pageID: "home", title: "Home", controls: [])])
        let core = HostCore(hostID: DeckCrypto.newHostID(), registry: DeviceRegistry(),
                            config: try base.applying(.addTemplate(.flStudioMixer), grid: grid),
                            grid: grid, app: app, supportedActions: [.midiCC])
        let proQ = FLPluginTarget(index: 1, slot: 0)
        let words = FLStudioPluginTests.header(proQ, "Pro-Q 4", named: 600)
            + FLStudioEQTests.band(proQ, 0, [0.5, 0.6, 0.5, 0, 0.2, 0.5])
        XCTAssertTrue(core.receiveFLStudio(words, now: 1))
        return core
    }

    func testEQHeaderHeldOnTheFLPageAsksForTheSpectrum() throws {
        let core = try eqCore()
        let header = DynamicSlot.flStudioPlugin(.eqHeader).controlID
        let (host, remote) = connected(core)
        let flPage = try XCTUnwrap(core.config.pages.first { $0.dynamic == .flStudio }?.pageID)

        deliver(remote.press(controlID: header, event: .down, t: 1), to: host, remote)
        XCTAssertFalse(host.holdsSpectrumKey, "another page is shown")
        deliver(remote.press(controlID: header, event: .up, t: 1), to: host, remote)

        deliver(remote.requestPage(PageRequestBody(pageID: flPage)), to: host, remote)
        XCTAssertEqual(host.shownPageID, flPage)
        XCTAssertFalse(host.holdsSpectrumKey)
        deliver(remote.press(controlID: header, event: .down, t: 2), to: host, remote)
        XCTAssertTrue(host.holdsSpectrumKey)

        // Frames reach this connection as the header's levels.
        core.mixr = MixrState(connected: true, apps: [
            MixrApp(appID: "fl", name: "FL Studio", bundleID: FLStudioMixer.bundleID, volume: 1, muted: false)])
        XCTAssertTrue(core.receiveFLSpectrum(appID: "fl", levels: Array(repeating: 255, count: 48), now: 2))
        let view = deliver([], to: host, remote, hostFirst: host.flStudioChanged())
        XCTAssertEqual(view?.states[header]?.levels?.count, 48)

        deliver(remote.press(controlID: header, event: .up, t: 3), to: host, remote)
        XCTAssertFalse(host.holdsSpectrumKey)
        deliver(remote.press(controlID: header, event: .down, t: 4), to: host, remote)
        deliver(remote.press(controlID: header, event: .cancel, t: 4), to: host, remote)
        XCTAssertFalse(host.holdsSpectrumKey, "cancel ends it")
        deliver(remote.press(controlID: header, event: .down, t: 5), to: host, remote)
        XCTAssertTrue(host.holdsSpectrumKey)
        _ = host.transportClosed()
        XCTAssertFalse(host.holdsSpectrumKey, "a closed connection ends it")
    }

    /// The hold is not a pressed key: page swipes still work and a config change keeps it.
    func testSpectrumHoldDoesNotBlockPagesOrEndOnConfigChange() throws {
        let core = try eqCore()
        let header = DynamicSlot.flStudioPlugin(.eqHeader).controlID
        let (host, remote) = connected(core)
        let flPage = try XCTUnwrap(core.config.pages.first { $0.dynamic == .flStudio }?.pageID)
        deliver(remote.requestPage(PageRequestBody(pageID: flPage)), to: host, remote)
        deliver(remote.press(controlID: header, event: .down, t: 2), to: host, remote)
        XCTAssertTrue(host.holdsSpectrumKey)

        _ = host.hostChanged(previous: core.config)
        XCTAssertTrue(host.holdsSpectrumKey, "a config change keeps it")

        deliver(remote.requestPage(PageRequestBody(pageID: "home")), to: host, remote)
        XCTAssertEqual(host.shownPageID, "home", "the hold does not block a page swipe")
        XCTAssertFalse(host.holdsSpectrumKey, "another page is shown")
        deliver(remote.requestPage(PageRequestBody(pageID: flPage)), to: host, remote)
        XCTAssertTrue(host.holdsSpectrumKey, "back on the page while still held")
    }
}

/// FL Studio's spectrum from Mixr (protocol.md 9.2 `spectrum.*`).
final class FLEQSpectrumTests: XCTestCase {
    func testPointsAreBandCentresWithProQsTilt() {
        let p = FLEQSpectrum.points(Array(repeating: 1, count: 48))
        XCTAssertEqual(p.count, 48)
        XCTAssertEqual(p[0].hz, 20 * pow(1000, 0.5 / 48), accuracy: 1e-9)
        XCTAssertLessThan(p[47].hz, 20000)
        // Full scale at 1 kHz is 0 dB; an octave up is +4.5.
        let flat = FLEQSpectrum.points([1])
        XCTAssertEqual(flat[0].hz, (20.0 * 20000).squareRoot(), accuracy: 1e-9)
        XCTAssertEqual(flat[0].db, 4.5 * log2(flat[0].hz / 1000), accuracy: 1e-9)
        XCTAssertEqual(FLEQSpectrum.points([0])[0].db, -90 + 4.5 * log2(flat[0].hz / 1000), accuracy: 1e-9)
        XCTAssertEqual(FLEQSpectrum.points([7])[0].db, flat[0].db, "clamped")
    }

    func testMixrFrameIsCheckedAndKeptOnlyForFLStudio() {
        func line(_ levels: [Int], app: String = "com.image-line.flstudio") -> Data {
            Data(#"{"type":"spectrum.frame","body":{"appID":"\#(app)","levels":\#(levels)}}"#.utf8)
        }
        let ok = Array(repeating: 128, count: 48)
        XCTAssertEqual(MixrMessage.decode(line(ok)), .spectrumFrame(appID: "com.image-line.flstudio", levels: ok))
        XCTAssertEqual(MixrMessage.decode(line([1, 2])), .other(re: nil), "wrong count")
        XCTAssertEqual(MixrMessage.decode(line(Array(repeating: 256, count: 48))), .other(re: nil), "out of range")
        XCTAssertEqual(MixrMessage.decode(line(Array(repeating: -1, count: 48))), .other(re: nil))

        let grid = Grid(columns: 5, rows: 3)
        let base = HostConfig(pages: [PageConfig(pageID: "home", title: "Home", controls: [])])
        let core = HostCore(hostID: "h", registry: DeviceRegistry(), config: base, grid: grid,
                            app: AppInfo(name: "t", version: "1", build: "1"), supportedActions: [.midiCC])
        XCTAssertFalse(core.receiveFLSpectrum(appID: "com.image-line.flstudio", levels: ok, now: 1),
                       "FL Studio is not playing in Mixr")
        core.mixr = MixrState(connected: true, apps: [
            MixrApp(appID: "com.image-line.flstudio", name: "FL Studio", bundleID: FLStudioMixer.bundleID,
                    volume: 1, muted: false),
            MixrApp(appID: "com.apple.Music", name: "Music", bundleID: "com.apple.Music", volume: 1, muted: false),
        ])
        XCTAssertEqual(core.flStudioMixrAppID, "com.image-line.flstudio")
        XCTAssertFalse(core.receiveFLSpectrum(appID: "com.apple.Music", levels: ok, now: 1), "only FL Studio's")
        XCTAssertTrue(core.receiveFLSpectrum(appID: "com.image-line.flstudio", levels: ok, now: 1))
        XCTAssertEqual(core.flStudio.spectrum?.first ?? 0, 128.0 / 255, accuracy: 1e-9)
        XCTAssertFalse(core.expireFLSpectrum(now: 1.5))
        XCTAssertTrue(core.expireFLSpectrum(now: 2))
        XCTAssertNil(core.flStudio.spectrum)
    }

    func testSpectrumRequestsAreBounded() throws {
        let line = MixrRequest.spectrumStart(appID: "a", leaseSeconds: 60).line(id: 3)
        let json = try XCTUnwrap(try JSONSerialization.jsonObject(with: line.dropLast()) as? [String: Any])
        XCTAssertEqual(json["type"] as? String, "spectrum.start")
        XCTAssertEqual((json["body"] as? [String: Any])?["leaseSeconds"] as? Double, 10, "Mixr's cap")
        XCTAssertEqual(MixrRequest.spectrumStop.type, "spectrum.stop")
    }
}
