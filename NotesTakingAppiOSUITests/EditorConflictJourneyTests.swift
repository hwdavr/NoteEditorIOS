import XCTest

// MARK: US-2 conflict recovery (group 2): TC-US-2-07, TC-US-2-08, TC-US-2-09, TC-US-2-22

final class EditorConflictJourneyTests: EditorJourneyTestCase {
    // note-editor#AC-025 intent#SC-002
    /// A save the server rejects as stale stops the automatic overwrite; the dialog offers the draft and the latest
    /// version.
    func testConflictStopsOverwriteAndOffersDraftAndLatest() throws {
        let syncSave = try SharedScenario.load("note-editor-sync-save.json")
        try launchSaveHome(scenario: syncSave, items: [try draftItem()], patchOutcomes: ["conflict"], heldPatch: 0)

        openHomeNote(containing: "Draft")
        editDraftAndWaitForFirstSave(answerAfterEdit: true)
        XCTAssertTrue(app.buttons["editor_view_draft"].waitForExistence(timeout: 15),
                "The conflict dialog did not offer the draft")
        XCTAssertTrue(app.buttons["editor_view_latest"].exists, "The conflict dialog did not offer the latest version")

        // The save loop ends with the 409 and a new request needs a new trigger, so a request after the 409 would
        // already be in the receipts once the dialog is shown.
        XCTAssertEqual(patchReceipts.count, 1, "An overwrite request followed the 409")
        let sent = try jsonObject(patchReceipts.first?.body)
        XCTAssertEqual(sent["expectedVersion"] as? Int, 1, "The conflicting save did not carry the base revision")

        app.buttons["editor_view_draft"].tap()
        let draftTitle = app.staticTexts["editor_draft_title"]
        let draftBody = app.staticTexts["editor_draft_body"]
        XCTAssertTrue(draftTitle.waitForExistence(timeout: 10), "The draft view did not open")
        XCTAssertEqual(draftTitle.label, "Plan", "The draft view lost the edited title")
        XCTAssertEqual(draftBody.label, "First\nSecond", "The draft view lost the edited body")
        XCTAssertEqual(patchReceipts.count, 1, "Viewing the draft sent a save")
    }

    // note-editor#AC-026 intent#SC-002
    /// Both versions stay available: the latest loads without a merge, the draft text is copied into it, and the save
    /// uses the latest revision.
    func testConflictDraftCopiedIntoLatestSavesOnLatestRevision() throws {
        let syncSave = try SharedScenario.load("note-editor-sync-save.json")
        try launchSaveHome(scenario: syncSave, items: [try draftItem()], patchOutcomes: ["conflict", "saved"],
                afterEditor: [try latestStep()], heldPatch: 0)

        openHomeNote(containing: "Draft")
        editDraftAndWaitForFirstSave(answerAfterEdit: true)
        XCTAssertTrue(app.buttons["editor_view_draft"].waitForExistence(timeout: 15),
                "The conflict dialog did not offer the draft")
        app.buttons["editor_view_draft"].tap()
        XCTAssertTrue(
            app.buttons["editor_copy_draft"].waitForExistence(timeout: 10), "The draft view did not offer Copy"
        )
        app.buttons["editor_copy_draft"].tap()
        app.buttons["editor_view_latest"].tap()

        let title = app.textFields["editor_title"]
        let body = app.textViews["editor_body"]
        XCTAssertTrue(app.buttons["editor_view_draft"].waitForExistence(timeout: 15),
                "The latest version did not keep the draft available")
        XCTAssertEqual(title.value as? String, "Server title", "The latest version did not load its title")
        XCTAssertEqual(body.value as? String, "Server text",
                "The latest version was merged with the draft automatically")
        XCTAssertEqual(patchReceipts.count, 1, "Loading the latest version sent a save")

        body.tap()
        // A press straight after the tap selects the word, and the paste would replace it.
        _ = app.keyboards.firstMatch.waitForExistence(timeout: 3)
        body.press(forDuration: 1.2)
        let paste = app.menuItems["Paste"]
        XCTAssertTrue(paste.waitForExistence(timeout: 5), "The paste action did not appear for the latest version")
        paste.tap()

        XCTAssertTrue(waitForPatches(2), "The copied text was never saved")
        let saved = try jsonObject(patchReceipts[1].body)
        XCTAssertEqual(saved["expectedVersion"] as? Int, 3, "The save did not use the latest base revision")
        XCTAssertEqual(saved["name"] as? String, "Server title", "The save changed the latest title")
        let lines = try paragraphs(of: saved["content"] as? String).joined(separator: "|")
        XCTAssertTrue(lines.contains("Server text"), "The save lost the latest text: \(lines)")
        XCTAssertTrue(lines.contains("Second"), "The save lost the copied draft text: \(lines)")
    }

    // note-editor#AC-027 intent#SC-002
    /// A failed latest-version load keeps the draft and shows Retry; Retry then loads the latest version.
    func testLatestVersionLoadFailureKeepsDraftAndRetryLoadsLatest() throws {
        let syncSave = try SharedScenario.load("note-editor-sync-save.json")
        try launchSaveHome(
            scenario: syncSave,
            items: [try draftItem()], patchOutcomes: ["conflict"],
            afterEditor: [try latestStep(500), try latestStep(500), try latestStep(200)],
            heldPatch: 0
        )

        openHomeNote(containing: "Draft")
        editDraftAndWaitForFirstSave(answerAfterEdit: true)
        XCTAssertTrue(app.buttons["editor_view_latest"].waitForExistence(timeout: 15),
                "The conflict dialog did not offer the latest version")
        app.buttons["editor_view_latest"].tap()
        XCTAssertTrue(app.buttons["editor_latest_retry"].waitForExistence(timeout: 15),
                "The failed latest load showed no Retry")
        XCTAssertTrue(app.buttons["editor_view_draft"].exists, "The failed latest load removed the draft")

        app.buttons["editor_view_draft"].tap()
        XCTAssertEqual(app.staticTexts["editor_draft_body"].waitForExistence(timeout: 10) ? "shown" : "missing",
                "shown",
                       "The draft is not available after the failed latest load")
        app.buttons["editor_view_latest"].tap()
        XCTAssertTrue(app.buttons["editor_latest_retry"].waitForExistence(timeout: 15),
                "The second failed load showed no Retry")

        app.buttons["editor_latest_retry"].tap()
        let title = app.textFields["editor_title"]
        XCTAssertTrue(title.waitForExistence(timeout: 15), "Retry did not load the latest version")
        XCTAssertEqual(title.value as? String, "Server title", "Retry did not load the latest title")
        XCTAssertEqual(app.textViews["editor_body"].value as? String, "Server text",
                "Retry did not load the latest text")
        XCTAssertTrue(patchReceipts.count == 1, "A failed or retried load sent a save")
    }

    // note-editor#AC-042 intent#SC-002
    /// Once the latest version is saved, the conflicting draft is no longer unresolved: View draft is gone and More
    /// actions are enabled.
    func testSavedLatestVersionEndsConflictDraftAndReleasesMoreActions() throws {
        let syncSave = try SharedScenario.load("note-editor-sync-save.json")
        try launchSaveHome(scenario: syncSave, items: [try draftItem()], patchOutcomes: ["conflict", "saved"],
                afterEditor: [try latestStep()], heldPatch: 0)

        openHomeNote(containing: "Draft")
        editDraftAndWaitForFirstSave(answerAfterEdit: true)
        XCTAssertTrue(app.buttons["editor_view_latest"].waitForExistence(timeout: 15),
                "The conflict dialog did not offer the latest version")
        app.buttons["editor_view_latest"].tap()
        let title = app.textFields["editor_title"]
        XCTAssertTrue(title.waitForExistence(timeout: 15), "The latest version did not open")
        XCTAssertEqual(title.value as? String, "Server title", "The latest version did not load its title")

        retype(title, deleting: 0, typing: " edited")
        XCTAssertTrue(waitForPatches(2), "The edit on the latest version was never saved")
        let saved = try jsonObject(patchReceipts[1].body)
        XCTAssertEqual(saved["expectedVersion"] as? Int, 3, "The save did not use the latest base revision")
        XCTAssertTrue(
            app.buttons["editor_view_draft"].waitForNonExistence(timeout: 15),
            "View draft is still offered after the latest version was saved"
        )

        app.buttons["editor_more"].tap()
        XCTAssertTrue(app.descendants(matching: .any)["editor_more_sheet"].waitForExistence(timeout: 10),
                "More did not open")
        for identifier in ["editor_more_favorite", "editor_more_move", "editor_more_rename", "editor_more_archive"] {
            XCTAssertTrue(
                waitUntilEnabled(app.buttons[identifier]),
                "More action \(identifier) is still blocked after the conflicting draft was resolved"
            )
        }
        XCTAssertEqual(patchReceipts.count, 2, "The resolved draft sent an extra save")
    }

    // note-editor#AC-042 intent#SC-002
    /// A failed save of the latest version leaves the conflicting draft unresolved: the save error shows and More
    /// stays blocked.
    func testFailedSaveAfterConflictKeepsDraftUnresolvedAndMoreBlocked() throws {
        let syncSave = try SharedScenario.load("note-editor-sync-save.json")
        try launchSaveHome(scenario: syncSave, items: [try draftItem()], patchOutcomes: ["conflict", "read-only"],
                afterEditor: [try latestStep()], heldPatch: 0)

        openHomeNote(containing: "Draft")
        editDraftAndWaitForFirstSave(answerAfterEdit: true)
        XCTAssertTrue(app.buttons["editor_view_latest"].waitForExistence(timeout: 15),
                "The conflict dialog did not offer the latest version")
        app.buttons["editor_view_latest"].tap()
        let title = app.textFields["editor_title"]
        XCTAssertTrue(title.waitForExistence(timeout: 15), "The latest version did not open")

        retype(title, deleting: 0, typing: " edited")
        XCTAssertTrue(waitForPatches(2), "The edit on the latest version was never sent")
        XCTAssertTrue(app.buttons["editor_retry"].waitForExistence(timeout: 15), "The failed save showed no Retry")
        // A failed save stops the loop until Retry, so a resend would already be in the receipts.
        XCTAssertEqual(patchReceipts.count, 2, "A failed save was sent again without Retry")

        app.buttons["editor_more"].tap()
        XCTAssertTrue(app.descendants(matching: .any)["editor_more_sheet"].waitForExistence(timeout: 10),
                "More did not open")
        for identifier in ["editor_more_favorite", "editor_more_move", "editor_more_rename", "editor_more_archive"] {
            XCTAssertFalse(
                app.buttons[identifier].isEnabled,
                "More action \(identifier) was released although the conflicting draft is still unresolved"
            )
        }
    }
}
