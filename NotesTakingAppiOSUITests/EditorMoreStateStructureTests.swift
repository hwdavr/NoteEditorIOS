import XCTest

// MARK: Structure — note-editor UI_contract.md states UI-12 to UI-18 (More sheet, its pending and error states)

/// The More sheet and its outcomes, reached through the More routes of EditorMoreActionsJourneyTests.
final class EditorMoreStateStructureTests: EditorJourneyTestCase {
    private let deferredRows = [
        "editor_more_share", "editor_more_add_comment", "editor_more_view_comments", "editor_more_export"
    ]

    // state:editor-more-sheet
    func testStructureOfEditorMoreSheet() throws {
        try launchMoreHome(
            homePreview: try SharedScenario.load("home-preview-items.json"),
            syncSave: try SharedScenario.load("note-editor-sync-save.json")
        )
        _ = openMoreOfEligibleNote()
        XCTAssertTrue(app.buttons["editor_more"].exists, "More is missing from the editor")
        for identifier in Self.moreMutationIDs {
            XCTAssertTrue(waitUntilEnabled(app.buttons[identifier]), "More action \(identifier) is not enabled")
        }
        for identifier in deferredRows {
            XCTAssertFalse(app.buttons[identifier].isEnabled, "Deferred row \(identifier) is enabled")
        }
        assertTopBarBehindScrim(app.buttons["editor_back"])
        assertWindowIs390x844()
    }

    // state:editor-more-favorite
    func testStructureOfEditorMoreFavorite() throws {
        try launchMoreHome(
            homePreview: try SharedScenario.load("home-preview-items.json"),
            syncSave: try SharedScenario.load("note-editor-sync-save.json"),
            items: [try moreNote(favorite: true)]
        )
        _ = openMoreOfEligibleNote()
        let favorite = app.buttons["editor_more_favorite"]
        XCTAssertTrue(waitUntilEnabled(favorite), "Favorite is not enabled for an eligible note")
        XCTAssertTrue(
            favorite.label.contains("Remove from Favorites"),
            "The favorite row does not offer removal: \(favorite.label)"
        )
        for identifier in ["editor_more_move", "editor_more_rename", "editor_more_archive"] {
            XCTAssertTrue(waitUntilEnabled(app.buttons[identifier]), "More action \(identifier) is not enabled")
        }
        for identifier in deferredRows {
            XCTAssertFalse(app.buttons[identifier].isEnabled, "Deferred row \(identifier) is enabled")
        }
        assertWindowIs390x844()
    }

    // state:editor-more-guarded
    func testStructureOfEditorMoreGuarded() throws {
        let scenario = try SharedScenario.load("home-preview-items.json")
        let (title, body) = try launchNewDraftEditor(scenario: scenario, writeFailure: "never")
        title.tap()
        title.typeText("Guarded note")
        body.tap()
        body.typeText("Guarded body")
        assertPendingSync()
        app.buttons["editor_more"].tap()
        XCTAssertTrue(element("editor_more_sheet").waitForExistence(timeout: 10), "More did not open")
        for identifier in Self.moreMutationIDs + deferredRows {
            XCTAssertFalse(app.buttons[identifier].isEnabled, "\(identifier) is enabled in the guarded sheet")
        }
        assertOnlyDraftCreation("A guarded More state reached the service")
    }

    // state:editor-more-favorite-pending
    func testStructureOfEditorMoreFavoritePending() throws {
        try launchMoreHome(
            homePreview: try SharedScenario.load("home-preview-items.json"),
            syncSave: try SharedScenario.load("note-editor-sync-save.json"),
            hold: true
        )
        let sheet = openMoreOfEligibleNote()
        XCTAssertTrue(waitUntilEnabled(app.buttons["editor_more_favorite"]), "Favorite is not enabled")
        app.buttons["editor_more_favorite"].tap()
        XCTAssertTrue(
            waitForReceipt("PATCH", path: "/v1/items/\(moreNoteID)/favorite"), "The favorite request was never sent"
        )
        XCTAssertTrue(element("item_action_progress").waitForExistence(timeout: 10), "Favorite shows no progress")
        for identifier in ["editor_more_move", "editor_more_rename", "editor_more_archive"] {
            XCTAssertTrue(
                waitUntilDisabled(app.buttons[identifier]), "\(identifier) stayed enabled while Favorite runs"
            )
        }
        sheet.swipeDown()
        XCTAssertTrue(sheet.exists, "The sheet dismissed while its request was in flight")
        fixture.releaseHeldResponses()
    }

    // state:editor-more-archive-pending
    func testStructureOfEditorMoreArchivePending() throws {
        try launchMoreHome(
            homePreview: try SharedScenario.load("home-preview-items.json"),
            syncSave: try SharedScenario.load("note-editor-sync-save.json"),
            extraRoutes: [try itemMutationRoute("DELETE", "/v1/items/\(moreNoteID)", hold: true)]
        )
        let sheet = openMoreOfEligibleNote()
        XCTAssertTrue(waitUntilEnabled(app.buttons["editor_more_archive"]), "Archive is not enabled")
        app.buttons["editor_more_archive"].tap()
        XCTAssertTrue(
            waitForReceipt("DELETE", path: "/v1/items/\(moreNoteID)"), "The archive request was never sent"
        )
        XCTAssertTrue(element("item_action_progress").waitForExistence(timeout: 10), "Archive shows no progress")
        for identifier in ["editor_more_favorite", "editor_more_move", "editor_more_rename"] {
            XCTAssertTrue(
                waitUntilDisabled(app.buttons[identifier]), "\(identifier) stayed enabled while Archive runs"
            )
        }
        sheet.swipeDown()
        XCTAssertTrue(sheet.exists, "The sheet dismissed while its request was in flight")
        fixture.releaseHeldResponses()
    }

    // state:editor-more-favorite-error
    func testStructureOfEditorMoreFavoriteError() throws {
        try launchMoreHome(
            homePreview: try SharedScenario.load("home-preview-items.json"),
            syncSave: try SharedScenario.load("note-editor-sync-save.json"),
            failing: true
        )
        _ = openMoreOfEligibleNote()
        XCTAssertTrue(waitUntilEnabled(app.buttons["editor_more_favorite"]), "Favorite is not enabled")
        app.buttons["editor_more_favorite"].tap()
        XCTAssertTrue(element("item_action_failed_dialog").waitForExistence(timeout: 15), "No failure dialog")
        XCTAssertTrue(textElement(containing: "update favorite").exists, "The dialog does not name the favorite")
        XCTAssertTrue(textElement(containing: "Nothing was changed").exists, "The dialog message is missing")
        XCTAssertTrue(app.buttons["item_action_failed_ok"].exists, "The dialog offers no OK")
        XCTAssertFalse(element("editor_more_sheet").exists, "More stayed open behind the failure dialog")
        assertTopBarBehindScrim(app.buttons["editor_back"])
    }

    // state:editor-more-archive-error
    func testStructureOfEditorMoreArchiveError() throws {
        try launchMoreHome(
            homePreview: try SharedScenario.load("home-preview-items.json"),
            syncSave: try SharedScenario.load("note-editor-sync-save.json"),
            extraRoutes: [try itemMutationRoute("DELETE", "/v1/items/\(moreNoteID)", status: 500)]
        )
        _ = openMoreOfEligibleNote()
        XCTAssertTrue(waitUntilEnabled(app.buttons["editor_more_archive"]), "Archive is not enabled")
        app.buttons["editor_more_archive"].tap()
        XCTAssertTrue(element("item_action_failed_dialog").waitForExistence(timeout: 15), "No failure dialog")
        XCTAssertTrue(textElement(containing: "archive note").exists, "The dialog does not name the archive")
        XCTAssertTrue(textElement(containing: "Nothing was changed").exists, "The dialog message is missing")
        XCTAssertTrue(app.buttons["item_action_failed_ok"].exists, "The dialog offers no OK")
        XCTAssertFalse(element("editor_more_sheet").exists, "More stayed open behind the failure dialog")
        assertTopBarBehindScrim(app.buttons["editor_back"])
    }
}
