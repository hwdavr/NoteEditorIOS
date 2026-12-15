import XCTest

/// Production-entry local draft checks. The app writes through EditorDraftStore's SecItem and protected-file path.
final class EditorDraftJourneyTests: UITestHTTPTestCase {
    private let scenarioName = "editor-draft"
    private let draftTitle = "Journey draft title"
    private let draftBody = "Journey draft body"

    private func launchNewDraftEditor(
        scenario: SharedScenario,
        writeFailure: String
    ) throws -> (XCUIElement, XCUIElement) {
        fixture.registerNotesSteps(try NotesFixture.homePreviewSteps(scenario: scenario), scenario: scenarioName)
        let scenarioArguments = [LoopbackFixtureServer.scenarioArgument, scenarioName]
        fixture.configure(for: scenarioArguments)
        app.launchArguments += try seededSession("authorizationCodeGrant")
            + scenarioArguments + ["-UITestDraftWriteFailure", writeFailure]
        app.launch()

        XCTAssertTrue(app.buttons["home_floating_add"].waitForExistence(timeout: 20), "Home did not open")
        app.buttons["home_floating_add"].tap()
        let title = app.textFields["editor_title"]
        let body = app.textViews["editor_body"]
        XCTAssertTrue(title.waitForExistence(timeout: 15), "New note did not open the production editor")
        XCTAssertTrue(body.waitForExistence(timeout: 15), "The production editor body did not appear")
        return (title, body)
    }

    /// note-editor#AC-015 note-editor#AC-022 note-editor#AC-023 note-editor#AC-030
    /// Production journey and real platform boundary: edit from Home, use the system keyboard, return, relaunch, restore.
    func testHomeDraftPersistsAcrossRestartWithSystemKeyboard() throws {
        let scenario = try SharedScenario.load("home-preview-items.json")
        try scenario.requireScenarioID("home-preview-items")
        fixture.registerNotesSteps(try NotesFixture.homePreviewSteps(scenario: scenario), scenario: scenarioName)
        let arguments = [LoopbackFixtureServer.scenarioArgument, scenarioName]
        fixture.configure(for: arguments)
        app.launchArguments += try seededSession("authorizationCodeGrant") + arguments
        app.launch()

        XCTAssertTrue(
            app.buttons["sample_tab_home"].waitForExistence(timeout: 20),
            "Home did not open from the shipped app root"
        )
        XCTAssertTrue(app.buttons["home_floating_add"].waitForExistence(timeout: 15), "Home did not expose New note")
        app.buttons["home_floating_add"].tap()

        let title = app.textFields["editor_title"]
        let body = app.textViews["editor_body"]
        XCTAssertTrue(title.waitForExistence(timeout: 15), "New note did not open the production editor")
        title.tap()
        title.typeText(draftTitle)
        body.tap()
        body.typeText(draftBody)

        let keyboard = app.keyboards.firstMatch
        XCTAssertTrue(
            keyboard.waitForExistence(timeout: 10),
            "The system keyboard did not appear for the editor body"
        )
        XCTAssertTrue(app.buttons["editor_back"].isHittable, "The editor return control is obscured by the keyboard")
        XCTAssertLessThan(body.frame.maxY, keyboard.frame.minY, "The focused editor body overlaps the keyboard")
        XCTAssertFalse(app.buttons["editor_bold"].exists, "The toolbar was not dismissed while the keyboard was open")

        let pending = app.staticTexts["editor_sync_status"]
        let saved = XCTNSPredicateExpectation(
            predicate: NSPredicate(format: "label CONTAINS %@", "Pending sync"), object: pending
        )
        XCTAssertEqual(
            XCTWaiter.wait(for: [saved], timeout: 15), .completed,
            "The secure local draft did not reach pending sync"
        )
        app.buttons["editor_back"].tap()
        XCTAssertTrue(app.buttons["home_floating_add"].waitForExistence(timeout: 15), "Back did not return to Home")

        app.terminate()
        app.launchArguments = ["-UITesting", "-UITestAPIBaseURL", fixture.baseURL.absoluteString,
                               LoopbackFixtureServer.scenarioArgument, scenarioName]
        fixture.configure(for: app.launchArguments)
        app.launch()
        XCTAssertTrue(
            app.buttons["sample_tab_home"].waitForExistence(timeout: 20),
            "The same account was not restored"
        )
        let restoredCard = app.buttons.matching(identifier: "home_note_open")
            .matching(NSPredicate(format: "label CONTAINS %@", draftTitle)).firstMatch
        XCTAssertTrue(
            restoredCard.waitForExistence(timeout: 15),
            "The local draft is not visible on Home after restart"
        )
        restoredCard.tap()
        XCTAssertTrue(title.waitForExistence(timeout: 15), "The restored draft did not reopen in the editor")
        XCTAssertEqual(title.value as? String, draftTitle)
        XCTAssertEqual(body.value as? String, draftBody)
        XCTAssertTrue(pending.label.contains("Pending sync"), "Restored draft does not disclose pending sync")
        XCTAssertTrue(
            fixture.receipts.allSatisfy { $0.method == "GET" },
            "US-1 sent a remote mutation while saving locally"
        )
    }

    /// intent#SC-006
    /// A draft written for one authenticated account must not appear after switching to another account.
    func testDraftIsHiddenAfterSwitchingToAnotherAccount() throws {
        let scenario = try SharedScenario.load("home-preview-items.json")
        try scenario.requireScenarioID("home-preview-items")
        fixture.registerNotesSteps(try NotesFixture.homePreviewSteps(scenario: scenario), scenario: scenarioName)
        let arguments = [LoopbackFixtureServer.scenarioArgument, scenarioName]
            + (try UITestAuth.hostedLogout("logoutSuccess"))
            + (try UITestAuth.hostedLogin("callbackSecondAccount"))
        fixture.configure(for: arguments)
        app.launchArguments += try seededSession("authorizationCodeGrant") + arguments
        app.launch()

        XCTAssertTrue(app.buttons["home_floating_add"].waitForExistence(timeout: 20), "Home did not open")
        app.buttons["home_floating_add"].tap()
        let title = app.textFields["editor_title"]
        XCTAssertTrue(title.waitForExistence(timeout: 15), "New note did not open the production editor")
        title.tap()
        title.typeText(draftTitle)
        let body = app.textViews["editor_body"]
        body.tap()
        body.typeText(draftBody)
        let pending = app.staticTexts["editor_sync_status"]
        let saved = XCTNSPredicateExpectation(
            predicate: NSPredicate(format: "label CONTAINS %@", "Pending sync"), object: pending
        )
        XCTAssertEqual(
            XCTWaiter.wait(for: [saved], timeout: 15), .completed,
            "The account-one draft was not persisted"
        )
        app.buttons["editor_back"].tap()

        app.buttons["sample_tab_settings"].tap()
        XCTAssertTrue(app.buttons["settings_sign_out"].waitForExistence(timeout: 10), "Settings did not open")
        app.buttons["settings_sign_out"].tap()
        XCTAssertTrue(
            app.buttons["onboarding_log_in"].waitForExistence(timeout: 15),
            "Sign-out did not return to onboarding"
        )
        app.buttons["onboarding_log_in"].tap()
        XCTAssertTrue(
            app.buttons["sample_tab_home"].waitForExistence(timeout: 15),
            "Second account did not open Home"
        )

        let leakedDraft = app.buttons.matching(identifier: "home_note_open")
            .matching(NSPredicate(format: "label CONTAINS %@", draftTitle)).firstMatch
        XCTAssertFalse(
            leakedDraft.waitForExistence(timeout: 3),
            "Account one draft was exposed to account two"
        )
        XCTAssertTrue(
            fixture.receipts.allSatisfy { $0.method == "GET" },
            "US-1 sent a remote mutation while switching accounts"
        )
    }

    /// note-editor#AC-038
    /// A failed Retry keeps the unsaved text visible and offers another explicit recovery choice.
    func testLocalDraftWriteFailureRetryKeepsEditorAndText() throws {
        let scenario = try SharedScenario.load("home-preview-items.json")
        try scenario.requireScenarioID("home-preview-items")
        let (title, body) = try launchNewDraftEditor(scenario: scenario, writeFailure: "always")
        title.tap()
        title.typeText(draftTitle)
        body.tap()
        body.typeText(draftBody)
        app.buttons["editor_back"].tap()

        let alert = app.alerts.firstMatch
        let retry = alert.buttons.matching(identifier: "editor_draft_retry").firstMatch
        let discard = alert.buttons.matching(identifier: "editor_draft_discard").firstMatch
        XCTAssertTrue(retry.waitForExistence(timeout: 15), "Failed local persistence did not offer Retry")
        XCTAssertTrue(discard.exists, "Failed local persistence did not offer Discard")
        XCTAssertEqual(title.value as? String, draftTitle, "The failure dialog lost the unsaved title")
        XCTAssertEqual(body.value as? String, draftBody, "The failure dialog lost the unsaved body")

        retry.tap()
        XCTAssertTrue(retry.waitForExistence(timeout: 15), "A failed Retry did not keep recovery actions available")
        XCTAssertTrue(discard.exists, "A failed Retry did not keep Discard available")
        XCTAssertEqual(title.value as? String, draftTitle, "Retry changed the unsaved title")
        XCTAssertEqual(body.value as? String, draftBody, "Retry changed the unsaved body")
    }

    /// note-editor#AC-037 note-editor#AC-039
    /// Explicit Discard leaves the production editor without presenting the failed draft on Home.
    func testLocalDraftWriteFailureCanBeDiscardedWithoutCreatingANote() throws {
        let scenario = try SharedScenario.load("home-preview-items.json")
        try scenario.requireScenarioID("home-preview-items")
        let (title, body) = try launchNewDraftEditor(scenario: scenario, writeFailure: "always")
        let discardedTitle = "Discard-only local draft"
        title.tap()
        title.typeText(discardedTitle)
        body.tap()
        body.typeText(draftBody)
        app.buttons["editor_back"].tap()

        let alert = app.alerts.firstMatch
        let discard = alert.buttons.matching(identifier: "editor_draft_discard").firstMatch
        XCTAssertTrue(discard.waitForExistence(timeout: 15), "Failed local persistence did not offer Discard")
        XCTAssertEqual(title.value as? String, discardedTitle, "The failure dialog lost the unsaved title")
        XCTAssertEqual(body.value as? String, draftBody, "The failure dialog lost the unsaved body")
        discard.tap()

        XCTAssertTrue(app.buttons["home_floating_add"].waitForExistence(timeout: 15), "Discard did not return to Home")
        let discardedDraft = app.buttons.matching(identifier: "home_note_open")
            .matching(NSPredicate(format: "label CONTAINS %@", discardedTitle)).firstMatch
        XCTAssertFalse(discardedDraft.waitForExistence(timeout: 3), "The discarded draft appeared on Home")
        XCTAssertTrue(
            fixture.receipts.allSatisfy { $0.method == "GET" },
            "US-1 sent a remote mutation while discarding a failed local draft"
        )
    }
}

// MARK: Approved US-1 editor acceptance cases

extension EditorDraftJourneyTests {
    private func editorItems(
        from scenario: SharedScenario,
        id: String,
        title: String,
        body: String,
        accessRole: String = "full_access"
    ) throws -> [[String: Any]] {
        guard let mock = (scenario.json["apiMocks"] as? [[String: Any]])?.first,
              let sourceItems = mock["response"] as? [[String: Any]],
              let source = sourceItems.first(where: { $0["id"] as? String == "note-1" }) else {
            throw SharedScenarioError.malformed("home-preview-items.json#apiMocks[0].response.note-1")
        }
        var selected = source
        selected["id"] = id
        selected["name"] = title
        selected["content"] = body
        selected["accessRole"] = accessRole
        let items = sourceItems.map { ($0["id"] as? String) == "note-1" ? selected : $0 }
        return items
    }

    @discardableResult
    private func launchExistingEditor(
        scenario: SharedScenario,
        id: String,
        title: String,
        body: String,
        accessRole: String = "full_access",
        detailStatuses: [Int] = [200],
        detailContents: [String]? = nil,
        waitForEditor: Bool = true
    ) throws -> (XCUIElement, XCUIElement) {
        let items = try editorItems(from: scenario, id: id, title: title, body: body, accessRole: accessRole)
        let scenarioName = "editor-acceptance"
        let home = try NotesFixture.homePreviewSteps(scenario: scenario, items: items)[0]
        let encodedItems = try JSONSerialization.data(withJSONObject: items)
        let details = detailStatuses.enumerated().map { index, status in
            let content = detailContents?[index] ?? (status == 200 ? String(data: encodedItems, encoding: .utf8)! : "{}")
            return NotesStep(
                authorization: home.authorization,
                status: status,
                body: Data(content.utf8),
                hold: false
            )
        }
        fixture.registerNotesSteps([home] + details, scenario: scenarioName)
        let arguments = [LoopbackFixtureServer.scenarioArgument, scenarioName]
        fixture.configure(for: arguments)
        app.launchArguments += try seededSession("authorizationCodeGrant") + arguments
        app.launch()

        XCTAssertTrue(app.buttons["home_floating_add"].waitForExistence(timeout: 20), "Home did not open")
        let card = app.buttons.matching(identifier: "home_note_open")
            .matching(NSPredicate(format: "label CONTAINS %@", title)).firstMatch
        XCTAssertTrue(card.waitForExistence(timeout: 15), "The fixture note was not visible on Home")
        card.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        let editorTitle = app.textFields["editor_title"]
        let editorBody = app.textViews["editor_body"]
        if waitForEditor {
            XCTAssertTrue(editorTitle.waitForExistence(timeout: 15), "The production editor did not open")
            XCTAssertTrue(editorBody.waitForExistence(timeout: 15), "The production editor body did not appear")
        }
        return (editorTitle, editorBody)
    }

    private func assertPendingSync() {
        let status = app.staticTexts["editor_sync_status"]
        let pending = XCTNSPredicateExpectation(
            predicate: NSPredicate(format: "label CONTAINS %@", "Pending sync"), object: status
        )
        XCTAssertEqual(XCTWaiter.wait(for: [pending], timeout: 15), .completed)
    }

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
        XCTAssertFalse(app.alerts.firstMatch.exists, "A blank editor unexpectedly attempted local persistence")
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

    // note-editor#AC-029
    /// All nine deferred toolbar controls are visible but disabled and cannot change the blank draft.
    func testDeferredToolbarActionsStayDisabledAndDoNotChangeTheNote() throws {
        let scenario = try SharedScenario.load("home-preview-items.json")
        let (title, body) = try launchNewDraftEditor(scenario: scenario, writeFailure: "always")
        let initialTitle = title.value as? String
        let initialBody = body.value as? String
        let identifiers = [
            "editor_bold", "editor_italic", "editor_underline", "editor_strikethrough", "editor_list",
            "editor_checklist", "editor_image", "editor_undo", "editor_redo"
        ]

        for identifier in identifiers {
            let control = app.buttons[identifier]
            XCTAssertTrue(control.waitForExistence(timeout: 5), "Toolbar action \(identifier) is missing")
            XCTAssertFalse(control.isEnabled, "Toolbar action \(identifier) is enabled")
            control.tap()
        }

        XCTAssertEqual(title.value as? String, initialTitle)
        XCTAssertEqual(body.value as? String, initialBody)
        XCTAssertTrue(fixture.receipts.allSatisfy { $0.method == "GET" }, "A disabled toolbar action sent a mutation")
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
        for identifier in ["editor_more_share", "editor_more_add_comment", "editor_more_view_comments", "editor_more_export"] {
            XCTAssertFalse(app.buttons[identifier].isEnabled, "Deferred row \(identifier) is enabled")
        }

        sheet.swipeDown()
        XCTAssertTrue(app.buttons["editor_more"].waitForExistence(timeout: 10), "Dismissing More left the editor")
        XCTAssertEqual(title.value as? String, originalTitle)
        XCTAssertEqual(body.value as? String, originalBody)
        XCTAssertTrue(fixture.receipts.allSatisfy { $0.method == "GET" }, "Dismissing More changed the note")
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
        XCTAssertTrue(fixture.receipts.allSatisfy { $0.method == "GET" }, "A guarded mutation reached the service")
    }
}
