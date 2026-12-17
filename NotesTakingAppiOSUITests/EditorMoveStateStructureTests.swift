import XCTest

// MARK: Structure — note-editor UI_contract.md states UI-23 to UI-27 (Move to picker: ready, loading, empty,
// pending, error)

/// The Move to picker opened from More → Move to of an eligible saved note.
final class EditorMoveStateStructureTests: EditorJourneyTestCase {
    /// Launches on Home with the note and `items`. The Home list and the editor's own load come first; the picker's
    /// own list load is the third list request, withheld when `holdDestinations` is set.
    private func launchMove(
        items: [[String: Any]], holdDestinations: Bool = false, extraRoutes: [FixtureRoute] = []
    ) throws {
        let homePreview = try SharedScenario.load("home-preview-items.json")
        let home = try NotesFixture.homePreviewSteps(scenario: homePreview, items: items)
        let held = try NotesFixture.homePreviewSteps(scenario: homePreview, items: items, holdFirst: true)
        let refetches = Array(repeating: home, count: 5).flatMap { $0 }
        try launchMoreHome(
            homePreview: homePreview,
            syncSave: try SharedScenario.load("note-editor-sync-save.json"),
            items: items,
            listSteps: home + home + (holdDestinations ? held : home) + refetches,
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

    // state:editor-move-ready
    func testStructureOfEditorMoveReady() throws {
        try launchMove(items: [try moreNote()] + folderTreeItems())
        openMove()
        XCTAssertTrue(destinations.firstMatch.waitForExistence(timeout: 10), "The picker lists no destinations")
        let rows = destinations.allElementsBoundByIndex
        XCTAssertGreaterThanOrEqual(rows.count, 3, "The folder tree is incomplete")
        XCTAssertTrue(rows.contains { $0.isEnabled }, "No destination is selectable")
        XCTAssertTrue(rows.contains { !$0.isEnabled }, "The current location is not disabled")
        XCTAssertFalse(app.buttons["move_confirm_button"].isEnabled, "Move is enabled before a destination is chosen")
        XCTAssertTrue(app.buttons["move_back_button"].exists, "Back is missing from the picker")
        assertWindowIs390x844()
    }

    // state:editor-move-loading
    func testStructureOfEditorMoveLoading() throws {
        try launchMove(items: [try moreNote()] + folderTreeItems(), holdDestinations: true)
        openMove()
        XCTAssertTrue(element("move_loading").waitForExistence(timeout: 15), "The picker shows no loading state")
        XCTAssertTrue(textElement(containing: "Loading folders").exists, "The loading label is missing")
        XCTAssertEqual(destinations.count, 0, "Destinations show before the folders load")
        XCTAssertFalse(app.buttons["move_confirm_button"].isEnabled, "Move is enabled while the folders load")
        fixture.releaseHeldResponses()
    }

    // state:editor-move-empty
    func testStructureOfEditorMoveEmpty() throws {
        try launchMove(items: [try moreNote()])
        openMove()
        XCTAssertTrue(destinations.firstMatch.waitForExistence(timeout: 10), "The picker lists no destinations")
        XCTAssertEqual(destinations.count, 1, "Only My Notes should be listed")
        let myNotes = destinations.firstMatch
        XCTAssertTrue(myNotes.label.contains("My Notes"), "The only destination is not My Notes: \(myNotes.label)")
        XCTAssertFalse(myNotes.isEnabled, "The current location is selectable")
        XCTAssertFalse(app.buttons["move_confirm_button"].isEnabled, "Move is enabled with no destination")
        assertWindowIs390x844()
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

    // state:editor-move-error
    func testStructureOfEditorMoveError() throws {
        try launchMove(
            items: [try moreNote()] + folderTreeItems(),
            extraRoutes: [try itemMutationRoute("PATCH", "/v1/items/\(moreNoteID)/move", status: 500)]
        )
        openMove()
        chooseDestination("Ideas")
        app.buttons["move_confirm_button"].tap()
        XCTAssertTrue(element("move_error").waitForExistence(timeout: 15), "The failed move shows no error")
        XCTAssertTrue(textElement(containing: "move it").exists, "The move error message is missing")
        let confirm = app.buttons["move_confirm_button"]
        XCTAssertTrue(confirm.isEnabled, "Retry is disabled after a failed move")
        XCTAssertEqual(confirm.label, "Retry", "Move does not offer Retry after a failed move")
    }
}
