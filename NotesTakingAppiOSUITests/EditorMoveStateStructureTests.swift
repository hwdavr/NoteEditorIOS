import XCTest

// MARK: Structure — note-editor UI_contract.md states UI-23 to UI-27 (Move to picker: ready, loading, empty,
// pending, error)

/// The Move to picker opened from More → Move to of an eligible saved note.
/// The other states of this contract are checked in process, in EditorSheetLayoutTests.
final class EditorMoveStateStructureTests: EditorJourneyTestCase {
    /// Launches on Home with the note and `items`.
    private func launchMove(items: [[String: Any]], extraRoutes: [FixtureRoute]) throws {
        let homePreview = try SharedScenario.load("home-preview-items.json")
        let home = try NotesFixture.homePreviewSteps(scenario: homePreview, items: items)
        let refetches = Array(repeating: home, count: 5).flatMap { $0 }
        try launchMoreHome(
            homePreview: homePreview,
            syncSave: try SharedScenario.load("note-editor-sync-save.json"),
            items: items,
            listSteps: home + home + home + refetches,
            extraRoutes: extraRoutes
        )
    }

    /// The picker's destination rows.
    private var destinations: XCUIElementQuery { app.buttons.matching(identifier: "move_destination") }

    /// Opens Move to from the More sheet of the eligible note.
    private func openMove() {
        _ = openMoreOfEligibleNote()
        XCTAssertTrue(waitUntilEnabled(app.buttons["editor_more_move"]), "Move to is not enabled")
        app.buttons["editor_more_move"].tap()
        XCTAssertTrue(element("move_screen").waitForExistence(timeout: 10), "Move to did not open")
    }

    /// Taps the destination whose label contains `name`.
    private func chooseDestination(_ name: String) {
        let row = destinations.matching(NSPredicate(format: "label CONTAINS %@", name)).firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 10), "\(name) is not a destination")
        row.tap()
    }

    // state:editor-move-pending
    func testStructureOfEditorMovePending() throws {
        try launchMove(
            items: [try moreNote()] + folderTreeItems(),
            extraRoutes: [try itemMutationRoute("PATCH", "/v1/items/\(moreNoteID)/move", hold: true)]
        )
        openMove()
        chooseDestination("Ideas")
        app.buttons["move_confirm_button"].tap()
        XCTAssertTrue(waitForReceipt("PATCH", path: "/v1/items/\(moreNoteID)/move"), "The move was never sent")
        let confirm = app.buttons["move_confirm_button"]
        XCTAssertTrue(confirm.label.contains("Moving"), "Move does not show the running state: \(confirm.label)")
        XCTAssertFalse(confirm.isEnabled, "Move is enabled while the move runs")
        XCTAssertFalse(app.buttons["move_back_button"].isEnabled, "Back is enabled while the move runs")
        for row in destinations.allElementsBoundByIndex {
            XCTAssertFalse(row.isEnabled, "A destination is enabled while the move runs")
        }
        fixture.releaseHeldResponses()
    }
}
