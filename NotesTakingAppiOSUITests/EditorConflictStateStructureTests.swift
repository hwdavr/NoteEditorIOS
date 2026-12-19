import XCTest

// MARK: Structure — note-editor UI_contract.md states UI-08, UI-09, UI-10 and UI-11 (conflict recovery)

/// The conflict frames, reached through the save route of EditorConflictJourneyTests. These checks cover each state's
/// controls, their order and geometry; the journey classes own the behaviour.
final class EditorConflictStateStructureTests: EditorJourneyTestCase {
    /// Opens the draft note and saves its edit, which the server answers with a conflict. The first save is held: the
    /// autosave fires 800 ms after an edit, and a 409 that arrives while the body is still being typed takes keyboard
    /// focus, so both edits are typed first and the held conflict is released afterwards. The draft keeps both edits
    /// because the conflict captures the text on screen when it arrives.
    private func openConflictedDraft(afterEditor: [NotesStep] = []) throws {
        let syncSave = try SharedScenario.load("note-editor-sync-save.json")
        try launchSaveHome(
            scenario: syncSave, items: [try draftItem()], patchOutcomes: ["conflict"], afterEditor: afterEditor,
            heldPatch: 0
        )
        openHomeNote(containing: "Draft")
        let title = app.textFields["editor_title"]
        let body = app.textViews["editor_body"]
        XCTAssertTrue(title.waitForExistence(timeout: 15), "The production editor did not open")
        XCTAssertTrue(body.waitForExistence(timeout: 15), "The production editor body did not appear")
        retype(title, deleting: 5, typing: "Plan")
        XCTAssertTrue(
            app.keyboards.firstMatch.waitForExistence(timeout: 10), "The keyboard did not stay up after the title"
        )
        retype(body, deleting: 5, typing: "Second", multiline: true)
        XCTAssertTrue(waitForReceipt("PATCH", path: "/v1/notes/\(noteSyncID)"), "The edited note was never sent")
        fixture.releaseHeldResponses()
    }

    // state:editor-conflict
    func testStructureOfEditorConflict() throws {
        try openConflictedDraft()
        let draft = element("editor_view_draft")
        let latest = element("editor_view_latest")
        XCTAssertTrue(draft.waitForExistence(timeout: 15), "The conflict dialog did not offer View draft")
        XCTAssertTrue(latest.exists, "The conflict dialog did not offer View latest")
        XCTAssertTrue(textElement(containing: "Changes conflict").exists, "The conflict title is missing")
        XCTAssertTrue(textElement(containing: "both kept").exists, "The conflict message is missing")
        XCTAssertEqual(draft.frame.midY, latest.frame.midY, accuracy: 4, "The conflict actions are not in one row")
        XCTAssertGreaterThan(latest.frame.minX, draft.frame.minX, "View latest is not the trailing primary action")
        assertPairedDialogActions(draft, latest)
        assertTopBarBehindScrim(app.buttons["editor_back"])
        assertWindowIs390x844()
    }

    // state:editor-conflict-draft
    func testStructureOfEditorConflictDraft() throws {
        try openConflictedDraft()
        XCTAssertTrue(
            element("editor_view_draft").waitForExistence(timeout: 15), "The conflict dialog did not offer View draft"
        )
        app.buttons["editor_view_draft"].tap()
        let title = element("editor_draft_title")
        XCTAssertTrue(title.waitForExistence(timeout: 10), "The draft view did not open")
        XCTAssertEqual(title.label, "Plan", "The draft title is not the edited title")
        XCTAssertEqual(element("editor_draft_body").label, "First\nSecond", "The draft body is not the edited body")

        let copy = app.buttons["editor_copy_draft"]
        let latest = app.buttons["editor_view_latest"]
        XCTAssertTrue(copy.waitForExistence(timeout: 10), "The draft view offers no Copy")
        XCTAssertTrue(latest.exists, "The draft view offers no View latest")
        XCTAssertTrue(copy.isEnabled && latest.isEnabled, "Copy or View latest is disabled")
        XCTAssertLessThan(copy.frame.minX, latest.frame.minX, "Copy is not the leading primary action")
        XCTAssertEqual(copy.frame.width, 171, accuracy: 9, "Copy is not half of the content row")
        XCTAssertEqual(latest.frame.width, 171, accuracy: 9, "View latest is not half of the content row")
        XCTAssertEqual(latest.frame.minX - copy.frame.maxX, 16, accuracy: 4, "Copy and View latest are not 16 pt apart")
        XCTAssertFalse(app.buttons["editor_tool_undo"].exists, "The draft view shows the bottom toolbar")
        assertTopBar(app.buttons["editor_back"])
        assertWindowIs390x844()
    }

    // state:editor-conflict-latest
    func testStructureOfEditorConflictLatest() throws {
        try openConflictedDraft(afterEditor: [try latestStep()])
        let latest = element("editor_view_latest")
        XCTAssertTrue(latest.waitForExistence(timeout: 15), "The conflict dialog did not offer View latest")
        latest.tap()
        let title = app.textFields["editor_title"]
        XCTAssertTrue(title.waitForExistence(timeout: 15), "The latest version did not open")
        XCTAssertEqual(title.value as? String, "Server title", "The latest title is not the saved title")
        XCTAssertEqual(app.textViews["editor_body"].value as? String, "Server text", "The latest body is not saved")
        let draft = app.buttons["editor_view_draft"]
        XCTAssertTrue(draft.waitForExistence(timeout: 10), "The latest version offers no View draft")
        XCTAssertTrue(draft.isEnabled, "View draft is disabled")
        XCTAssertEqual(draft.frame.width, 358, accuracy: 18, "View draft does not span the content width")
        assertToolbarDisabled()
        assertTopBar(app.buttons["editor_back"])
        assertWindowIs390x844()
    }

    // state:editor-conflict-error
    func testStructureOfEditorConflictError() throws {
        try openConflictedDraft(afterEditor: [try latestStep(500)])
        let latest = element("editor_view_latest")
        XCTAssertTrue(latest.waitForExistence(timeout: 15), "The conflict dialog did not offer View latest")
        latest.tap()
        let retry = element("editor_latest_retry")
        let draft = element("editor_view_draft")
        XCTAssertTrue(retry.waitForExistence(timeout: 15), "The failed latest load offers no Retry")
        XCTAssertTrue(draft.exists, "The failed latest load offers no View draft")
        XCTAssertTrue(textElement(containing: "load latest version").exists, "The latest load error is missing")
        XCTAssertTrue(textElement(containing: "draft is kept").exists, "The kept-draft message is missing")
        assertPairedDialogActions(draft, retry)
        assertTopBarBehindScrim(app.buttons["editor_back"])
        assertWindowIs390x844()
    }
}
