import XCTest
@testable import DeckCore

/// Now Playing card (protocol.md 6.1 `part`, 7.6 `media`; security.md 5.6).
final class NowPlayingTests: XCTestCase {
    let grid = Grid(columns: 5, rows: 3)
    let app = AppInfo(name: "DeckHost", version: "0", build: "0")
    let u = "\u{1F}"

    func line(_ fields: String...) -> String { fields.joined(separator: u) + "\n" }

    // MARK: Reading the script output

    func testParsePlayingTrack() {
        let s = NowPlayingSample.parse(app: .music, output: line("playing", "Gece Yarısı", "Liman", "Albüm",
                                                                  "214500", "160250"))
        XCTAssertEqual(s, NowPlayingSample(app: .music, status: .playing, title: "Gece Yarısı", artist: "Liman",
                                           album: "Albüm", duration: 214.5, position: 160.25))
    }

    func testParseStateOnlyAndOff() {
        XCTAssertEqual(NowPlayingSample.parse(app: .spotify, output: "stopped\n"),
                       NowPlayingSample(app: .spotify, status: .stopped))
        XCTAssertEqual(NowPlayingSample.parse(app: .spotify, output: "off\n"),
                       NowPlayingSample(app: .spotify, status: .off))
        XCTAssertEqual(NowPlayingSample.parse(app: .music, output: "paused"),
                       NowPlayingSample(app: .music, status: .paused), "no readable track: no title")
        XCTAssertEqual(NowPlayingSample.parse(app: .music, output: line("fast forwarding", "A", "", "", "1000", "0"))?
                        .status, .paused)
    }

    func testParseRejectsGarbage() {
        XCTAssertNil(NowPlayingSample.parse(app: .music, output: "launching\n"))
        XCTAssertNil(NowPlayingSample.parse(app: .music, output: line("playing", "A", "B")), "wrong field count")
        XCTAssertNil(NowPlayingSample.parse(app: .music, output: line("stopped", "A", "B", "C", "1", "2")))
        let big = line("playing", String(repeating: "x", count: 5000), "", "", "1", "1")
        XCTAssertNil(NowPlayingSample.parse(app: .music, output: big), "over maxOutputBytes")
        // A title with the separator in it shifts the fields: unreadable, not misread.
        XCTAssertNil(NowPlayingSample.parse(app: .music, output: line("playing", "A\(u)B", "C", "D", "1", "2")))
    }

    func testParseCleansTextAndNumbers() throws {
        let long = String(repeating: "ş", count: 200)
        let s = try XCTUnwrap(NowPlayingSample.parse(app: .music, output: line(
            "playing", "  Bir\u{7}Şarkı\r ", long, "   ", "-5", "99999999999999")))
        XCTAssertEqual(s.title, "BirŞarkı")
        XCTAssertEqual(s.artist?.count, NowPlayingSample.maxTextLength)
        XCTAssertNil(s.album, "blank text is left out")
        XCTAssertNil(s.duration, "a sign is not a whole millisecond count")
        XCTAssertNil(s.position, "over 12 digits is garbage")
        let noTitle = NowPlayingSample.parse(app: .music, output: line("playing", " ", "A", "B", "1000", "0"))
        XCTAssertEqual(noTitle, NowPlayingSample(app: .music, status: .playing))
        let clamped = NowPlayingSample.parse(app: .music, output: line("playing", "A", "", "", "10000", "25000"))
        XCTAssertEqual(clamped?.position, 10, "position never past duration")
        XCTAssertNil(NowPlayingSample.parse(app: .music, output: line("playing", "A", "", "", "1.5", "0"))?.duration)
    }

    // MARK: Fixed scripts and artwork (K3)

    func testScriptsAreFixedAndNeverLaunchTheApp() {
        for app in PlaybackApp.allCases {
            let scripts = [app.nowPlayingScript, app.artworkScript] + MediaPart.allCases.map(app.commandScript)
            for script in scripts {
                XCTAssertTrue(script.hasPrefix("if application id \"\(app.rawValue)\" is running then"), script)
            }
        }
        XCTAssertTrue(PlaybackApp.music.commandScript(.previous).contains("to back track"))
        XCTAssertTrue(PlaybackApp.spotify.commandScript(.previous).contains("to previous track"))
        XCTAssertTrue(PlaybackApp.spotify.nowPlayingScript.contains("(duration of t) * 1)"), "Spotify gives ms")
        XCTAssertTrue(PlaybackApp.music.nowPlayingScript.contains("(duration of t) * 1000)"))
    }

    func testArtworkRawDataAndURL() {
        XCTAssertEqual(NowPlayingArtwork.rawData(fromScriptOutput: "«data JPEGFFD8ff00»\n"),
                       Data([0xFF, 0xD8, 0xFF, 0x00]))
        XCTAssertNil(NowPlayingArtwork.rawData(fromScriptOutput: "«data JPEGFFD»"), "odd hex")
        XCTAssertNil(NowPlayingArtwork.rawData(fromScriptOutput: "«data JPEGZZ»"))
        XCTAssertNil(NowPlayingArtwork.rawData(fromScriptOutput: "missing value"))
        XCTAssertNil(NowPlayingArtwork.rawData(fromScriptOutput: "«data JPEG»"))
        let tooBig = "«data JPEG" + String(repeating: "00", count: NowPlayingArtwork.maxBytes + 1) + "»"
        XCTAssertNil(NowPlayingArtwork.rawData(fromScriptOutput: tooBig))

        XCTAssertEqual(NowPlayingArtwork.url(fromScriptOutput: "https://i.scdn.co/image/ab67616d\n")?.absoluteString,
                       "https://i.scdn.co/image/ab67616d")
        for bad in ["http://i.scdn.co/image/x", "https://i.scdn.co.evil.com/x", "https://evil.com/i.scdn.co",
                    "https://user@i.scdn.co/x", "https://i.scdn.co:8443/x", "file:///etc/passwd", ""] {
            XCTAssertNil(NowPlayingArtwork.url(fromScriptOutput: bad), bad)
        }
    }

    func testIconStoreKeepsOnlyTheNewestArtworks() {
        var store = IconStore()
        XCTAssertTrue(store.setAppIcon(bundleID: "com.apple.Music", png: Data([1])))
        XCTAssertNotNil(store.setArtwork(png: Data([1])), "same bytes as an app icon")
        let hashes = (2...6).compactMap { store.setArtwork(png: Data([UInt8($0)])) }
        XCTAssertEqual(hashes.count, 5)
        XCTAssertNil(store.data(hashes[0]), "oldest cover dropped")
        for h in hashes.dropFirst() { XCTAssertNotNil(store.data(h)) }
        XCTAssertNotNil(store.iconHash(bundleID: "com.apple.Music").flatMap(store.data),
                        "a dropped cover never removes an app icon with the same bytes")
        XCTAssertNil(store.setArtwork(png: Data()))
        XCTAssertNil(store.setArtwork(png: Data(count: Limits.iconMaxBytes + 1)))
    }

    // MARK: Tracker: which app, position anchor

    func sample(_ app: PlaybackApp = .music, _ status: PlayerStatus = .playing, title: String = "A",
                duration: Double? = 200, position: Double? = 10) -> NowPlayingSample {
        NowPlayingSample(app: app, status: status, title: title, artist: "X", duration: duration, position: position)
    }

    func testAnchorMovesOnlyOnChangeOrDrift() throws {
        var t = NowPlayingTracker()
        XCTAssertTrue(t.update(sample(position: 10), now: 100))
        XCTAssertEqual(t.app, .music)
        XCTAssertEqual(t.shown?.position, 10)
        XCTAssertEqual(t.shown?.playing, true)
        // 3 s later at 13 s: on track, nothing to send.
        XCTAssertFalse(t.update(sample(position: 13), now: 103))
        XCTAssertFalse(t.update(sample(position: 14.9), now: 103), "within 2 s")
        // Seeked: re-anchor.
        XCTAssertTrue(t.update(sample(position: 60), now: 106))
        XCTAssertEqual(t.shown?.position, 60)
        // Paused: re-anchor, then it does not move.
        XCTAssertTrue(t.update(sample(.music, .paused, position: 61), now: 107))
        XCTAssertEqual(t.shown?.playing, false)
        XCTAssertFalse(t.update(sample(.music, .paused, position: 61), now: 200))
        XCTAssertEqual(try XCTUnwrap(t.shown).position(at: 250), 61)
        XCTAssertEqual(t.shown?.positionAt, 107)
    }

    func testPositionAfterStopsAtDuration() {
        let card = NowPlaying(title: "A", duration: 100, position: 95, positionAt: 1_000, playing: true)
        XCTAssertEqual(card.position(at: 1_003), 98)
        XCTAssertEqual(card.position(at: 1_030), 100)
        XCTAssertEqual(card.position(at: 995), 95, "a clock behind the Mac's does not go back")
        XCTAssertEqual(NowPlaying(title: "A", position: 5, playing: true).position(at: 9), 5, "no time: stays")
    }

    func testPlayingAppWinsThenShownAppStays() {
        var t = NowPlayingTracker()
        _ = t.update(sample(.music, .paused), now: 0)
        XCTAssertEqual(t.app, .music)
        XCTAssertTrue(t.update(sample(.spotify, .playing, title: "S"), now: 1))
        XCTAssertEqual(t.app, .spotify)
        XCTAssertEqual(t.shown?.title, "S")
        // Spotify pauses: both paused, the shown app stays.
        _ = t.update(sample(.spotify, .paused, title: "S"), now: 2)
        XCTAssertEqual(t.app, .spotify)
        // Spotify quits: Music (paused) is shown.
        XCTAssertTrue(t.unreadable(.spotify, now: 3))
        XCTAssertEqual(t.app, .music)
        // Stopped (even with a stale title): nothing is shown.
        XCTAssertTrue(t.update(sample(.music, .stopped, title: "A"), now: 4))
        XCTAssertNil(t.app)
        XCTAssertNil(t.shown)
    }

    func testArtworkIsAskedOncePerTrackAndDroppedWhenTheTrackChanged() throws {
        var t = NowPlayingTracker()
        _ = t.update(sample(title: "A"), now: 0)
        let need = try XCTUnwrap(t.needsArtwork)
        XCTAssertEqual(need.app, .music)
        t.artworkRequested(key: need.key)
        XCTAssertNil(t.needsArtwork, "asked once")
        _ = t.update(sample(title: "B"), now: 1)
        XCTAssertFalse(t.setArtwork(hash: "h", key: need.key), "late art of the old track")
        XCTAssertNil(t.shown?.artworkHash)
        let next = try XCTUnwrap(t.needsArtwork)
        XCTAssertTrue(t.setArtwork(hash: "h2", key: next.key))
        XCTAssertEqual(t.shown?.artworkHash, "h2")
        XCTAssertFalse(t.update(sample(title: "B", position: 11), now: 2), "art kept on a normal reading")
        XCTAssertEqual(t.shown?.artworkHash, "h2")
    }

    // MARK: Wire format

    func testInputPartCoding() throws {
        let body = InputBody(layoutRevision: 1, controlID: "np", event: .key(.down), t: 1, part: .next)
        let data = try JSONEncoder().encode(body)
        XCTAssertTrue(String(decoding: data, as: UTF8.self).contains(#""part":"next""#))
        XCTAssertEqual(try JSONDecoder().decode(InputBody.self, from: data), body)
        let plain = try JSONEncoder().encode(InputBody(layoutRevision: 1, controlID: "np", event: .key(.down), t: 1))
        XCTAssertFalse(String(decoding: plain, as: UTF8.self).contains("part"))

        let unknown = #"{"layoutRevision":1,"controlID":"np","kind":"key","event":"down","t":1,"part":"shell"}"#
        XCTAssertThrowsError(try JSONDecoder().decode(InputBody.self, from: Data(unknown.utf8)))
        let onFader = #"{"layoutRevision":1,"controlID":"f","kind":"fader","phase":"begin","value":0.5,"t":1,"part":"next"}"#
        XCTAssertThrowsError(try JSONDecoder().decode(InputBody.self, from: Data(onFader.utf8)))
    }

    func testMediaPatchCodingAndDiff() throws {
        let old = ControlState(title: "Şimdi Çalıyor", media: .idle)
        let card = NowPlaying(title: "A", artist: "X", duration: 200, position: 10, playing: true, artworkHash: "h")
        let new = ControlState(title: "Şimdi Çalıyor", media: card)
        let patch = ControlStatePatch(diff: old, new)
        XCTAssertEqual(patch.media, .set(card))
        let back = try JSONDecoder().decode(ControlStatePatch.self, from: JSONEncoder().encode(patch))
        XCTAssertEqual(old.applying(back), new)
        XCTAssertEqual(ControlStatePatch(diff: new, ControlState(title: "Şimdi Çalıyor")).media, .delete)
    }

    // MARK: Host: tile state and card buttons

    func core() -> HostCore {
        HostCore(hostID: DeckCrypto.newHostID(), registry: DeviceRegistry(), config: HostConfig(pages: [
            PageConfig(pageID: "pano", title: "Pano", controls: [
                ControlConfig(controlID: "np", kind: .key, col: 0, row: 0, colSpan: 2, rowSpan: 2,
                              show: .mediaNowPlaying),
                ControlConfig(controlID: "other", kind: .key, col: 2, row: 0, show: .deckosConnection),
            ]),
        ]), grid: grid, app: app)
    }

    func testTileStateIdleThenPlaying() {
        let core = core()
        let idle = core.controlStates()["np"]
        XCTAssertEqual(idle?.title, "Şimdi Çalıyor")
        XCTAssertEqual(idle?.media, .idle)
        XCTAssertEqual(idle?.subtitle, "Çalan yok\nMüzik ya da Spotify")
        XCTAssertNil(idle?.value)
        XCTAssertTrue(core.appsMissingIcons.isSuperset(of: ["com.apple.Music", "com.spotify.client"]))

        core.icons.setAppIcon(bundleID: "com.apple.Music", png: Data([9]))
        _ = core.dashboard.nowPlaying.update(sample(duration: 200, position: 50), now: 0)
        let s = core.controlStates()["np"]
        XCTAssertEqual(s?.subtitle, "A\nX")
        XCTAssertEqual(s?.value, 0.25)
        XCTAssertEqual(s?.media?.title, "A")
        XCTAssertEqual(s?.media?.appIconHash, IconStore.hash(Data([9])))
        XCTAssertNil(core.controlStates()["other"]?.media)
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

    func press(_ id: String, _ e: KeyEvent = .down, part: MediaPart?, msg: Int) -> Data {
        try! WireCoding.encode(Envelope(id: msg, .input(InputBody(layoutRevision: 1, controlID: id,
                                                                  event: .key(e), t: 1, part: part))))
    }

    func errorCodes(_ outs: [HostOutput]) -> [ErrorCode] {
        outs.compactMap {
            guard case .send(let d) = $0, case .error(let e)? = try? WireCoding.decode(d).message else { return nil }
            return e.code
        }
    }

    func testCardButtonsGoToTheShownApp() {
        let core = core()
        let host = connected(core)
        XCTAssertEqual(errorCodes(host.receive(press("np", part: .playPause, msg: 10), now: 1)), [.actionFailed],
                       "nothing runs: no app to send to, DeckHost never launches one")
        _ = core.dashboard.nowPlaying.update(sample(.spotify), now: 1)
        XCTAssertEqual(host.receive(press("np", part: .next, msg: 11), now: 1),
                       [.runDynamic(.app(.media(.spotify, .next)), inputID: 11)])
        XCTAssertEqual(host.receive(press("np", .up, part: .next, msg: 12), now: 1), [], "never held")
        XCTAssertEqual(host.receive(press("np", part: .previous, msg: 13), now: 1),
                       [.runDynamic(.app(.media(.spotify, .previous)), inputID: 13)], "not blocked as pressed")
        XCTAssertEqual(errorCodes(host.receive(press("other", part: .next, msg: 14), now: 1)), [.actionFailed],
                       "part only on a Now Playing tile")
    }

    func testUnknownPartIsABadMessage() {
        let core = core()
        let host = connected(core)
        _ = core.dashboard.nowPlaying.update(sample(), now: 1)
        let frame = #"{"type":"input","id":20,"body":{"layoutRevision":1,"controlID":"np","kind":"key","event":"down","t":1,"part":"open"}}"#
        let outs = host.receive(Data(frame.utf8), now: 1)
        XCTAssertFalse(outs.contains { if case .runDynamic = $0 { return true } else { return false } })
        XCTAssertEqual(errorCodes(outs), [.badMessage])
    }

    func testCardButtonsAreRateLimitedLikeKeys() {
        let core = core()
        let host = connected(core)
        _ = core.dashboard.nowPlaying.update(sample(), now: 1)
        var limited = 0
        for i in 0..<(Limits.keyDownsPerSecondPerConnection + 5) {
            limited += errorCodes(host.receive(press("np", part: .next, msg: 100 + i), now: 2))
                .filter { $0 == .rateLimited }.count
        }
        XCTAssertEqual(limited, 5)
    }

    func testRemoteSendsPart() throws {
        let core = core()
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
        let outs = remote.press(controlID: "np", event: .down, t: 1, part: .playPause)
        guard case .send(let d)? = outs.first, case .input(let body) = try WireCoding.decode(d).message else {
            return XCTFail("no input sent")
        }
        XCTAssertEqual(body.part, .playPause)
    }
}
