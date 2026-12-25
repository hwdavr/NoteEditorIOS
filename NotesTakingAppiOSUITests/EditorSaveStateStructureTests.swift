import XCTest

// MARK: Structure — note-editor UI_contract.md states UI-05 (save error), UI-07 (unsupported) and UI-28 (draft
// write error)

/// The save, unsupported-content and local-draft failure frames, reached through the routes of the save, existing-note
/// and draft journey classes.
/// The other states of this contract are checked in process, in EditorStateLayoutTests.
final class EditorSaveStateStructureTests: EditorJourneyTestCase {
    // state:editor-draft-write-error
    func testStructureOfEditorDraftWriteError() throws {
        let scenario = try SharedScenario.load("home-preview-items.json")
        try scenario.requireScenarioID("home-preview-items")
        let (title, body) = try launchNewDraftEditor(scenario: scenario, writeFailure: "always")
        title.tap()
        title.typeText(draftTitle)
        body.tap()
        body.typeText(draftBody)
        XCTAssertTrue(
            element("editor_draft_banner").waitForExistence(timeout: 15), "The failed draft write showed no banner"
        )
        XCTAssertTrue(element("editor_retry").exists, "The draft banner offered no Retry")
        app.buttons["editor_back"].tap()

        let discard = element("editor_draft_discard")
        let retry = element("editor_draft_retry")
        XCTAssertTrue(retry.waitForExistence(timeout: 15), "Failed local persistence did not offer Retry")
        XCTAssertTrue(discard.exists, "Failed local persistence did not offer Discard")
        XCTAssertTrue(textElement(containing: "not saved locally").exists, "The local draft failure title is missing")
        XCTAssertTrue(textElement(containing: "still here").exists, "The local draft failure message is missing")
        assertPairedDialogActions(discard, retry)
        XCTAssertEqual(title.value as? String, draftTitle, "The unsaved title is not kept behind the dialog")
        XCTAssertEqual(body.value as? String, draftBody, "The unsaved body is not kept behind the dialog")
        XCTAssertTrue(fixture.receipts.allSatisfy { $0.method == "GET" }, "A local draft failure sent a mutation")
    }
}
