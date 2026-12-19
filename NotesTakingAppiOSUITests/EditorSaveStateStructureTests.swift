import XCTest

// MARK: Structure — note-editor UI_contract.md states UI-05 (save error), UI-07 (unsupported) and UI-28 (draft
// write error)

/// The save, unsupported-content and local-draft failure frames, reached through the routes of the save, existing-note
/// and draft journey classes.
final class EditorSaveStateStructureTests: EditorJourneyTestCase {
    // state:editor-save-error
    func testStructureOfEditorSaveError() throws {
        let syncSave = try SharedScenario.load("note-editor-sync-save.json")
        try launchSaveHome(
            scenario: syncSave,
            items: [try draftItem()],
            refetches: Array(repeating: [try savedCopy(noteSyncID)], count: 6),
            patchOutcomes: ["read-only"]
        )
        openHomeNote(containing: "Draft")
        editDraftAndWaitForFirstSave()
        XCTAssertTrue(waitForPatches(1), "The failed save was never sent")
        let retry = element("editor_retry")
        XCTAssertTrue(retry.waitForExistence(timeout: 15), "The save failure dialog did not offer Retry")
        XCTAssertTrue(textElement(containing: "save changes").exists, "The save failure title is missing")
        XCTAssertTrue(textElement(containing: "draft is kept").exists, "The kept-draft message is missing")
        XCTAssertEqual(retry.frame.midX, 195, accuracy: 8, "Retry is not centred in the failure dialog")
        XCTAssertEqual(patchReceipts.count, 1, "The failed save was sent more than once")
        assertWindowIs390x844()
    }

    // state:editor-unsupported
    func testStructureOfEditorUnsupported() throws {
        let rich = try SharedScenario.load("home-preview-rich-content.json")
        guard let mock = (rich.json["apiMocks"] as? [[String: Any]])?.first,
              let richItems = mock["response"] as? [[String: Any]],
              let unsupported = richItems.first(where: { $0["id"] as? String == "note-unsupported-document" }),
              let raw = unsupported["content"] as? String else {
            throw SharedScenarioError.malformed("home-preview-rich-content.json#note-unsupported-document")
        }
        let (title, body) = try launchExistingEditor(
            scenario: try SharedScenario.load("home-preview-items.json"),
            id: "us2-ac028-note", title: "Unsupported document", body: raw
        )
        XCTAssertTrue(textElement(containing: "Editing unavailable").exists, "The unsupported notice is missing")
        XCTAssertFalse(title.isEnabled, "The unsupported title is editable")
        XCTAssertFalse(body.isEnabled, "The unsupported body is editable")
        XCTAssertEqual(body.value as? String, raw, "The raw unsupported document was modified")
        XCTAssertFalse(app.buttons["editor_document_outline"].exists, "The retired document outline shows")
        assertToolbarDisabled()
        assertTopBar(app.buttons["editor_back"])
        XCTAssertTrue(fixture.receipts.allSatisfy { $0.method == "GET" }, "Opening unsupported content sent a mutation")
    }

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
