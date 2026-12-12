import XCTest
@testable import DeckCore

final class StateAndConfigTests: XCTestCase {
    private func snapshot(revision: Int = 1) -> SnapshotBody {
        SnapshotBody(epoch: "e1", revision: revision, layoutRevision: 3,
                     layout: Layout(grid: Grid(columns: 3, rows: 2),
                                    pages: [PageLayout(pageID: "p1", title: "A", controls: []),
                                            PageLayout(pageID: "p2", title: "B", controls: [])],
                                    currentPageID: "p1"),
                     states: ["c": ControlState(title: "Spotify", value: 0.4, badge: "!", enabled: true)])
    }

    // protocol.md 7.2: absent keeps, null deletes, value sets.
    func testPatchDecodingDistinguishesAbsentNullAndValue() throws {
        let patch = try JSONDecoder().decode(ControlStatePatch.self,
                                             from: Data(#"{"value":0.55,"badge":null}"#.utf8))
        XCTAssertEqual(patch, ControlStatePatch(value: .set(0.55), badge: .delete))
        let s = ControlState(title: "Spotify", value: 0.4, badge: "!", enabled: true).applying(patch)
        XCTAssertEqual(s, ControlState(title: "Spotify", value: 0.55, badge: nil, enabled: true))
    }

    func testPatchEncodingKeepsNull() throws {
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        let json = String(decoding: try encoder.encode(ControlStatePatch(title: .set("X"), badge: .delete)),
                          as: UTF8.self)
        XCTAssertEqual(json, #"{"badge":null,"title":"X"}"#)
    }

    func testRemoteAppliesPatchesInOrder() {
        var view = RemoteViewState(snapshot: snapshot())
        XCTAssertEqual(view.apply(patch: StatePatchBody(epoch: "e1", revision: 2,
                                                        changes: ["c": ControlStatePatch(value: .set(0.9))])),
                       .applied)
        XCTAssertEqual(view.states["c"]?.value, 0.9)
        XCTAssertEqual(view.revision, 2)
        // A patch for a control with no state yet creates it.
        XCTAssertEqual(view.apply(patch: StatePatchBody(epoch: "e1", revision: 3,
                                                        changes: ["new": ControlStatePatch(title: .set("N"))])),
                       .applied)
        XCTAssertEqual(view.states["new"], ControlState(title: "N"))
    }

    func testGapOrWrongEpochNeedsResync() {
        var view = RemoteViewState(snapshot: snapshot())
        let skipped = StatePatchBody(epoch: "e1", revision: 3, changes: ["c": ControlStatePatch(value: .set(0))])
        XCTAssertEqual(view.apply(patch: skipped), .needsResync(lastRevision: 1))
        XCTAssertEqual(view.states["c"]?.value, 0.4, "patch must not be applied")
        let otherEpoch = StatePatchBody(epoch: "e2", revision: 2, changes: [:])
        XCTAssertEqual(view.apply(patch: otherEpoch), .needsResync(lastRevision: 1))
        // A new snapshot resets the counter.
        view.apply(snapshot: snapshot())
        XCTAssertEqual(view.apply(patch: StatePatchBody(epoch: "e1", revision: 2, changes: [:])), .applied)
    }

    // protocol.md 7.3: page.show advances revision, not layoutRevision.
    func testPageShow() {
        var view = RemoteViewState(snapshot: snapshot())
        XCTAssertEqual(view.apply(pageShow: PageShowBody(pageID: "p2", revision: 2)), .applied)
        XCTAssertEqual(view.layout.currentPageID, "p2")
        XCTAssertEqual(view.layoutRevision, 3)
        XCTAssertEqual(view.apply(pageShow: PageShowBody(pageID: "missing", revision: 3)),
                       .needsResync(lastRevision: 2))
    }

    func testActionsRoundTrip() throws {
        let actions: [Action] = [
            .openApp(bundleID: "com.spotify.client"),
            .openURL("https://example.com/a"),
            .keyboardShortcut(KeyboardShortcut(keyCode: 49, modifiers: [.command, .shift])),
            .appleShortcut(name: "Işıkları kapat"),
            .mediaKey(.playPause),
            .systemVolume(step: 0.05), .systemVolume(step: nil), .systemMute,
            .mixrAppVolume(appID: "com.spotify.client", step: nil),
            .mixrAppMute(appID: "123"),
            .mixrAppOutput(appID: "a", outputUID: nil), .mixrAppOutput(appID: "a", outputUID: "BuiltIn"),
            .mixrOutputVolume(step: -0.1), .mixrOutputMute, .mixrInputMute, .mixrInputTalk,
            .page(.go(pageID: "p2")), .page(.back),
            .system(.restart),
            .shell(command: "open -a Terminal"),
            .appleScript(source: "beep"),
            .claudeReply(text: "Continue"), .claudeTarget, .claudeCompose,
            .claudeNewSession(folder: nil, terminal: .terminal),
            .claudeNewSession(folder: "~/Developer/deckOS", terminal: .iterm),
            .obs(.scene("Camera")), .obs(.record), .obs(.recordPause), .obs(.stream), .obs(.virtualCam),
            .obs(.inputMute("Mic/Aux")),
            .midi(.note(channel: 1, note: 60, velocity: 100)),
            .midi(.cc(channel: 2, controller: 7, value: nil, toggle: false, step: 0.05)),
            .midi(.program(channel: 1, program: 3)),
            .osc(OSCAction(host: "192.168.1.20", port: 8000, address: "/mixer/fader/1", args: [.int(1)])),
        ]
        XCTAssertEqual(Set(actions.map(\.kind)), Set(Action.Kind.allCases), "every kind covered")
        for a in actions {
            let data = try JSONEncoder().encode(a)
            XCTAssertEqual(try JSONDecoder().decode(Action.self, from: data), a)
        }
    }

    func testActionWireShape() throws {
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        let json = String(decoding: try encoder.encode(Action.mixrAppVolume(appID: "x", step: nil)), as: UTF8.self)
        XCTAssertEqual(json, #"{"appID":"x","type":"mixr.app.volume"}"#)
        XCTAssertThrowsError(try JSONDecoder().decode(Action.self, from: Data(#"{"type":"nope"}"#.utf8)))
    }

    private func sampleConfig() -> HostConfig {
        HostConfig(pages: [
            PageConfig(pageID: "p1", title: "Home", controls: [
                ControlConfig(controlID: "k1", kind: .key, col: 0, row: 0, title: "Spotify",
                              action: .openApp(bundleID: "com.spotify.client")),
                ControlConfig(controlID: "f1", kind: .fader, col: 4, row: 0, rowSpan: 3,
                              action: .mixrAppVolume(appID: "com.spotify.client", step: nil)),
                ControlConfig(controlID: "k2", kind: .key, col: 1, row: 0, action: .page(.go(pageID: "p2"))),
            ]),
            PageConfig(pageID: "p2", title: "House", controls: [
                ControlConfig(controlID: "k3", kind: .key, col: 0, row: 0, action: .page(.back)),
            ]),
        ])
    }

    func testConfigRoundTripAndLayout() throws {
        let config = sampleConfig()
        let decoded = try HostConfig.decode(try config.encoded())
        XCTAssertEqual(decoded, config)
        let grid = Grid(columns: 5, rows: 3)
        XCTAssertNoThrow(try config.validate(grid: grid))
        let layout = config.layout(grid: grid, currentPageID: "p2")
        XCTAssertEqual(layout.currentPageID, "p2")
        XCTAssertEqual(layout.controlKinds, ["k1": .key, "f1": .fader, "k2": .key, "k3": .key])
        XCTAssertEqual(config.layout(grid: grid, currentPageID: "missing").currentPageID, "p1")
    }

    func testConfigDefaultsForOptionalFields() throws {
        let config = try HostConfig.decode(Data("""
        {"schemaVersion":1,"pages":[{"pageID":"p","title":"A","controls":[
          {"controlID":"c","kind":"key","col":0,"row":0,"action":{"type":"system","action":"shutDown"}}]}]}
        """.utf8))
        let c = try XCTUnwrap(config.control(id: "c"))
        XCTAssertEqual(c.colSpan, 1)
        XCTAssertTrue(c.enabled)
        XCTAssertTrue(c.confirmOnMac)
        XCTAssertEqual(config.settings, HostSettings())
    }

    func testNewerSchemaVersionIsRejected() {
        XCTAssertThrowsError(try HostConfig.decode(Data(#"{"schemaVersion":2,"pages":[]}"#.utf8))) { error in
            XCTAssertEqual(error as? ConfigError, .unsupportedSchemaVersion(2))
        }
        XCTAssertThrowsError(try HostConfig.decode(Data(#"{"schemaVersion":0,"pages":[]}"#.utf8)))
    }

    func testConfigValidation() {
        let grid = Grid(columns: 5, rows: 3)
        func expect(_ config: HostConfig, _ error: ConfigError, line: UInt = #line) {
            XCTAssertThrowsError(try config.validate(grid: grid), line: line) {
                XCTAssertEqual($0 as? ConfigError, error, line: line)
            }
        }
        expect(HostConfig(pages: []), .emptyPages)
        expect(HostConfig(pages: [PageConfig(pageID: "p", title: "", controls: []),
                                  PageConfig(pageID: "p", title: "", controls: [])]), .duplicatePageID("p"))
        expect(HostConfig(pages: [PageConfig(pageID: "p", title: "", controls: [
            ControlConfig(controlID: "c", kind: .key, col: 0, row: 0),
            ControlConfig(controlID: "c", kind: .key, col: 1, row: 0)])]), .duplicateControlID("c"))
        expect(HostConfig(pages: [PageConfig(pageID: "p", title: "", controls: [
            ControlConfig(controlID: "c", kind: .fader, col: 0, row: 0, action: .shell(command: "x"))])]),
               .actionNotSupported(controlID: "c", kind: .fader))
        expect(HostConfig(pages: [PageConfig(pageID: "p", title: "", controls: [
            ControlConfig(controlID: "c", kind: .key, col: 4, row: 0, colSpan: 2)])]),
               .controlOutsideGrid(controlID: "c"))
        expect(HostConfig(pages: [PageConfig(pageID: "p", title: "", controls: [
            ControlConfig(controlID: "c", kind: .key, col: -1, row: 0)])]),
               .controlOutsideGrid(controlID: "c"))
        expect(HostConfig(pages: [PageConfig(pageID: "p", title: "", controls: [
            ControlConfig(controlID: "c", kind: .key, col: 0, row: 0, action: .page(.go(pageID: "zz")))])]),
               .unknownPage(controlID: "c", pageID: "zz"))
    }
}
