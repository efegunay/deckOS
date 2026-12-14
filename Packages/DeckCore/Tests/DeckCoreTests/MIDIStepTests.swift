import XCTest
@testable import DeckCore

final class MIDIStepTests: XCTestCase {
    func testStepClampsAndRounds() {
        XCTAssertEqual(midiStep(.nan), 0)
        XCTAssertEqual(midiStep(-1), 0)
        XCTAssertEqual(midiStep(2), 127)
        XCTAssertEqual(midiStep(0.5), 64)
    }

    func testNameIsCappedAndCleaned() {
        XCTAssertEqual(hexDecoded(Array("4a4B".utf8)[...]), [0x4A, 0x4B])
        XCTAssertNil(hexDecoded(Array("4a4".utf8)[...]))
        XCTAssertNil(hexDecoded(Array("zz".utf8)[...]))
        // A cut character and a bidi override are dropped; the cap counts bytes.
        XCTAssertEqual(midiName(Array("a\u{202E}b\u{7} ".utf8)[...], maxBytes: 48), "ab")
        XCTAssertEqual(midiName(Array("abé".utf8)[...], maxBytes: 3), "ab")
    }
}

final class SwitchTitleTests: XCTestCase {
    func testMuteSaysWhatAPressDoes() {
        XCTAssertEqual(FLStudioSwitch.mute.title(on: false), DynamicText.mute)
        XCTAssertEqual(FLStudioSwitch.mute.title(on: true), DynamicText.unmute)
        XCTAssertEqual(FLStudioSwitch.solo.title(on: true), DynamicText.solo)
        XCTAssertEqual(FLStudioSwitch.arm.title(on: false), DynamicText.arm)
    }
}
