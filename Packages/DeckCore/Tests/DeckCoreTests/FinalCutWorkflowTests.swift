import XCTest
@testable import DeckCore

final class FinalCutWorkflowTests: XCTestCase {
    func testWorkflowSlotsUseFixedDefaultShortcuts() {
        let bindings: [(FinalCutKey, Int, Set<KeyboardShortcut.Modifier>)] = [
            (.focusBrowser, 18, [.command]),
            (.focusTimeline, 19, [.command]),
            (.previousBrowserClip, 126, []),
            (.nextBrowserClip, 125, []),
            (.goToBeginning, 115, [.function]),
            (.selectClipRange, 7, []),
            (.clearRange, 7, [.option]),
            (.append, 14, []),
            (.playSelection, 44, []),
            (.skimming, 1, []),
            (.selectLeftEdge, 33, []),
            (.selectRightEdge, 30, []),
            (.selectBothEdges, 42, []),
            (.nudgeLeft, 43, []),
            (.nudgeRight, 47, []),
        ]
        let controls = DynamicLayout.controls(.finalCut, grid: Grid(columns: 5, rows: 3))
        for (key, code, modifiers) in bindings {
            let controlID = "deckos.finalCut.\(key.rawValue)"
            XCTAssertEqual(controls.filter { $0.controlID == controlID }.count, 1, controlID)
            XCTAssertEqual(key.shortcut, KeyboardShortcut(keyCode: code, modifiers: modifiers), controlID)
        }
    }
}
