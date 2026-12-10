import XCTest
@testable import DeckCore

/// App icons (protocol.md 7.4): host store, `icon.request` answers and limits, remote checks.
final class IconTests: XCTestCase {
    let grid = Grid(columns: 5, rows: 3)
    let safari = RunningApp(pid: 101, bundleID: "com.apple.Safari", name: "Safari")
    let music = RunningApp(pid: 102, bundleID: "com.apple.Music", name: "Müzik")
    let png = Data([0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A]) + Data("safari-png-bytes".utf8)

    func config() -> HostConfig {
        HostConfig(pages: [
            PageConfig(pageID: "main", title: "Ana", controls: [
                ControlConfig(controlID: "safari", kind: .key, col: 0, row: 0, title: "Safari",
                              action: .openApp(bundleID: "com.apple.Safari")),
                ControlConfig(controlID: "notes", kind: .key, col: 1, row: 0, title: "Notlar",
                              action: .openApp(bundleID: "com.apple.Notes")),
                ControlConfig(controlID: "lock", kind: .key, col: 2, row: 0, title: "Kilit",
                              action: .system(.lockScreen)),
            ]),
            PageConfig(pageID: "apps", title: "Uygulamalar", controls: [], dynamic: .apps),
        ])
    }

    func makeCore() -> HostCore {
        let core = HostCore(hostID: DeckCrypto.newHostID(), registry: DeviceRegistry(), config: config(), grid: grid,
                            app: AppInfo(name: "DeckHost", version: "0", build: "0"),
                            supportedActions: [.openApp, .system])
        core.desktop = DesktopState(apps: [safari, music], displays: [])
        return core
    }

    func connected(_ core: HostCore) -> (HostConnection, RemoteSession) {
        let signer = SoftwareDeviceSigner()
        core.registryAddForTests(signer)
        let cb = DeckCrypto.randomBytes(32)
        let host = HostConnection(core: core, channelBinding: cb, address: "192.168.1.5", now: 0)
        let remote = RemoteSession(mode: .connect(hostID: core.hostID), signer: signer, channelBinding: cb,
                                   app: AppInfo(name: "DeckRemote", version: "0", build: "0"),
                                   device: DeviceInfo(kind: "ipad", name: "iPad"), now: 0)
        _ = deliver(remote.start(), host, remote)
        XCTAssertTrue(remote.isAuthenticated)
        return (host, remote)
    }

    /// Runs frames both ways until quiet; returns what the remote output (other than sends)
    /// and every message the host sent.
    @discardableResult
    func deliver(_ start: [RemoteOutput], _ host: HostConnection, _ remote: RemoteSession, now: Double = 1)
        -> (remote: [RemoteOutput], sent: [Message]) {
        var toHost: [Data] = [], toRemote: [Data] = []
        var remoteOut: [RemoteOutput] = []
        var sent: [Message] = []
        func takeRemote(_ outs: [RemoteOutput]) {
            for o in outs {
                if case .send(let d) = o { toHost.append(d) } else { remoteOut.append(o) }
            }
        }
        func takeHost(_ outs: [HostOutput]) {
            for case .send(let d) in outs {
                toRemote.append(d)
                if let m = try? WireCoding.decode(d).message { sent.append(m) }
            }
        }
        takeRemote(start)
        while !toHost.isEmpty || !toRemote.isEmpty {
            if !toHost.isEmpty { takeHost(host.receive(toHost.removeFirst(), now: now)) }
            if !toRemote.isEmpty { takeRemote(remote.receive(toRemote.removeFirst(), now: now)) }
        }
        return (remoteOut, sent)
    }

    func hexHash(_ i: Int) -> String {
        let hex = String(i, radix: 16)
        return String(repeating: "0", count: 64 - hex.count) + hex
    }

    // MARK: Store

    func testStoreHashesAndLimitsIcons() {
        var store = IconStore()
        XCTAssertEqual(IconStore.hash(Data("abc".utf8)),
                       "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad")
        XCTAssertTrue(store.setAppIcon(bundleID: "a", png: png))
        let h = IconStore.hash(png)
        XCTAssertEqual(store.iconHash(bundleID: "a"), h)
        XCTAssertEqual(store.data(h), png)
        XCTAssertNil(store.iconHash(bundleID: nil))
        // Empty and oversized icons are refused.
        XCTAssertFalse(store.setAppIcon(bundleID: "b", png: Data()))
        XCTAssertFalse(store.setAppIcon(bundleID: "b", png: Data(count: Limits.iconMaxBytes + 1)))
        XCTAssertFalse(store.hasAppIcon("b"))
        // A new icon for the same app drops the old bytes.
        let other = Data("new".utf8)
        XCTAssertTrue(store.setAppIcon(bundleID: "a", png: other))
        XCTAssertNil(store.data(h))
        XCTAssertEqual(store.data(IconStore.hash(other)), other)
    }

    func testStoreIsBounded() {
        var store = IconStore()
        for i in 0..<IconStore.maxAppIcons {
            XCTAssertTrue(store.setAppIcon(bundleID: "app\(i)", png: Data("\(i)".utf8)))
        }
        XCTAssertFalse(store.setAppIcon(bundleID: "one-more", png: Data("x".utf8)))
        // Replacing an existing app's icon still works when full.
        XCTAssertTrue(store.setAppIcon(bundleID: "app0", png: Data("y".utf8)))
    }

    // MARK: States

    func testAppKeysAndDynamicAppsCarryIconHash() {
        let core = makeCore()
        XCTAssertEqual(core.appsMissingIcons, ["com.apple.Safari", "com.apple.Notes", "com.apple.Music"])
        core.icons.setAppIcon(bundleID: "com.apple.Safari", png: png)
        let h = IconStore.hash(png)
        XCTAssertEqual(core.appsMissingIcons, ["com.apple.Notes", "com.apple.Music"])
        let states = core.controlStates()
        XCTAssertEqual(states["safari"]?.iconHash, h)
        XCTAssertNil(states["notes"]?.iconHash)
        XCTAssertNil(states["lock"]?.iconHash)
        // The apps page slot of Safari shows the same icon; Music has none yet.
        XCTAssertEqual(states[DynamicSlot.app(0).controlID]?.iconHash, h)
        XCTAssertNil(states[DynamicSlot.app(1).controlID]?.iconHash)
    }

    func testNewIconGoesOutAsStatePatch() {
        let core = makeCore()
        let (host, remote) = connected(core)
        XCTAssertNil(remote.view?.states["safari"]?.iconHash)
        core.icons.setAppIcon(bundleID: "com.apple.Safari", png: png)
        for case .send(let d) in host.statesChanged() { _ = remote.receive(d, now: 1) }
        XCTAssertEqual(remote.view?.states["safari"]?.iconHash, IconStore.hash(png))
    }

    // MARK: icon.request

    func testRemoteGetsCheckedIconAndSkipsUnknownOnes() {
        let core = makeCore()
        core.icons.setAppIcon(bundleID: "com.apple.Safari", png: png)
        let (host, remote) = connected(core)
        let known = IconStore.hash(png)
        let unknown = String(repeating: "a", count: 64)
        let r = deliver(remote.requestIcons([unknown, known, known, "not-a-hash"]), host, remote)
        let requests = r.sent.compactMap { m -> Bool? in if case .iconData = m { return true } else { return nil } }
        XCTAssertEqual(requests.count, 1)
        XCTAssertTrue(r.remote.contains(.icon(hash: known, png: png)))
        XCTAssertEqual(r.remote.last, .iconsIdle)
        // The unknown_icon answer is not reported as a host error (not an action failure).
        XCTAssertFalse(r.remote.contains { if case .hostError = $0 { return true } else { return false } })
        // Unknown hashes are not asked for again on this connection; known ones still can be.
        XCTAssertEqual(remote.requestIcons([unknown]), [])
        XCTAssertFalse(remote.requestIcons([known]).isEmpty)
    }

    func testOneOpenRequestAndSixteenHashes() throws {
        let core = makeCore()
        let (_, remote) = connected(core)
        let hashes = (0..<20).map { hexHash($0) }
        let first = remote.requestIcons(hashes)
        XCTAssertEqual(first.count, 1)
        guard case .send(let d)? = first.first, case .iconRequest(let body) = try WireCoding.decode(d).message else {
            return XCTFail("no icon.request")
        }
        XCTAssertEqual(body.hashes.count, Limits.iconHashesPerRequest)
        // A second request waits until every hash of the first is answered.
        XCTAssertEqual(remote.requestIcons(hashes), [])
    }

    func testRemoteDropsBytesThatDoNotMatchTheHash() {
        var fetcher = IconFetcher()
        let h = IconStore.hash(png)
        fetcher.opened(id: 7, hashes: [h])
        let wrong = IconDataBody(hash: h, mime: "image/png", data: Data("other".utf8).base64EncodedString())
        XCTAssertNil(fetcher.received(wrong, re: 7))
        XCTAssertTrue(fetcher.isIdle)
        XCTAssertTrue(fetcher.unavailable.contains(h))

        fetcher = IconFetcher()
        fetcher.opened(id: 8, hashes: [h])
        // Not the open request, or another type: ignored or dropped.
        XCTAssertNil(fetcher.received(IconDataBody(hash: h, mime: "image/png", data: png.base64EncodedString()), re: 9))
        XCTAssertFalse(fetcher.isIdle)
        XCTAssertNil(fetcher.received(IconDataBody(hash: h, mime: "image/svg+xml", data: png.base64EncodedString()),
                                      re: 8))
        XCTAssertTrue(fetcher.isIdle)

        fetcher = IconFetcher()
        fetcher.opened(id: 10, hashes: [h])
        XCTAssertEqual(fetcher.received(IconDataBody(hash: h, mime: "image/png", data: png.base64EncodedString()),
                                        re: 10), png)
        XCTAssertFalse(fetcher.unavailable.contains(h))
    }

    func testNonPNGBytesAndStrayAnswersCloseTheRequest() {
        var fetcher = IconFetcher()
        let text = Data("not a png".utf8)
        let h = IconStore.hash(text)
        fetcher.opened(id: 3, hashes: [h])
        XCTAssertNil(fetcher.received(IconDataBody(hash: h, mime: "image/png", data: text.base64EncodedString()),
                                      re: 3))
        XCTAssertTrue(fetcher.unavailable.contains(h))
        // An answer for a hash not asked for still closes the request.
        fetcher = IconFetcher()
        fetcher.opened(id: 4, hashes: [IconStore.hash(png)])
        XCTAssertNil(fetcher.received(IconDataBody(hash: h, mime: "image/png", data: ""), re: 4))
        XCTAssertTrue(fetcher.isIdle)
    }

    func testAppMenuTitleCarriesIcon() {
        let core = makeCore()
        core.icons.setAppIcon(bundleID: "com.apple.Safari", png: png)
        var v = DynamicView()
        v.appMenuTarget = safari
        XCTAssertEqual(core.dynamicControl(.appMenuTitle, view: v).state.iconHash, IconStore.hash(png))
        v.appMenuTarget = music
        XCTAssertNil(core.dynamicControl(.appMenuTitle, view: v).state.iconHash)
    }

    func testHostRateLimitsIconBytesPerMinute() throws {
        let core = makeCore()
        let big = Limits.iconMaxBytes
        let perMinute = Limits.iconBytesPerMinutePerConnection / big
        var hashes: [String] = []
        for i in 0...perMinute {
            var data = Data(count: big)
            data[0] = UInt8(i % 256)
            data[1] = UInt8(i / 256)
            XCTAssertTrue(core.icons.setAppIcon(bundleID: "app\(i)", png: data))
            hashes.append(IconStore.hash(data))
        }
        let (host, _) = connected(core)
        func ask(_ batch: [String], id: Int, now: Double) throws -> (data: Int, limited: Int) {
            let frame = try WireCoding.encode(Envelope(id: id, .iconRequest(IconRequestBody(hashes: batch))))
            var counts = (data: 0, limited: 0)
            for case .send(let d) in host.receive(frame, now: now) {
                let e = try WireCoding.decode(d)
                XCTAssertEqual(e.re, id)
                switch e.message {
                case .iconData: counts.data += 1
                case .error(let b) where b.code == .rateLimited: counts.limited += 1
                default: XCTFail("unexpected \(e.message)")
                }
            }
            return counts
        }
        var sent = 0, limited = 0, id = 100
        for start in stride(from: 0, to: hashes.count, by: 16) {
            let r = try ask(Array(hashes[start..<min(start + 16, hashes.count)]), id: id, now: 10)
            sent += r.data
            limited += r.limited
            id += 1
        }
        XCTAssertEqual(sent, perMinute)
        XCTAssertEqual(limited, 1)
        // A minute later the budget is back.
        XCTAssertEqual(try ask([hashes[0]], id: id, now: 71).data, 1)
    }

    func testTooManyHashesIsABadMessage() throws {
        let core = makeCore()
        let (host, _) = connected(core)
        let frame = try WireCoding.encode(Envelope(id: 5, .iconRequest(IconRequestBody(
            hashes: (0..<17).map { hexHash($0) }))))
        let out = host.receive(frame, now: 1)
        XCTAssertEqual(out.count, 1)
        guard case .send(let d)? = out.first, case .error(let b) = try WireCoding.decode(d).message else {
            return XCTFail("no error")
        }
        XCTAssertEqual(b.code, .badMessage)
    }
}
