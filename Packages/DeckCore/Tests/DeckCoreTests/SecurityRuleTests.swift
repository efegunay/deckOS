import XCTest
@testable import DeckCore

/// Rules from docs/security.md that DeckCore can check without a network stack.
final class SecurityRuleTests: XCTestCase {
    private let kinds: [String: ControlKind] = ["k": .key, "f": .fader, "r": .rotary]

    private func validate(_ event: InputEvent, control: String, revision: Int = 7, t: Double = 1) throws {
        try InputBody(layoutRevision: revision, controlID: control, event: event, t: t)
            .validate(currentLayoutRevision: 7, controlKinds: kinds)
    }

    private func assertRejects(_ event: InputEvent, control: String, revision: Int = 7,
                               t: Double = 1, as expected: InputValidationError,
                               file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertThrowsError(try validate(event, control: control, revision: revision, t: t),
                             file: file, line: line) { error in
            XCTAssertEqual(error as? InputValidationError, expected, file: file, line: line)
        }
    }

    // K1, K6: before auth only handshake messages; anything else closes.
    func testPreAuthAllowList() {
        let allowed: [MessageType] = [.hello, .pairRequest, .authResponse, .ping, .pong]
        for t in allowed {
            XCTAssertEqual(t.hostHandlingFromRemote(authenticated: false), .accept, t.rawValue)
        }
        let closing: [MessageType] = [.input, .iconRequest, .resync, .snapshot, .statePatch,
                                      .authOK, .error, .unknown("x")]
        for t in closing {
            XCTAssertEqual(t.hostHandlingFromRemote(authenticated: false), .close, t.rawValue)
        }
    }

    // K1: after auth only input, icon.request, resync, ping, pong.
    func testPostAuthAllowList() {
        let allowed: [MessageType] = [.input, .iconRequest, .resync, .ping, .pong]
        for t in allowed {
            XCTAssertEqual(t.hostHandlingFromRemote(authenticated: true), .accept, t.rawValue)
        }
        for t in [MessageType.hello, .pairRequest, .snapshot, .statePatch, .pageShow, .iconData] {
            XCTAssertEqual(t.hostHandlingFromRemote(authenticated: true), .reject(.badMessage), t.rawValue)
        }
    }

    func testValidInputsPass() throws {
        try validate(.key(.down), control: "k")
        try validate(.fader(phase: .change, value: 0), control: "f")
        try validate(.fader(phase: .begin, value: 1), control: "f")
        try validate(.rotary(delta: -100), control: "r")
        try validate(.rotary(delta: 100), control: "r")
    }

    func testOutOfRangeAndNonFiniteValuesAreRejected() {
        assertRejects(.fader(phase: .change, value: 1.0001), control: "f", as: .valueOutOfRange)
        assertRejects(.fader(phase: .change, value: -0.1), control: "f", as: .valueOutOfRange)
        assertRejects(.fader(phase: .change, value: .nan), control: "f", as: .valueOutOfRange)
        assertRejects(.fader(phase: .end, value: .infinity), control: "f", as: .valueOutOfRange)
        assertRejects(.rotary(delta: 101), control: "r", as: .valueOutOfRange)
        assertRejects(.rotary(delta: -101), control: "r", as: .valueOutOfRange)
        assertRejects(.key(.down), control: "k", t: .nan, as: .valueOutOfRange)
        XCTAssertEqual(InputValidationError.valueOutOfRange.code, .badMessage)
    }

    func testUnknownControlIsRejected() {
        assertRejects(.key(.down), control: "nope", as: .unknownControl)
        XCTAssertEqual(InputValidationError.unknownControl.code, .unknownControl)
    }

    func testKindMismatchIsBadMessage() {
        assertRejects(.key(.down), control: "f", as: .kindMismatch(expected: .fader, got: .key))
        XCTAssertEqual(InputValidationError.kindMismatch(expected: .fader, got: .key).code, .badMessage)
    }

    func testStaleLayoutRejectsStartingEvents() {
        assertRejects(.key(.down), control: "k", revision: 6, as: .staleLayout)
        assertRejects(.fader(phase: .begin, value: 0.5), control: "f", revision: 6, as: .staleLayout)
        assertRejects(.fader(phase: .change, value: 0.5), control: "f", revision: 6, as: .staleLayout)
        assertRejects(.rotary(delta: 1), control: "r", revision: 6, as: .staleLayout)
        XCTAssertEqual(InputValidationError.staleLayout.code, .staleLayout)
    }

    // K7, protocol.md 6.4: finishing events are never dropped by the revision check,
    // even for a control the new layout removed.
    func testFinishingEventsIgnoreLayoutRevision() throws {
        try validate(.key(.up), control: "k", revision: 6)
        try validate(.key(.cancel), control: "gone", revision: 6)
        try validate(.fader(phase: .end, value: 0.3), control: "f", revision: 6)
        XCTAssertTrue(InputEvent.key(.up).isFinishing)
        XCTAssertTrue(InputEvent.key(.cancel).isFinishing)
        XCTAssertTrue(InputEvent.fader(phase: .end, value: 0).isFinishing)
        XCTAssertFalse(InputEvent.key(.down).isFinishing)
        XCTAssertFalse(InputEvent.fader(phase: .change, value: 0).isFinishing)
        XCTAssertFalse(InputEvent.rotary(delta: 1).isFinishing)
    }

    func testIconRequestLimit() {
        XCTAssertTrue(IconRequestBody(hashes: Array(repeating: "h", count: 16)).isWithinLimit)
        XCTAssertFalse(IconRequestBody(hashes: Array(repeating: "h", count: 17)).isWithinLimit)
    }

    // K1, K2: the layout and states a remote receives carry no action data.
    func testLayoutSentToRemoteHasNoActions() throws {
        let config = HostConfig(pages: [PageConfig(pageID: "p", title: "Home", controls: [
            ControlConfig(controlID: "s", kind: .key, col: 0, row: 0,
                          action: .shell(command: "say secret-command")),
            ControlConfig(controlID: "a", kind: .key, col: 1, row: 0,
                          action: .appleScript(source: "tell app \"Finder\" to quit")),
        ])])
        let snapshot = SnapshotBody(epoch: "e", layoutRevision: 1,
                                    layout: config.layout(grid: Grid(columns: 5, rows: 3)),
                                    states: [:])
        let json = String(decoding: try WireCoding.encode(Envelope(.snapshot(snapshot))), as: UTF8.self)
        XCTAssertFalse(json.contains("secret-command"))
        XCTAssertFalse(json.contains("Finder"))
        XCTAssertFalse(json.contains("action"))
        XCTAssertFalse(json.contains("script"))
    }

    // K4, T8: imported script actions start disabled; global switches are reset.
    func testImportedScriptActionsAreDisabled() {
        let config = HostConfig(pages: [PageConfig(pageID: "p", title: "Home", controls: [
            ControlConfig(controlID: "s", kind: .key, col: 0, row: 0, action: .shell(command: "echo hi")),
            ControlConfig(controlID: "a", kind: .key, col: 1, row: 0, action: .appleScript(source: "beep")),
            ControlConfig(controlID: "o", kind: .key, col: 2, row: 0, action: .openApp(bundleID: "com.apple.Music")),
        ])], settings: HostSettings(allowScripts: true, allowVPN: true, allowScriptsOverVPN: true))
        let imported = config.preparedForImport()
        XCTAssertEqual(imported.control(id: "s")?.enabled, false)
        XCTAssertEqual(imported.control(id: "a")?.enabled, false)
        XCTAssertEqual(imported.control(id: "o")?.enabled, true)
        XCTAssertEqual(imported.settings, HostSettings())
        XCTAssertEqual(imported.disabledScriptControls.map(\.controlID), ["s", "a"])
    }

    // K4, security.md 9: every risky switch is off by default, also when absent from the file.
    func testSettingsDefaultOff() throws {
        let s = try JSONDecoder().decode(HostSettings.self, from: Data("{}".utf8))
        XCTAssertFalse(s.allowScripts)
        XCTAssertFalse(s.allowVPN)
        XCTAssertFalse(s.allowScriptsOverVPN)
    }

    // K8: confirm on Mac defaults on only for irreversible system actions.
    func testConfirmOnMacDefaults() {
        for a in [SystemAction.shutDown, .restart, .logOut, .quitAllApps] {
            XCTAssertTrue(ControlConfig(controlID: "x", kind: .key, col: 0, row: 0, action: .system(a)).confirmOnMac)
        }
        for a in [SystemAction.sleep, .lockScreen] {
            XCTAssertFalse(ControlConfig(controlID: "x", kind: .key, col: 0, row: 0, action: .system(a)).confirmOnMac)
        }
        XCTAssertFalse(ControlConfig(controlID: "x", kind: .key, col: 0, row: 0,
                                     action: .shell(command: "x")).confirmOnMac)
        XCTAssertTrue(ControlConfig(controlID: "x", kind: .key, col: 0, row: 0,
                                    action: .openApp(bundleID: "b"), confirmOnMac: true).confirmOnMac)
    }

    // K3: only typed built-in actions take a number from the network.
    func testOnlyTypedActionsAcceptValues() {
        XCTAssertFalse(Action.shell(command: "x").acceptsValue)
        XCTAssertFalse(Action.appleScript(source: "x").acceptsValue)
        XCTAssertFalse(Action.appleShortcut(name: "x").acceptsValue)
        XCTAssertTrue(Action.systemVolume(step: nil).acceptsValue)
        XCTAssertTrue(Action.mixrAppVolume(appID: "a", step: nil).acceptsValue)
        XCTAssertTrue(Action.mixrOutputVolume(step: 0.05).acceptsValue)
        XCTAssertEqual(Action.shell(command: "x").supportedControlKinds, [.key])
    }
}
