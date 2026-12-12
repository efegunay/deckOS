import XCTest
@testable import DeckCore

/// `keyboard.shortcut` with an optional target app (config.md "Keyboard shortcut").
final class ShortcutTargetAppTests: XCTestCase {
    private func decode(_ json: String) throws -> Action {
        try JSONDecoder().decode(Action.self, from: Data(json.utf8))
    }

    func testOldConfigWithoutAppStillDecodesAndEncodesTheSame() throws {
        let json = #"{"type":"keyboard.shortcut","shortcut":{"keyCode":21,"modifiers":["command","shift"]}}"#
        let action = try decode(json)
        XCTAssertEqual(action, .keyboardShortcut(KeyboardShortcut(keyCode: 21, modifiers: [.command, .shift])))
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        let out = String(decoding: try encoder.encode(action), as: UTF8.self)
        XCTAssertFalse(out.contains("bundleID"))
    }

    func testTargetAppRoundTrips() throws {
        let json = #"{"type":"keyboard.shortcut","shortcut":{"keyCode":45,"modifiers":["command"],"#
            + #""bundleID":"com.googlecode.iterm2"}}"#
        let action = try decode(json)
        let expected = Action.keyboardShortcut(
            KeyboardShortcut(keyCode: 45, modifiers: [.command], bundleID: "com.googlecode.iterm2"))
        XCTAssertEqual(action, expected)
        XCTAssertEqual(try decode(String(decoding: try JSONEncoder().encode(action), as: UTF8.self)), expected)
        XCTAssertTrue(action.hasValidFields)
        XCTAssertEqual(action.requiredPermissions, [.accessibility])
        XCTAssertTrue(action.runsOnce)
        XCTAssertTrue(action.isEditorWritable)
    }

    func testTargetAppMustBeABundleID() {
        for bad in ["", "com.example app", "com.example;rm", "com/x", String(repeating: "a", count: 256)] {
            let action = Action.keyboardShortcut(KeyboardShortcut(keyCode: 1, bundleID: bad))
            XCTAssertFalse(action.hasValidFields, bad)
        }
        XCTAssertTrue(Action.keyboardShortcut(KeyboardShortcut(keyCode: 1, bundleID: "com.apple.Terminal"))
            .hasValidFields)
    }

    func testInvalidTargetAppFailsConfigValidation() throws {
        let json = #"{"type":"keyboard.shortcut","shortcut":{"keyCode":1,"bundleID":"bad id"}}"#
        XCTAssertFalse(try decode(json).hasValidFields)
    }
}
