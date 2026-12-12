import XCTest
@testable import DeckCore

/// Meeting keys for Zoom, Teams and Meet (security.md 5.20).
final class MeetingTests: XCTestCase {
    func testDetectsZoomAndTeamsByBundleID() {
        XCTAssertEqual(Meeting.app(bundleID: "us.zoom.xos", windowTitle: nil), .zoom)
        XCTAssertEqual(Meeting.app(bundleID: "com.microsoft.teams2", windowTitle: "Chat"), .teams)
        XCTAssertEqual(Meeting.app(bundleID: "com.microsoft.teams", windowTitle: nil), .teams)
        XCTAssertNil(Meeting.app(bundleID: "com.apple.Notes", windowTitle: "Meet - abc-defg-hij"))
    }

    func testDetectsMeetOnlyFromACallTitleInABrowser() {
        for title in ["Meet - abc-defg-hij", "Meet – abc-defg-hij", "Meet - abc-defg-hij - Google Chrome",
                      "Meet - abc-defg-hij — Mozilla Firefox"] {
            XCTAssertEqual(Meeting.app(bundleID: "com.google.Chrome", windowTitle: title), .meet, title)
        }
        XCTAssertEqual(Meeting.app(bundleID: "com.apple.Safari", windowTitle: "Meet - xyz-abcd-efg"), .meet)
        for title in ["Google Meet", "Meet", "Meet - ABC-DEFG-HIJ", "Meet - abc-defg-hijk",
                      "x Meet - abc-defg-hij", "Meet - abc-defg-hij\n", "Inbox - Gmail", ""] {
            XCTAssertNil(Meeting.app(bundleID: "com.google.Chrome", windowTitle: title),
                         title.debugDescription)
        }
        XCTAssertNil(Meeting.app(bundleID: "com.google.Chrome", windowTitle: nil))
        let long = "Meet - abc-defg-hij - " + String(repeating: "a", count: Meeting.maxTitleBytes)
        XCTAssertNil(Meeting.app(bundleID: "com.google.Chrome", windowTitle: long))
    }

    func testShortcutsAreFixedAndAimedAtTheApp() {
        let zoomMic = Meeting.shortcut(.mic, app: .zoom, bundleID: "us.zoom.xos", sharing: nil)
        XCTAssertEqual(zoomMic,
                       KeyboardShortcut(keyCode: 0, modifiers: [.command, .shift], bundleID: "us.zoom.xos"))
        let teams = "com.microsoft.teams2"
        XCTAssertEqual(Meeting.shortcut(.mic, app: .teams, bundleID: teams, sharing: nil),
                       KeyboardShortcut(keyCode: 46, modifiers: [.command, .shift], bundleID: teams))
        XCTAssertEqual(Meeting.shortcut(.hand, app: .meet, bundleID: "com.google.Chrome", sharing: nil),
                       KeyboardShortcut(keyCode: 4, modifiers: [.control, .command], bundleID: "com.google.Chrome"))
        XCTAssertEqual(Meeting.shortcut(.leave, app: .teams, bundleID: teams, sharing: nil)?.keyCode, 4)
        XCTAssertNil(Meeting.shortcut(.leave, app: .zoom, bundleID: "us.zoom.xos", sharing: nil))
        XCTAssertNil(Meeting.shortcut(.leave, app: .meet, bundleID: "com.google.Chrome", sharing: nil))
    }

    func testShareKeyNeverStartsASharing() {
        for app in MeetingApp.allCases {
            for sharing in [nil, false] as [Bool?] {
                XCTAssertNil(Meeting.shortcut(.share, app: app, bundleID: "x", sharing: sharing), "\(app)")
            }
        }
        XCTAssertNotNil(Meeting.shortcut(.share, app: .zoom, bundleID: "us.zoom.xos", sharing: true))
    }

    func testZoomStateFromMenuItems() {
        let muted = Meeting.state(app: .zoom, labels: ["Unmute Audio", "Stop Video", "Raise Hand",
                                                       "Start Share", "Participants"])
        XCTAssertEqual(muted, MeetingState(app: .zoom, mic: false, camera: true, hand: false, sharing: false))
        let talking = Meeting.state(app: .zoom,
                                    labels: ["Mute audio", "Start video", "Lower hand", "Stop Share"])
        XCTAssertEqual(talking, MeetingState(app: .zoom, mic: true, camera: false, hand: true, sharing: true))
        XCTAssertNil(Meeting.state(app: .zoom, labels: ["Start Video", "New Meeting"]), "no call without audio item")
    }

    func testTeamsAndMeetState() {
        XCTAssertEqual(Meeting.state(app: .teams, labels: ["Unmute mic (⌘+Shift+M)", "Turn camera on",
                                                           "Leave"]),
                       MeetingState(app: .teams, mic: false, camera: false, hand: nil, sharing: false))
        XCTAssertEqual(Meeting.state(app: .teams, labels: ["Mute mic", "Turn camera off", "Lower your hand",
                                                           "Stop sharing", "Hang up"]),
                       MeetingState(app: .teams, mic: true, camera: true, hand: true, sharing: true))
        XCTAssertEqual(Meeting.state(app: .teams, labels: ["Leave", "Raise your hand", "Stop presenting"])?.hand,
                       false)
        XCTAssertEqual(Meeting.state(app: .teams, labels: ["Leave", "Raise hand"])?.hand, false)
        XCTAssertEqual(Meeting.state(app: .teams, labels: ["Leave", "Lower hand"])?.hand, true)
        XCTAssertEqual(Meeting.state(app: .meet, labels: ["Turn on microphone", "Turn off camera", "Raise hand",
                                                          "Leave call"]),
                       MeetingState(app: .meet, mic: false, camera: true, hand: false, sharing: false))
        XCTAssertEqual(Meeting.state(app: .meet, labels: ["Turn off microphone (⌘ + d)",
                                                          "Turn on camera (⌘ + e)", "Lower hand (ctrl + ⌘ + h)",
                                                          "Stop presenting", "Leave call"]),
                       MeetingState(app: .meet, mic: true, camera: false, hand: true, sharing: true))
        XCTAssertNil(Meeting.state(app: .meet, labels: ["Turn off microphone", "Join now"]), "lobby is not a call")
        XCTAssertNil(Meeting.state(app: .teams, labels: []))
    }

    func testUnknownConflictingAndOversizeLabelsGiveUnknown() {
        let both = Meeting.state(app: .meet,
                                 labels: ["Leave call", "Turn off microphone", "Turn on microphone"])
        XCTAssertEqual(both?.mic, nil)
        let other = Meeting.state(app: .meet, labels: ["Leave call", "Mikrofonu kapat"])
        XCTAssertEqual(other, MeetingState(app: .meet, sharing: false))
        let long = "Turn off microphone" + String(repeating: " ", count: Meeting.maxLabelBytes)
        XCTAssertNil(Meeting.state(app: .meet, labels: ["Leave call", long])?.mic)
        let padded = Array(repeating: "x", count: Meeting.maxLabels) + ["Leave call"]
        XCTAssertNil(Meeting.state(app: .meet, labels: padded), "labels past the limit are dropped")
    }

    func testStateCarriesNoTextButTheAppID() throws {
        let state = MeetingState(app: .teams, mic: true, camera: nil, hand: false, sharing: false)
        let object = try JSONSerialization.jsonObject(with: JSONEncoder().encode(state)) as? [String: Any]
        XCTAssertEqual(object?["app"] as? String, "teams")
        for (key, value) in object ?? [:] where key != "app" {
            XCTAssertTrue(value is Bool || value is NSNumber, key)
        }
        XCTAssertEqual(try JSONDecoder().decode(MeetingState.self, from: JSONEncoder().encode(state)), state)
    }
}
