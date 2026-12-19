import XCTest

// MARK: US-2 save and account batch: TC-US-2-01, TC-US-2-03, TC-US-2-04, TC-US-2-05, TC-US-2-06

final class EditorSaveAccountJourneyTests: EditorJourneyTestCase {
    static let createScenario = "editor-folder-create"

    /// Scripts the list loads after the create: the Folders tree with the note under Work, under the client ID the app
    /// sent (the app, not the fixture, chooses the note ID), for the tree reload and the editor's own load.
    func registerCreatedNoteSteps(clientID: String) throws {
        let tree = try folderTreeItems()
        var created = try savedCopy(clientID)
        created["parentId"] = "work"
        created["name"] = "Plan"
        created["content"] = try paragraphDocument([("block-1", "")])
        let afterCreate = tree + [created]
        var steps = try homeSteps([]) + homeSteps(tree)
        for _ in 0..<6 { steps += try homeSteps(afterCreate) }
        fixture.registerNotesSteps(steps, scenario: Self.createScenario)
    }

    /// Launches on Home, then opens Folders: the tree answers the first two loads. The create's list loads are scripted
    /// after the create request arrives (see `registerCreatedNoteSteps`).
    func launchFolderCreate(scenario: SharedScenario) throws {
        let tree = try folderTreeItems()
        fixture.registerNotesSteps(try homeSteps([]) + homeSteps(tree), scenario: Self.createScenario)
        fixture.register([try createdRoute(from: scenario)], scenario: Self.createScenario)
        let arguments = [LoopbackFixtureServer.scenarioArgument, Self.createScenario]
        fixture.configure(for: arguments)
        app.terminate()
        app.launchArguments = ["-UITesting", "-UITestAPIBaseURL", fixture.baseURL.absoluteString]
            + (try seededSession("authorizationCodeGrant")) + arguments
        app.launch()
        XCTAssertTrue(app.buttons["sample_tab_folders"].waitForExistence(timeout: 20), "The tab shell did not open")
        app.buttons["sample_tab_folders"].tap()
        XCTAssertTrue(app.buttons.matching(identifier: "folders_tree_row").firstMatch.waitForExistence(timeout: 20),
                "The folder tree did not load")
    }

    // note-editor#AC-017
    /// A named note created from a folder row goes to that folder with its name and client ID, and opens in the editor;
    /// clearing its title keeps a local pending draft and sends no save.
    func testCreateFromFolderOpensNoteInSelectedFolderAndBlankTitleStaysPending() throws {
        let createReplay = try SharedScenario.load("note-editor-create-replay.json")
        try launchFolderCreate(scenario: createReplay)

        app.buttons.matching(identifier: "folders_tree_add").firstMatch.tap()
        expectElement("folders_add_sheet", "The add sheet did not open from the folder row")
        app.buttons["folders_add_new_note"].tap()
        let field = app.textFields["folders_add_name_field"]
        XCTAssertTrue(field.waitForExistence(timeout: 5), "The name field did not open")
        field.tap()
        field.typeText("Plan")
        app.buttons["folders_add_create"].tap()

        XCTAssertTrue(waitForReceipt("POST", path: "/v1/notes"), "The note was never created")
        let post = try XCTUnwrap(fixture.receipts.first { $0.method == "POST" && $0.path == "/v1/notes" })
        let body = try jsonObject(post.body)
        XCTAssertEqual(body["name"] as? String, "Plan", "The create request lost the name")
        XCTAssertEqual(body["parentId"] as? String, "work", "The create request did not target the selected folder")
        let clientID = body["id"] as? String ?? ""
        XCTAssertFalse(clientID.isEmpty, "The create request carries no client ID")
        try registerCreatedNoteSteps(clientID: clientID)
        fixture.releaseHeldResponses()

        let title = app.textFields["editor_title"]
        if !title.waitForExistence(timeout: 15) {
            let state = "editor load error shown: \(app.buttons["editor_retry"].exists), "
                + "add sheet open: \(app.descendants(matching: .any)["folders_add_sheet"].exists), "
                + "sheet error shown: \(app.descendants(matching: .any)["folders_add_error"].exists)"
            let onScreen = app.descendants(matching: .any).allElementsBoundByIndex.prefix(80)
                .map(\.identifier).filter { !$0.isEmpty }.joined(separator: ",")
            XCTFail("The created note did not open in the editor (\(state); identifiers: \(onScreen))")
            return
        }
        XCTAssertEqual(title.value as? String, "Plan", "The editor shows another title")

        retype(title, deleting: 4, typing: "")
        let pending = app.staticTexts["editor_sync_status"]
        let expectation = XCTNSPredicateExpectation(
            predicate: NSPredicate(format: "label CONTAINS[c] %@", "pending sync"), object: pending
        )
        XCTAssertEqual(XCTWaiter.wait(for: [expectation], timeout: 15), .completed,
                "A blank-title draft is not pending sync")
        Thread.sleep(forTimeInterval: 2)
        XCTAssertTrue(patchReceipts.isEmpty, "A blank-title draft sent a save request")
        XCTAssertEqual(fixture.receipts.filter { $0.method == "POST" }.count, 1, "The note was created more than once")
    }

    // note-editor#AC-019
    /// An edit made while a save is in flight stays visible after the older response arrives, and the newer text is
    /// saved.
    func testEditDuringPendingSaveKeepsNewerTextAndSavesIt() throws {
        let syncSave = try SharedScenario.load("note-editor-sync-save.json")
        try launchSaveHome(
            scenario: syncSave,
            items: [try draftItem()],
            refetches: Array(repeating: [try savedCopy(noteSyncID)], count: 6),
            patchOutcomes: ["saved", "saved"],
            heldPatch: 0
        )
        openHomeNote(containing: "Draft")
        editDraftAndWaitForFirstSave()

        let body = app.textViews["editor_body"]
        retypeAtCaret(body, deleting: 6, typing: "Newer")
        fixture.releaseHeldResponses()

        XCTAssertTrue(waitForPatches(2), "The newer edit was never saved")
        // The newer save went out after the older answer was applied, so the screen already shows the final text.
        XCTAssertEqual(body.value as? String, "First\nNewer", "The older save response replaced the newer edit")
        let newer = try jsonObject(patchReceipts[1].body)
        XCTAssertEqual(try paragraphs(of: newer["content"] as? String).last, "block-2=Newer",
                "The final save lacks the newer text")
    }

    // note-editor#AC-020
    /// A failed save shows the error and Retry; Retry sends one more save of the same text and no duplicate create.
    func testSaveFailureShowsRetryAndRetrySendsOneSave() throws {
        let syncSave = try SharedScenario.load("note-editor-sync-save.json")
        try launchSaveHome(
            scenario: syncSave,
            items: [try draftItem()],
            // The first GET after the failed save is Retry's reconciliation read: the failed save was not stored.
            refetches: [[try draftItem()]] + Array(repeating: [try savedCopy(noteSyncID)], count: 5),
            patchOutcomes: ["read-only", "saved"]
        )
        openHomeNote(containing: "Draft")
        editDraftAndWaitForFirstSave()

        let retry = expectElement("editor_retry", "The save failure did not offer Retry")
        XCTAssertTrue(retry.isHittable, "Retry is not reachable after the failed save")
        XCTAssertTrue(waitForPatches(1), "The failed save was never sent")
        retry.tap()

        XCTAssertTrue(waitForPatches(2), "Retry did not send a save")
        XCTAssertEqual(patchReceipts.count, 2, "Retry sent more than one save")
        XCTAssertEqual(
            try paragraphs(of: try jsonObject(patchReceipts[1].body)["content"] as? String),
            ["block-1=First", "block-2=Second"], "Retry lost the unsaved text"
        )
        XCTAssertEqual(fixture.receipts.filter { $0.method == "POST" }.count, 0, "Retry created a duplicate note")
        XCTAssertFalse(app.buttons["editor_retry"].exists, "The save failure dialog stayed after Retry succeeded")
    }

    // note-editor#AC-021
    /// Signing out with an unsaved edit and signing in as another account shows no account-one text, and a late
    /// account-one response changes nothing.
    func testAccountTwoSeesNoAccountOneDraftOrLateResponse() throws {
        let syncSave = try SharedScenario.load("note-editor-sync-save.json")
        try launchSaveHome(
            scenario: syncSave,
            items: [try draftItem()],
            refetches: [],
            patchOutcomes: ["saved"],
            heldPatch: 0,
            extraArguments: try UITestAuth.hostedLogout("logoutSuccess")
                + UITestAuth.hostedLogin("callbackSecondAccount")
        )
        openHomeNote(containing: "Draft")
        editDraftAndWaitForFirstSave()
        app.buttons["editor_back"].tap()
        XCTAssertTrue(app.buttons["home_floating_add"].waitForExistence(timeout: 15), "Back did not return to Home")

        app.buttons["sample_tab_settings"].tap()
        XCTAssertTrue(app.buttons["settings_sign_out"].waitForExistence(timeout: 10), "Settings did not open")
        app.buttons["settings_sign_out"].tap()
        XCTAssertTrue(app.buttons["onboarding_log_in"].waitForExistence(timeout: 15),
                "Sign-out did not return to onboarding")
        app.buttons["onboarding_log_in"].tap()
        XCTAssertTrue(app.buttons["sample_tab_home"].waitForExistence(timeout: 15), "Account two did not open Home")

        fixture.releaseHeldResponses()
        Thread.sleep(forTimeInterval: 2)
        let leaked = app.buttons.matching(identifier: "home_note_open")
            .matching(NSPredicate(format: "label CONTAINS %@", "Draft")).firstMatch
        XCTAssertFalse(leaked.exists, "Account one's note or draft is visible to account two")
        XCTAssertFalse(app.textFields["editor_title"].exists,
                "A late account-one response opened the editor for account two")
        XCTAssertTrue(
            fixture.receipts.allSatisfy {
                $0.method == "GET" || ($0.method == "PATCH" && $0.path == "/v1/notes/\(noteSyncID)")
            },
            "Account two sent an unexpected request"
        )
    }

    // note-editor#AC-024 intent#SC-002
    /// After a save succeeds, a newer unsaved edit stays visible and recoverable when the editor is left and reopened.
    func testNewerUnsavedEditSurvivesCleanupOfSavedDraft() throws {
        let syncSave = try SharedScenario.load("note-editor-sync-save.json")
        try launchSaveHome(
            scenario: syncSave,
            items: [try draftItem()],
            refetches: Array(repeating: [try savedCopy(noteSyncID)], count: 6),
            patchOutcomes: ["saved", "saved"],
            heldPatch: 1
        )
        openHomeNote(containing: "Draft")
        editDraftAndWaitForFirstSave()
        XCTAssertTrue(waitForPatches(1), "The first save was never sent")
        Thread.sleep(forTimeInterval: 1.5)

        let body = app.textViews["editor_body"]
        retypeAtCaret(body, deleting: 6, typing: "Newer")
        XCTAssertTrue(waitForPatches(2), "The newer edit was never sent")
        app.buttons["editor_back"].tap()
        XCTAssertTrue(app.buttons["home_floating_add"].waitForExistence(timeout: 15), "Back did not return to Home")

        openHomeNote(containing: "Plan")
        let title = app.textFields["editor_title"]
        XCTAssertTrue(title.waitForExistence(timeout: 15), "The note did not reopen")
        XCTAssertEqual(title.value as? String, "Plan")
        XCTAssertEqual(body.value as? String, "First\nNewer",
                "The newer unsaved edit was lost after the saved draft was cleaned up")
        fixture.releaseHeldResponses()
    }

    // note-editor#AC-020
    /// A failed save keeps the unsaved text in the local draft: after a relaunch the note reopens with the edited title
    /// and body while the save keeps failing.
    func testFailedSaveDraftSurvivesRelaunch() throws {
        let syncSave = try SharedScenario.load("note-editor-sync-save.json")
        try launchSaveHome(
            scenario: syncSave,
            items: [try draftItem()],
            refetches: Array(repeating: [try draftItem()], count: 6),
            patchOutcomes: ["read-only"]
        )
        openHomeNote(containing: "Draft")
        editDraftAndWaitForFirstSave()
        XCTAssertTrue(app.buttons["editor_retry"].waitForExistence(timeout: 15), "The save failure did not show")

        // Relaunch the app on the same account: the draft store, not the editor, must hold the unsaved text.
        try launchSaveHome(
            scenario: syncSave,
            items: [try draftItem()],
            refetches: Array(repeating: [try draftItem()], count: 6),
            patchOutcomes: ["read-only"]
        )
        let card = app.buttons.matching(identifier: "home_note_open").firstMatch
        XCTAssertTrue(card.waitForExistence(timeout: 15), "Home shows no note after the relaunch")
        card.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()

        let body = app.textViews["editor_body"]
        XCTAssertTrue(body.waitForExistence(timeout: 15), "The note did not reopen after the relaunch")
        XCTAssertEqual(app.textFields["editor_title"].value as? String, "Plan", "The unsaved title did not survive")
        XCTAssertEqual(body.value as? String, "First\nSecond", "The unsaved body did not survive the relaunch")
    }
}
