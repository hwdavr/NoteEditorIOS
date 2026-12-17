import XCTest

// MARK: Structure — note-editor UI_contract.md states UI-19 to UI-22 (rename sheet: ready, changed, pending, error)

/// The editor's Rename sheet, opened from More → Rename of an eligible saved note.
final class EditorRenameStateStructureTests: EditorJourneyTestCase {
    private static let noteName = "Groceries"

    /// Opens Rename from the More sheet of the eligible note and returns the rename field.
    private func openRename(extraRoutes: [FixtureRoute] = []) throws -> XCUIElement {
        try launchMoreHome(
            homePreview: try SharedScenario.load("home-preview-items.json"),
            syncSave: try SharedScenario.load("note-editor-sync-save.json"),
            extraRoutes: extraRoutes
        )
        _ = openMoreOfEligibleNote()
        XCTAssertTrue(waitUntilEnabled(app.buttons["editor_more_rename"]), "Rename is not enabled")
        app.buttons["editor_more_rename"].tap()
        let field = element("sheet_rename_field")
        XCTAssertTrue(field.waitForExistence(timeout: 10), "Rename did not open its sheet")
        return field
    }

    // state:editor-rename
    func testStructureOfEditorRename() throws {
        let field = try openRename()
        XCTAssertTrue(textElement(containing: "Rename").exists, "The Rename heading is missing")
        XCTAssertEqual(field.value as? String, Self.noteName, "The rename field is not the current title")
        XCTAssertTrue(app.buttons["sheet_cancel"].isEnabled, "Cancel is disabled")
        XCTAssertFalse(app.buttons["sheet_save"].isEnabled, "Save is enabled before a change")
        assertWindowIs390x844()
    }

    // state:editor-rename-changed
    func testStructureOfEditorRenameChanged() throws {
        let field = try openRename()
        retype(field, deleting: 0, typing: " list")
        XCTAssertEqual(field.value as? String, "Groceries list", "The rename field did not take the change")
        XCTAssertTrue(app.buttons["sheet_save"].isEnabled, "Save is disabled after a change")
        XCTAssertTrue(app.buttons["sheet_cancel"].isEnabled, "Cancel is disabled after a change")
        assertWindowIs390x844()
    }

    // state:editor-rename-pending
    func testStructureOfEditorRenamePending() throws {
        let field = try openRename(
            extraRoutes: [try itemMutationRoute("PATCH", "/v1/items/\(moreNoteID)/rename", hold: true)]
        )
        retype(field, deleting: 0, typing: " list")
        field.typeText("\n")
        XCTAssertTrue(
            waitForReceipt("PATCH", path: "/v1/items/\(moreNoteID)/rename"), "The rename was never sent"
        )
        let save = app.buttons["sheet_save"]
        XCTAssertTrue(save.waitForExistence(timeout: 10), "Save is missing while the rename runs")
        XCTAssertTrue(save.label.contains("Saving"), "Save does not show the running state: \(save.label)")
        XCTAssertFalse(save.isEnabled, "Save is enabled while the rename runs")
        XCTAssertFalse(field.isEnabled, "The field is editable while the rename runs")
        XCTAssertFalse(app.buttons["sheet_cancel"].isEnabled, "Cancel is enabled while the rename runs")
        fixture.releaseHeldResponses()
    }

    // state:editor-rename-error
    func testStructureOfEditorRenameError() throws {
        let field = try openRename(
            extraRoutes: [try itemMutationRoute("PATCH", "/v1/items/\(moreNoteID)/rename", status: 500)]
        )
        retype(field, deleting: 0, typing: " list")
        field.typeText("\n")
        XCTAssertTrue(element("sheet_edit_error").waitForExistence(timeout: 15), "The failed rename shows no error")
        XCTAssertTrue(textElement(containing: "rename it").exists, "The rename error message is missing")
        let save = app.buttons["sheet_save"]
        XCTAssertTrue(save.isEnabled, "Retry is disabled after a failed rename")
        XCTAssertEqual(save.label, "Retry", "Save does not offer Retry after a failed rename")
        XCTAssertTrue(app.buttons["sheet_cancel"].isEnabled, "Cancel is disabled after a failed rename")
        XCTAssertEqual(field.value as? String, "Groceries list", "The failed rename lost the changed name")
    }
}
