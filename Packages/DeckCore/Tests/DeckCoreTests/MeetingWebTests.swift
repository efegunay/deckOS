import XCTest
@testable import DeckCore

/// Zoom and Teams calls in a browser tab (security.md 5.20, config.md "Meetings").
final class MeetingWebTests: XCTestCase {
    func testDetectsZoomWebClientByTitle() {
        for title in ["EFE GÜNAY's Zoom Meeting", "Ada’s Zoom Meeting", "Zoom Meeting",
                      "Zoom Meeting - Google Chrome"] {
            XCTAssertEqual(Meeting.app(bundleID: "com.apple.Safari", windowTitle: title), .zoom, title)
        }
        for title in ["Home - Zoom", "Zoom", "My Zoom Meeting notes", "Zoom Meeting\n"] {
            XCTAssertNil(Meeting.app(bundleID: "com.apple.Safari", windowTitle: title), title.debugDescription)
        }
        XCTAssertNil(Meeting.app(bundleID: "com.apple.Notes", windowTitle: "Zoom Meeting"))
    }

    func testDetectsTeamsOnTheWebByTitle() {
        for title in ["Meeting with Ada | Microsoft Teams", "Chat | Microsoft Teams (free)",
                      "Calendar | Microsoft Teams - Google Chrome"] {
            XCTAssertEqual(Meeting.app(bundleID: "com.google.Chrome", windowTitle: title), .teams, title)
        }
        for title in ["Microsoft Teams", "Teams | Microsoft Teamsx", "Teams | Outlook"] {
            XCTAssertNil(Meeting.app(bundleID: "com.google.Chrome", windowTitle: title), title)
        }
        let long = String(repeating: "a", count: Meeting.maxTitleBytes) + " | Microsoft Teams"
        XCTAssertNil(Meeting.app(bundleID: "com.google.Chrome", windowTitle: long))
    }

    func testWebCallsGetNoShortcuts() {
        let safari = "com.apple.Safari"
        XCTAssertTrue(Meeting.isWeb(.zoom, bundleID: safari))
        XCTAssertTrue(Meeting.isWeb(.teams, bundleID: safari))
        XCTAssertFalse(Meeting.isWeb(.meet, bundleID: safari))
        XCTAssertFalse(Meeting.isWeb(.zoom, bundleID: Meeting.zoomBundleID))
        for key in MeetingKey.allCases {
            XCTAssertNil(Meeting.shortcut(key, app: .zoom, bundleID: safari, sharing: true), "\(key)")
            XCTAssertNil(Meeting.shortcut(key, app: .teams, bundleID: safari, sharing: true), "\(key)")
        }
        XCTAssertNotNil(Meeting.shortcut(.mic, app: .meet, bundleID: safari, sharing: nil))
    }

    func testZoomWebLabelsGiveState() {
        let state = Meeting.state(app: .zoom, labels: ["unmute my microphone", "start my video", "Leave"])
        XCTAssertEqual(state?.mic, false)
        XCTAssertEqual(state?.camera, false)
        XCTAssertEqual(state?.sharing, false)
        let on = Meeting.state(app: .zoom, labels: ["Mute my microphone", "Stop my video", "Stop Sharing"])
        XCTAssertEqual(on?.mic, true)
        XCTAssertEqual(on?.camera, true)
        XCTAssertEqual(on?.sharing, true)
        // Safari's own tab buttons are not Zoom's and are ignored.
        XCTAssertNil(Meeting.state(app: .zoom, labels: ["Mute microphone", "Pause screen sharing"]))
        XCTAssertEqual(Meeting.pressIndex(.share, app: .zoom, labels: ["Share Screen", "Stop Sharing"]), 1)
        XCTAssertNil(Meeting.pressIndex(.share, app: .zoom, labels: ["Share Screen"]))
    }
}

/// Teams' chat and team windows also show "Leave"; only the call window counts.
final class MeetingCallWindowTests: XCTestCase {
    func testTeamsWindowNeedsItsMicButton() {
        XCTAssertNil(Meeting.callWindowState(app: .teams, labels: ["Leave", "Raise hand"]))
        XCTAssertEqual(Meeting.callWindowState(app: .teams, labels: ["Unmute mic", "Leave"])?.mic, false)
        XCTAssertEqual(Meeting.callWindowState(app: .meet, labels: ["Leave call"])?.app, .meet)
        XCTAssertNil(Meeting.callWindowState(app: .meet, labels: ["Turn on microphone"]))
    }
}
