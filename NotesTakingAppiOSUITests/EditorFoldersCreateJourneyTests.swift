import XCTest

// MARK: Folders create replay (group 4): TC-US-2-17, TC-US-2-18

final class EditorFoldersCreateJourneyTests: EditorJourneyTestCase {
    static let folderReplayScenario = "folders-create-replay"

    func folderRow(_ name: String) -> XCUIElement {
        app.buttons.matching(identifier: "folders_tree_row").matching(NSPredicate(format: "label == %@",
                name)).firstMatch
    }

    /// The labels of the tree rows in accessibility order, including those under a presented sheet.
    func treeRowLabels() -> [String] {
        app.buttons.matching(identifier: "folders_tree_row").allElementsBoundByIndex.map(\.label)
    }

    /// A Folders tree item in the shape of `folders-tree-items.json`.
    func folderItem(id: String, type: String, name: String, parent: String?, key: String) -> [String: Any] {
        [
            "id": id, "userId": "fixture-account", "type": type, "parentId": parent as Any? ?? NSNull(),
            "name": name, "content": "", "sortKey": key, "version": 1, "deviceId": "fixture-device",
            "lastSyncedVersion": 1, "createdAt": "2026-01-01T00:00:00Z", "updatedAt": "2026-05-01T00:00:00Z",
            "deletedAt": NSNull(), "isFavorite": false, "isShared": false, "accessRole": "full_access"
        ]
    }

    /// `base` plus the note `clientID` under Work, as the server returns it after the create.
    func treeWithNote(_ clientID: String, plus base: [[String: Any]]) throws -> [[String: Any]] {
        var created = try savedCopy(clientID)
        created["parentId"] = "work"
        created["name"] = "Plan"
        created["content"] = try paragraphDocument([("block-1", "")])
        return base + [created]
    }

    /// Launches on Home, then opens Folders on the tree; the scripted list steps and POST routes are registered first.
    func launchFoldersReplay(steps: [NotesStep], routes: [FixtureRoute]) throws {
        fixture.registerNotesSteps(steps, scenario: Self.folderReplayScenario)
        fixture.register(routes, scenario: Self.folderReplayScenario)
        let arguments = [LoopbackFixtureServer.scenarioArgument, Self.folderReplayScenario]
        fixture.configure(for: arguments)
        app.terminate()
        app.launchArguments = ["-UITesting", "-UITestAPIBaseURL", fixture.baseURL.absoluteString]
            + (try seededSession("authorizationCodeGrant")) + arguments
        app.launch()
        XCTAssertTrue(app.buttons["sample_tab_folders"].waitForExistence(timeout: 20), "The tab shell did not open")
        app.buttons["sample_tab_folders"].tap()
        XCTAssertTrue(folderRow("Work").waitForExistence(timeout: 20), "The folder tree did not load")
    }

    // folders-tab#AC-028
    /// A folder created from a folder row closes the sheet and stays in the tree; a note created the same way opens in
    /// the editor and is listed under its folder on return.
    func testCreatedFolderStaysInTreeAndCreatedNoteOpensInEditorThenListsUnderItsFolder() throws {
        let createReplay = try SharedScenario.load("note-editor-create-replay.json")
        let tree = try folderTreeItems()
        let project = folderItem(id: "new-folder", type: "folder", name: "Projects", parent: "work", key: "a00")
        let withProject = tree + [project]
        var steps = try homeSteps([]) + homeSteps(tree)
        for _ in 0..<8 { steps += try homeSteps(withProject) }
        let folderPost = FixtureRoute(method: "POST", path: "/v1/folders", status: 201, body: Data("{}".utf8))
        try launchFoldersReplay(steps: steps, routes: [folderPost, try createdRoute(from: createReplay)])

        app.buttons["Add to Work"].tap()
        app.buttons["folders_add_new_folder"].tap()
        let field = app.textFields["folders_add_name_field"]
        XCTAssertTrue(field.waitForExistence(timeout: 5), "The name field did not open")
        field.typeText("Projects")
        app.buttons["folders_add_create"].tap()
        XCTAssertTrue(folderRow("Projects").waitForExistence(timeout: 15),
                "The new folder is not in the tree under Work")
        XCTAssertFalse(
            app.descendants(matching: .any)["folders_add_name_sheet"].exists,
            "The sheet stayed open after the folder was created"
        )

        app.buttons["Add to Work"].tap()
        app.buttons["folders_add_new_note"].tap()
        XCTAssertTrue(field.waitForExistence(timeout: 5), "The name field did not open for the note")
        field.typeText("Plan")
        app.buttons["folders_add_create"].tap()

        XCTAssertTrue(waitForReceipt("POST", path: "/v1/notes"), "The note was never created")
        let post = try XCTUnwrap(fixture.receipts.first { $0.method == "POST" && $0.path == "/v1/notes" })
        let clientID = try jsonObject(post.body)["id"] as? String ?? ""
        XCTAssertFalse(clientID.isEmpty, "The create request carries no client ID")
        var noteSteps = try homeSteps([]) + homeSteps(tree)
        for _ in 0..<8 { noteSteps += try homeSteps(try treeWithNote(clientID, plus: withProject)) }
        fixture.registerNotesSteps(noteSteps, scenario: Self.folderReplayScenario)
        fixture.releaseHeldResponses()

        let title = app.textFields["editor_title"]
        XCTAssertTrue(title.waitForExistence(timeout: 15), "The created note did not open in the editor")
        XCTAssertEqual(title.value as? String, "Plan", "The editor shows another title")
        app.buttons["editor_back"].tap()
        XCTAssertTrue(folderRow("Plan").waitForExistence(timeout: 15),
                "The new note is not listed under Work on return")
        XCTAssertTrue(folderRow("Projects").exists, "The new folder left the tree")
    }

    // folders-tab#AC-029
    /// A create rejected because its id is in use keeps the sheet with the name and an error, and the tree is
    /// unchanged;
    /// Retry sends the same client ID and the created note opens in the editor.
    func testRejectedCreateKeepsTheSheetAndRetryReusesTheClientID() throws {
        let createReplay = try SharedScenario.load("note-editor-create-replay.json")
        let tree = try folderTreeItems()
        var steps = try homeSteps([]) + homeSteps(tree)
        for _ in 0..<8 { steps += try homeSteps(tree) }
        let rejected = try NotesFixture.createRoute(from: createReplay, outcome: "id-in-use")
        let created = try NotesFixture.createRoute(from: createReplay, outcome: "created")
        try launchFoldersReplay(steps: steps, routes: [rejected, created])

        app.buttons["Add to Work"].tap()
        app.buttons["folders_add_new_note"].tap()
        let field = app.textFields["folders_add_name_field"]
        XCTAssertTrue(field.waitForExistence(timeout: 5), "The name field did not open")
        field.typeText("Plan")
        let rowsBefore = treeRowLabels()
        app.buttons["folders_add_create"].tap()

        XCTAssertTrue(app.staticTexts["folders_add_error"].waitForExistence(timeout: 10),
                "The rejected create showed no error")
        XCTAssertEqual(app.buttons["folders_add_create"].label, "Retry", "The sheet does not offer Retry")
        XCTAssertTrue(app.descendants(matching: .any)["folders_add_name_sheet"].exists,
                "The sheet closed after the rejected create")
        XCTAssertEqual(field.value as? String, "Plan", "The entered name was lost")
        XCTAssertFalse(folderRow("Plan").exists, "The tree changed after the rejected create")
        XCTAssertEqual(treeRowLabels(), rowsBefore, "The tree rows changed under the sheet after the rejected create")
        XCTAssertEqual(fixture.receipts.filter { $0.method == "POST" && $0.path == "/v1/notes" }.count, 1)
        let first = try XCTUnwrap(fixture.receipts.first { $0.method == "POST" && $0.path == "/v1/notes" })
        let clientID = try jsonObject(first.body)["id"] as? String ?? ""
        XCTAssertFalse(clientID.isEmpty, "The create request carries no client ID")

        var noteSteps = try homeSteps([]) + homeSteps(tree)
        for _ in 0..<8 { noteSteps += try homeSteps(try treeWithNote(clientID, plus: tree)) }
        fixture.registerNotesSteps(noteSteps, scenario: Self.folderReplayScenario)
        app.buttons["folders_add_create"].tap()

        XCTAssertTrue(app.textFields["editor_title"].waitForExistence(timeout: 15),
                "Retry did not open the created note")
        let posts = fixture.receipts.filter { $0.method == "POST" && $0.path == "/v1/notes" }
        XCTAssertEqual(posts.count, 2, "Retry did not send exactly one more create")
        let retryID = try jsonObject(posts.last?.body)["id"] as? String ?? ""
        XCTAssertEqual(retryID, clientID, "Retry did not reuse the client ID")
    }
    // folders-tab#AC-028 note-editor#AC-017
    /// Production Journey TC-US-2-01: the add sheet on the Work folder creates a note; the created note opens in the
    /// editor, and Back to Folders lists it under Work, which stays expanded (the row sits one level deeper).
    func testProductionJourneyCreatedNoteReturnsToFoldersUnderItsExpandedFolder() throws {
        let createReplay = try SharedScenario.load("note-editor-create-replay.json")
        let tree = try folderTreeItems()
        var steps = try homeSteps([]) + homeSteps(tree)
        for _ in 0..<8 { steps += try homeSteps(tree) }
        try launchFoldersReplay(steps: steps, routes: [try createdRoute(from: createReplay)])

        app.buttons["Add to Work"].tap()
        app.buttons["folders_add_new_note"].tap()
        let field = app.textFields["folders_add_name_field"]
        XCTAssertTrue(field.waitForExistence(timeout: 5), "The name field did not open")
        field.typeText("Plan")
        app.buttons["folders_add_create"].tap()

        XCTAssertTrue(waitForReceipt("POST", path: "/v1/notes"), "The note was never created")
        let post = try XCTUnwrap(fixture.receipts.first { $0.method == "POST" && $0.path == "/v1/notes" })
        let clientID = try jsonObject(post.body)["id"] as? String ?? ""
        XCTAssertFalse(clientID.isEmpty, "The create request carries no client ID")
        var noteSteps = try homeSteps([]) + homeSteps(tree)
        for _ in 0..<8 { noteSteps += try homeSteps(try treeWithNote(clientID, plus: tree)) }
        fixture.registerNotesSteps(noteSteps, scenario: Self.folderReplayScenario)
        fixture.releaseHeldResponses()

        let title = app.textFields["editor_title"]
        XCTAssertTrue(title.waitForExistence(timeout: 15), "The created note did not open in the editor")
        XCTAssertEqual(title.value as? String, "Plan", "The editor shows another title")
        app.buttons["editor_back"].tap()

        XCTAssertTrue(folderRow("Plan").waitForExistence(timeout: 15), "The created note is not listed on return")
        XCTAssertTrue(folderRow("Work").exists, "The folder left the tree")
        XCTAssertGreaterThan(
            folderRow("Plan").frame.minX, folderRow("Work").frame.minX,
            "The created note is not shown one level under its expanded folder"
        )
    }
}
