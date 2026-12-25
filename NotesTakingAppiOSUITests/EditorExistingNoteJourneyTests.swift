import XCTest

// MARK: Approved US-1 editor acceptance cases

final class EditorExistingNoteJourneyTests: EditorJourneyTestCase {
    // note-editor#AC-012
    /// Open an existing Home note through the shipped route and return with its original text intact.
    func testExistingHomeNoteOpensAndReturnsWithItsContent() throws {
        let scenario = try SharedScenario.load("home-preview-items.json")
        let (title, body) = try launchExistingEditor(
            scenario: scenario,
            id: "us1-ac012-note", title: "Existing acceptance note", body: "Original acceptance body"
        )

        XCTAssertEqual(title.value as? String, "Existing acceptance note")
        XCTAssertEqual(body.value as? String, "Original acceptance body")
        app.buttons["editor_back"].tap()
        XCTAssertTrue(app.buttons["home_floating_add"].waitForExistence(timeout: 15), "Back did not return to Home")
        XCTAssertTrue(
            app.buttons.matching(identifier: "home_note_open")
                .matching(NSPredicate(format: "label CONTAINS %@", "Existing acceptance note")).firstMatch.exists,
            "The original Home note was not visible after returning"
        )
        XCTAssertTrue(fixture.receipts.allSatisfy { $0.method == "GET" }, "Opening a note sent a mutation")
    }

    // note-editor#AC-013
    /// A failed load exposes Retry; a later successful response restores the selected note without a write.
    func testExistingNoteLoadErrorCanRetry() throws {
        let scenario = try SharedScenario.load("home-preview-items.json")
        let (title, body) = try launchExistingEditor(
            scenario: scenario,
            id: "us1-ac013-note", title: "Retry acceptance note", body: "Retry acceptance body",
            detailStatuses: [500, 200], waitForEditor: false
        )

        let retry = app.buttons["editor_load_retry"]
        XCTAssertTrue(retry.waitForExistence(timeout: 10), "The failed load did not offer Retry")
        XCTAssertTrue(app.staticTexts["Could not load note."].exists, "The failed load message is not visible")
        retry.tap()
        XCTAssertTrue(title.waitForExistence(timeout: 15), "Retry did not load the production editor")
        XCTAssertEqual(title.value as? String, "Retry acceptance note")
        XCTAssertEqual(body.value as? String, "Retry acceptance body")
        XCTAssertEqual(fixture.receipts.count, 3, "Retry did not issue exactly one further read")
        XCTAssertTrue(fixture.receipts.allSatisfy { $0.method == "GET" }, "Retry attempted to write the note")
    }

    // note-editor#AC-014
    /// The read-only access role disables both editor fields and preserves the source text.
    func testReadOnlyExistingNoteCannotBeChanged() throws {
        let scenario = try SharedScenario.load("home-preview-items.json")
        let (title, body) = try launchExistingEditor(
            scenario: scenario,
            id: "us1-ac014-note", title: "Read-only acceptance note", body: "Read-only acceptance body",
            accessRole: "read_only"
        )

        XCTAssertFalse(title.isEnabled, "A read-only title remained editable")
        XCTAssertFalse(body.isEnabled, "A read-only body remained editable")
        XCTAssertTrue(app.staticTexts["editor_sync_status"].label.contains("Read-only"))
        XCTAssertEqual(title.value as? String, "Read-only acceptance note")
        XCTAssertEqual(body.value as? String, "Read-only acceptance body")
        app.buttons["editor_back"].tap()
        XCTAssertTrue(app.buttons["home_floating_add"].waitForExistence(timeout: 15))
        XCTAssertTrue(fixture.receipts.allSatisfy { $0.method == "GET" }, "Read-only access sent a mutation")
    }

    // note-editor#AC-016
    /// Leaving the blank Home editor makes no local or remote note visible.
    func testLeavingBlankHomeEditorCreatesNoNote() throws {
        let scenario = try SharedScenario.load("home-preview-items.json")
        let (title, body) = try launchNewDraftEditor(scenario: scenario, writeFailure: "always")

        app.buttons["editor_back"].tap()

        XCTAssertTrue(app.buttons["home_floating_add"].waitForExistence(timeout: 15), "Blank editor did not close")
        XCTAssertFalse(app.buttons["editor_draft_retry"].exists, "A blank editor tried local persistence")
        XCTAssertFalse(
            app.buttons.matching(identifier: "home_note_open").matching(
                NSPredicate(format: "label CONTAINS %@", "Untitled note")
            ).firstMatch.exists,
            "Leaving a blank draft created a Home note"
        )
        XCTAssertTrue(fixture.receipts.allSatisfy { $0.method == "GET" }, "Leaving a blank editor sent a mutation")
    }

    // note-editor#AC-028
    /// An unsupported document remains byte-for-byte visible and read-only in the production editor.
    func testUnsupportedDocumentRemainsUnchangedAndReadOnly() throws {
        // The unsupported raw document comes from the shared rich-content contract fixture.
        let rich = try SharedScenario.load("home-preview-rich-content.json")
        guard let mock = (rich.json["apiMocks"] as? [[String: Any]])?.first,
              let richItems = mock["response"] as? [[String: Any]],
              let unsupported = richItems.first(where: { $0["id"] as? String == "note-unsupported-document" }),
              let raw = unsupported["content"] as? String else {
            throw SharedScenarioError.malformed("home-preview-rich-content.json#note-unsupported-document")
        }
        let scenario = try SharedScenario.load("home-preview-items.json")
        let (title, body) = try launchExistingEditor(
            scenario: scenario,
            id: "us1-ac028-note", title: "Unsupported document", body: raw
        )

        XCTAssertTrue(app.staticTexts["editor_sync_status"].label.contains("Editing unavailable"))
        XCTAssertFalse(title.isEnabled)
        XCTAssertFalse(body.isEnabled)
        XCTAssertEqual(title.value as? String, "Unsupported document")
        XCTAssertEqual(body.value as? String, raw, "The raw unsupported document was modified or normalized")
        XCTAssertTrue(fixture.receipts.allSatisfy { $0.method == "GET" }, "Opening unsupported content sent a mutation")
    }

    // note-editor#AC-029 state:UI-14
    /// Only Add, Format, Checklist and Link act: the other three tools and Undo and Redo are disabled and change nothing.
    func testOnlyAddFormatChecklistAndLinkActAndTheOtherToolsStayDisabled() throws {
        let scenario = try SharedScenario.load("home-preview-items.json")
        let (title, body) = try launchNewDraftEditor(scenario: scenario, writeFailure: "always")
        let initialTitle = title.value as? String
        let initialBody = body.value as? String
        let disabled = [
            "editor_tool_mention", "editor_tool_comment", "editor_tool_smile",
            "editor_tool_undo", "editor_tool_redo"
        ]

        XCTAssertTrue(app.buttons["editor_tool_format"].waitForExistence(timeout: 5), "Format is missing")
        XCTAssertTrue(app.buttons["editor_tool_add"].isEnabled, "Add is disabled")
        XCTAssertTrue(app.buttons["editor_tool_format"].isEnabled, "Format is disabled")
        XCTAssertTrue(app.buttons["editor_tool_checklist"].isEnabled, "Checklist is disabled")
        XCTAssertTrue(app.buttons["editor_tool_link"].isEnabled, "Link is disabled")
        for identifier in disabled {
            let control = app.buttons[identifier]
            XCTAssertTrue(control.waitForExistence(timeout: 5), "Toolbar action \(identifier) is missing")
            XCTAssertFalse(control.isEnabled, "Toolbar action \(identifier) is enabled")
            control.tap()
        }

        XCTAssertEqual(title.value as? String, initialTitle)
        XCTAssertEqual(body.value as? String, initialBody)
        assertOnlyDraftCreation("A disabled toolbar action sent a mutation")
    }

    // note-editor#AC-031 note-editor#AC-036
    /// More exposes the approved eight rows in order; dismissing it returns to the unchanged editor.
    func testMoreSheetShowsOrderedRowsAndDismissesWithoutChanges() throws {
        let scenario = try SharedScenario.load("home-preview-items.json")
        let (title, body) = try launchNewDraftEditor(scenario: scenario, writeFailure: "always")
        let originalTitle = title.value as? String
        let originalBody = body.value as? String
        app.buttons["editor_more"].tap()

        let sheet = app.descendants(matching: .any)["editor_more_sheet"]
        XCTAssertTrue(sheet.waitForExistence(timeout: 10), "More did not open its action sheet")
        sheet.swipeUp()
        let expected = [
            "editor_more_favorite", "editor_more_share", "editor_more_add_comment", "editor_more_view_comments",
            "editor_more_move", "editor_more_rename", "editor_more_export", "editor_more_archive"
        ]
        let rows = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "editor_more_"))
        XCTAssertEqual(rows.allElementsBoundByIndex.map(\.identifier), expected)
        for identifier in ["editor_more_share", "editor_more_add_comment", "editor_more_view_comments",
                "editor_more_export"] {
            XCTAssertFalse(app.buttons[identifier].isEnabled, "Deferred row \(identifier) is enabled")
        }

        sheet.swipeDown()
        XCTAssertTrue(app.buttons["editor_more"].waitForExistence(timeout: 10), "Dismissing More left the editor")
        XCTAssertEqual(title.value as? String, originalTitle)
        XCTAssertEqual(body.value as? String, originalBody)
        assertOnlyDraftCreation("Dismissing More changed the note")
    }

    // note-editor#AC-033
    /// Mutation rows stay disabled for a newly created note with an unresolved local draft.
    func testMoreMutationActionsStayDisabledForPendingNewNote() throws {
        let scenario = try SharedScenario.load("home-preview-items.json")
        let (title, body) = try launchNewDraftEditor(scenario: scenario, writeFailure: "never")
        title.tap()
        title.typeText("Pending acceptance note")
        body.tap()
        body.typeText("Pending acceptance body")
        assertPendingSync()
        app.buttons["editor_more"].tap()
        XCTAssertTrue(app.descendants(matching: .any)["editor_more_sheet"].waitForExistence(timeout: 10))

        for identifier in ["editor_more_favorite", "editor_more_move", "editor_more_rename", "editor_more_archive"] {
            let action = app.buttons[identifier]
            XCTAssertTrue(action.waitForExistence(timeout: 5), "Mutation action \(identifier) is missing")
            XCTAssertFalse(action.isEnabled, "Mutation action \(identifier) is enabled for an uncreated draft")
        }
        XCTAssertEqual(title.value as? String, "Pending acceptance note")
        XCTAssertEqual(body.value as? String, "Pending acceptance body")
        assertOnlyDraftCreation("A guarded mutation reached the service")
    }
}
