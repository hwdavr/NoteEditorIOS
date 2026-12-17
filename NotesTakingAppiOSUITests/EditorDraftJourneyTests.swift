import XCTest

/// Production-entry local draft checks. The app writes through EditorDraftStore's SecItem and protected-file path.
final class EditorDraftJourneyTests: EditorJourneyTestCase {
    /// The system keyboard is up over the editor body: Back stays hittable, the body clears it, and the toolbar hides.
    private func assertKeyboardLayout(body: XCUIElement) {
        let keyboard = app.keyboards.firstMatch
        XCTAssertTrue(
            keyboard.waitForExistence(timeout: 10),
            "The system keyboard did not appear for the editor body"
        )
        XCTAssertTrue(app.buttons["editor_back"].isHittable, "The editor return control is obscured by the keyboard")
        XCTAssertLessThan(body.frame.maxY, keyboard.frame.minY, "The focused editor body overlaps the keyboard")
        XCTAssertFalse(app.buttons["editor_tool_add"].exists, "The toolbar stayed while the keyboard was open")
    }

    /// Terminates the app and relaunches it as the same signed-in account, with the scenario still registered.
    private func relaunchSameAccount() {
        app.terminate()
        app.launchArguments = ["-UITesting", "-UITestAPIBaseURL", fixture.baseURL.absoluteString,
                               LoopbackFixtureServer.scenarioArgument, scenarioName]
        fixture.configure(for: app.launchArguments)
        app.launch()
    }

    /// note-editor#AC-015 note-editor#AC-022 note-editor#AC-023 note-editor#AC-030
    /// Production journey and real platform boundary: edit from Home, use the system keyboard, return, relaunch,
    /// restore.
    func testHomeDraftPersistsAcrossRestartWithSystemKeyboard() throws {
        let scenario = try SharedScenario.load("home-preview-items.json")
        try scenario.requireScenarioID("home-preview-items")
        fixture.registerNotesSteps(try NotesFixture.homePreviewSteps(scenario: scenario), scenario: scenarioName)
        let createReplay = try SharedScenario.load("note-editor-create-replay.json")
        fixture.register([try NotesFixture.createRoute(from: createReplay, hold: true)], scenario: scenarioName)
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

        assertKeyboardLayout(body: body)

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

        relaunchSameAccount()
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
        assertOnlyDraftCreation("A draft sent a mutation other than its own creation")
    }

    /// intent#SC-006
    /// A draft written for one authenticated account must not appear after switching to another account.
    func testDraftIsHiddenAfterSwitchingToAnotherAccount() throws {
        let scenario = try SharedScenario.load("home-preview-items.json")
        try scenario.requireScenarioID("home-preview-items")
        fixture.registerNotesSteps(try NotesFixture.homePreviewSteps(scenario: scenario), scenario: scenarioName)
        let createReplay = try SharedScenario.load("note-editor-create-replay.json")
        fixture.register([try NotesFixture.createRoute(from: createReplay, hold: true)], scenario: scenarioName)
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
            fixture.receipts.allSatisfy { $0.method == "GET" || ($0.method == "POST" && $0.path == "/v1/notes") },
            "A draft sent a mutation other than its own creation while switching accounts"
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

        let retry = app.buttons["editor_draft_retry"]
        let discard = app.buttons["editor_draft_discard"]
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

        let discard = app.buttons["editor_draft_discard"]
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

    /// Opens the New note editor from Home with the shipped app root, as the production entry does.
    private func openNewNoteFromHome() throws -> (title: XCUIElement, body: XCUIElement) {
        let scenario = try SharedScenario.load("home-preview-items.json")
        try scenario.requireScenarioID("home-preview-items")
        fixture.registerNotesSteps(try NotesFixture.homePreviewSteps(scenario: scenario), scenario: scenarioName)
        let arguments = [LoopbackFixtureServer.scenarioArgument, scenarioName]
        fixture.configure(for: arguments)
        app.launchArguments += try seededSession("authorizationCodeGrant") + arguments
        app.launch()

        XCTAssertTrue(app.buttons["home_floating_add"].waitForExistence(timeout: 20), "Home did not expose New note")
        app.buttons["home_floating_add"].tap()
        let title = app.textFields["editor_title"]
        let body = app.textViews["editor_body"]
        XCTAssertTrue(title.waitForExistence(timeout: 15), "New note did not open the production editor")
        XCTAssertTrue(body.waitForExistence(timeout: 15), "The production editor body did not appear")
        return (title, body)
    }

    // keyboard-open:editor_title
    func testTitleKeyboardOpenKeepsBackAboveKeyboardAndHidesToolbar() throws {
        let (title, _) = try openNewNoteFromHome()
        title.tap()

        let keyboard = app.keyboards.firstMatch
        XCTAssertTrue(keyboard.waitForExistence(timeout: 10), "The system keyboard did not appear for the title")
        XCTAssertTrue(app.buttons["editor_back"].isHittable, "The editor return control is obscured by the keyboard")
        XCTAssertTrue(title.frame.maxY <= keyboard.frame.minY, "The focused editor title overlaps the keyboard")
        XCTAssertFalse(app.buttons["editor_tool_add"].exists, "The toolbar stayed while the keyboard was open")
    }

    // keyboard-dismiss:editor_title
    func testTitleReturnDismissesKeyboardAndRestoresToolbar() throws {
        let (title, _) = try openNewNoteFromHome()
        title.tap()
        XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 10), "The system keyboard did not appear")

        title.typeText("\n")

        XCTAssertTrue(app.keyboards.firstMatch.waitForNonExistence(timeout: 10), "The keyboard stayed open after Return")
        XCTAssertTrue(
            app.buttons["editor_tool_add"].waitForExistence(timeout: 10),
            "The toolbar did not return after the keyboard closed"
        )
        XCTAssertTrue(
            app.buttons["editor_tool_add"].frame.maxY <= app.frame.maxY,
            "The toolbar is not back inside the window after dismissal"
        )
        XCTAssertTrue(app.buttons["editor_back"].isHittable, "The editor return control is not usable after dismissal")
    }

    // keyboard-open:editor_body
    func testBodyKeyboardOpenKeepsBackAboveKeyboardAndHidesToolbar() throws {
        let (_, body) = try openNewNoteFromHome()
        body.tap()

        let keyboard = app.keyboards.firstMatch
        XCTAssertTrue(keyboard.waitForExistence(timeout: 10), "The system keyboard did not appear for the body")
        XCTAssertTrue(app.buttons["editor_back"].isHittable, "The editor return control is obscured by the keyboard")
        XCTAssertTrue(body.frame.maxY <= keyboard.frame.minY, "The focused editor body overlaps the keyboard")
        XCTAssertFalse(app.buttons["editor_tool_add"].exists, "The toolbar stayed while the keyboard was open")
    }

    // keyboard-dismiss:editor_body
    func testBodySwipeDownDismissesKeyboardAndRestoresToolbar() throws {
        let (_, body) = try openNewNoteFromHome()
        body.tap()
        XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 10), "The system keyboard did not appear")
        body.typeText("Keyboard dismissal check")

        // Drag from the body down across the keyboard to the bottom edge of the screen.
        body.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.3)).press(
            forDuration: 0.1,
            thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.97))
        )

        XCTAssertTrue(app.keyboards.firstMatch.waitForNonExistence(timeout: 10), "The keyboard stayed open")
        XCTAssertTrue(
            app.buttons["editor_tool_add"].waitForExistence(timeout: 10),
            "The toolbar did not return after the keyboard closed"
        )
        XCTAssertTrue(
            app.buttons["editor_tool_add"].frame.maxY <= app.frame.maxY,
            "The toolbar is not back inside the window after dismissal"
        )
        XCTAssertTrue(app.buttons["editor_back"].isHittable, "The editor return control is not usable after dismissal")
    }
}
