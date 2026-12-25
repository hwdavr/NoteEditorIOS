import XCTest

// MARK: Structure — note-editor UI_contract.md states UI-08, UI-09, UI-10 and UI-11 (conflict recovery)

/// The conflict frames, reached through the save route of EditorConflictJourneyTests. These checks cover each state's
/// controls, their order and geometry; the journey classes own the behaviour.
/// The other states of this contract are checked in process, in EditorStateLayoutTests.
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
