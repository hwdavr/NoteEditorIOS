import XCTest

/// folders-tree-sheets (folders-tab FR-008 to FR-012): the My Notes tree, the Add sheet and the actions sheets of the
/// Folders tab against the loopback fixture. Home takes the first request; each Folders opening or reload takes one
/// `includeDeleted=true` request, answered in order by the lists below.
final class FoldersTreeJourneyTests: UITestHTTPTestCase {
    private static let scenarioName = "folders-tree"

    private static func item(
        _ id: String,
        _ type: String,
        _ name: String,
        parent: String? = nil,
        key: String
    ) -> [String: Any] {
        [
            "id": id, "userId": "fixture-account", "type": type, "parentId": parent as Any? ?? NSNull(),
            "name": name, "content": "", "sortKey": key, "version": 1, "deviceId": "fixture-device",
            "lastSyncedVersion": 1, "createdAt": "2026-01-01T00:00:00Z", "updatedAt": "2026-05-01T00:00:00Z",
            "deletedAt": NSNull(), "isFavorite": false, "isShared": false, "accessRole": "full_access"
        ]
    }

    private static let first: [[String: Any]] = [
        item("work", "folder", "Work", key: "a0"),
        item("plan", "note", "Roadmap", parent: "work", key: "a0"),
        item("ideas", "folder", "Ideas", key: "a1")
    ]

    private static var second: [[String: Any]] {
        first + [item("new", "folder", "Projects", parent: "work", key: "a00")]
    }

    /// Folders start collapsed and can be expanded and collapsed again.
    func testFolderRowExpandsAndCollapses() throws {
        try openFolders()
        XCTAssertFalse(row("Roadmap").exists)

        row("Work").tap()
        XCTAssertTrue(row("Roadmap").waitForExistence(timeout: 5))
        row("Work").tap()
        XCTAssertFalse(row("Roadmap").exists)
    }

    // folders-tab#AC-002
    /// A production tree folder expands, its note opens with content, and Back restores the expanded origin.
    func testFolderTreeNoteOpensAndReturnsToExpandedTree() throws {
        // Fixture: sharedContracts/test-scenarios/home-preview-items.json.
        let scenario = try SharedScenario.load("home-preview-items.json")
        guard let mock = (scenario.json["apiMocks"] as? [[String: Any]])?.first,
              let items = mock["response"] as? [[String: Any]] else {
            throw SharedScenarioError.malformed("home-preview-items.json#apiMocks[0].response")
        }
        try openFolders(treeStep: try Self.step(items: items), later: items, waitForRows: false)
        XCTAssertTrue(row("Projects").waitForExistence(timeout: 15), "The fixture folder did not appear")

        row("Projects").tap()
        let note = row("Direct")
        XCTAssertTrue(note.waitForExistence(timeout: 10), "The folder did not reveal its note")
        note.tap()

        XCTAssertTrue(app.textFields["editor_title"].waitForExistence(timeout: 15), "The folder note did not open")
        XCTAssertEqual(app.textFields["editor_title"].value as? String, "Direct")
        XCTAssertEqual(app.textViews["editor_body"].value as? String, "Direct body")
        app.buttons["editor_back"].tap()
        XCTAssertTrue(row("Projects").waitForExistence(timeout: 15), "Back did not return to the Folders tree")
        XCTAssertTrue(fixture.receipts.allSatisfy { $0.method == "GET" }, "Opening a tree note sent a mutation")
    }

    // folders-tab#AC-003
    /// Shared notes from the loaded fixture are visible in a Shared section when search is inactive.
    func testSharedFixtureNotesAppearInSharedSectionWithoutSearch() throws {
        // Fixture: sharedContracts/test-scenarios/search-items.json, apiMocks[1] (includeDeleted=true).
        let scenario = try SharedScenario.load("search-items.json")
        guard let mocks = scenario.json["apiMocks"] as? [[String: Any]],
              let items = mocks.first(where: { ($0["query"] as? [String: Any])?["includeDeleted"] as? String == "true" })?["response"] as? [[String: Any]] else {
            throw SharedScenarioError.malformed("search-items.json#apiMocks[includeDeleted=true].response")
        }
        try openFolders(treeStep: try Self.step(items: items), later: items, waitForRows: false)
        let allNotes = app.buttons["folders_collection_all_notes"]
        XCTAssertTrue(allNotes.waitForExistence(timeout: 15), "Folders collections did not appear")
        let loaded = XCTNSPredicateExpectation(predicate: NSPredicate(format: "isEnabled == true"), object: allNotes)
        XCTAssertEqual(XCTWaiter.wait(for: [loaded], timeout: 15), .completed, "Shared fixture did not load")
        let search = app.textFields["folders_search_field"]
        XCTAssertEqual(search.value as? String, search.placeholderValue, "Search must be inactive")

        let scroll = app.scrollViews.firstMatch
        for _ in 0..<8 where !app.staticTexts["Team plan"].isHittable { scroll.swipeUp() }
        XCTAssertTrue(app.staticTexts["Shared"].exists, "The Shared section heading is missing")
        XCTAssertTrue(app.staticTexts["Release plan"].exists, "The shared fixture note is missing")
        XCTAssertTrue(app.staticTexts["Team plan"].exists, "The shared top-level fixture note is missing")
    }

    /// The scrim above the sheet dismisses it.
    private func tapOutsideSheet() {
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.12)).tap()
    }

    /// AC-026: the Add sheet opens from both plus buttons and dismisses; Cancel in the name step sends nothing.
    func testAddSheetOpensAndDismisses() throws {
        try openFolders()
        app.buttons["folders_tree_add_root"].tap()
        XCTAssertTrue(app.buttons["folders_add_new_folder"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["folders_add_new_note"].isEnabled)
        let option = app.buttons["folders_add_new_folder"]
        tapOutsideSheet()
        XCTAssertTrue(waitForDisappearance(of: option))

        app.buttons["Add to Work"].tap()
        app.buttons["folders_add_new_note"].tap()
        XCTAssertTrue(app.buttons["folders_add_cancel"].waitForExistence(timeout: 5))
        app.buttons["folders_add_cancel"].tap()
        XCTAssertTrue(waitForDisappearance(of: app.buttons["folders_add_cancel"]))
        XCTAssertFalse(fixture.receipts.contains { $0.method == "POST" })
    }

    /// AC-032: the folder actions sheet offers every folder action and dismisses.
    func testFolderActionsSheetOffersActionsAndDismisses() throws {
        try openFolders()
        app.buttons["Options for Work"].tap()
        XCTAssertTrue(app.descendants(matching: .any)["item_actions_sheet"].waitForExistence(timeout: 5))
        for name in ["favorite", "move", "description", "rename", "archive"] {
            XCTAssertTrue(app.buttons["item_action_\(name)"].isEnabled, name)
        }
        tapOutsideSheet()
        XCTAssertTrue(waitForDisappearance(of: app.descendants(matching: .any)["item_actions_sheet"]))
    }

    /// AC-033: the note actions sheet has no description option.
    func testNoteActionsSheetHasNoDescriptionAndDismisses() throws {
        try openFolders()
        row("Work").tap()
        app.buttons["Options for Roadmap"].tap()
        XCTAssertTrue(app.descendants(matching: .any)["item_actions_sheet"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["item_action_description"].exists)
        for name in ["favorite", "move", "rename", "archive"] {
            XCTAssertTrue(app.buttons["item_action_\(name)"].isEnabled, name)
        }
        tapOutsideSheet()
        XCTAssertTrue(waitForDisappearance(of: app.descendants(matching: .any)["item_actions_sheet"]))
    }

    /// folders-tree-loading: the heading's add button is disabled and no rows show while the tree loads.
    func testLoadingTreeDisablesAddAndShowsNoRows() throws {
        try openFolders(treeStep: try Self.step(items: Self.first, hold: true), waitForRows: false)
        XCTAssertTrue(app.buttons["folders_tree_add_root"].waitForExistence(timeout: 20))
        XCTAssertFalse(app.buttons["folders_tree_add_root"].isEnabled)
        XCTAssertFalse(row("Work").exists)
        fixture.releaseHeldResponses()
        XCTAssertTrue(row("Work").waitForExistence(timeout: 20))
    }

    /// folders-tree-failed: a failed load shows the error and Retry, with no rows and the add button disabled.
    func testFailedTreeShowsRetryAndNoRows() throws {
        try openFolders(treeStep: try Self.step(items: [], status: 500), waitForRows: false)
        XCTAssertTrue(app.descendants(matching: .any)["folders_collections_error"].waitForExistence(timeout: 20))
        XCTAssertFalse(app.buttons["folders_tree_add_root"].isEnabled)
        XCTAssertFalse(row("Work").exists)
    }

    /// folders-tree-empty: an account without folders shows the empty message and an enabled add button.
    func testEmptyTreeShowsTheMessage() throws {
        try openFolders(treeStep: try Self.step(items: []), waitForRows: false)
        XCTAssertTrue(app.descendants(matching: .any)["folders_tree_empty"].waitForExistence(timeout: 20))
        XCTAssertTrue(app.buttons["folders_tree_add_root"].isEnabled)
    }

    // state:folders-add-name-failed
    // intent#SC-004
    /// folders-add-name-failed: a rejected create keeps the sheet open with the error and a Retry button.
    func testFailedCreateKeepsTheSheetWithErrorAndRetry() throws {
        try openFolders(posts: [FixtureRoute(method: "POST", path: "/v1/folders", status: 500, body: Data("{}".utf8))])
        app.buttons["Add to Work"].tap()
        app.buttons["folders_add_new_folder"].tap()
        let field = app.textFields["folders_add_name_field"]
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        field.typeText("Projects")
        app.buttons["folders_add_create"].tap()
        XCTAssertTrue(app.staticTexts["folders_add_error"].waitForExistence(timeout: 10))
        XCTAssertEqual(app.buttons["folders_add_create"].label, "Retry")
        XCTAssertTrue(app.buttons["folders_add_cancel"].isHittable)
        XCTAssertTrue(app.descendants(matching: .any)["folders_add_name_sheet"].exists)
    }

    // state:folders-add-name-folder
    // intent#SC-004
    /// AC-026 to AC-029: a folder created from a folder's `+` appears under it, expanded, and the request is the
    /// contracted one. The real keyboard shows with the sheet's buttons still reachable above it.
    func testCreateFolderAppearsExpandedUnderItsParent() throws {
        try openFolders()
        app.buttons["Add to Work"].tap()
        app.buttons["folders_add_new_folder"].tap()
        let field = app.textFields["folders_add_name_field"]
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["folders_add_create"].isEnabled)

        field.typeText("Projects")
        XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 5), "the keyboard did not show")
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = "folders-add-name-keyboard"
        shot.lifetime = .keepAlways
        add(shot)
        XCTAssertTrue(app.buttons["folders_add_create"].isHittable)
        XCTAssertTrue(app.buttons["folders_add_cancel"].isHittable)
        app.buttons["folders_add_create"].tap()

        XCTAssertTrue(row("Projects").waitForExistence(timeout: 10))
        XCTAssertTrue(row("Roadmap").exists)
        XCTAssertFalse(app.descendants(matching: .any)["folders_add_name_sheet"].exists)
        let post = try XCTUnwrap(fixture.receipts.first { $0.method == "POST" })
        XCTAssertEqual(post.path, "/v1/folders")
        let body = try XCTUnwrap(post.body.flatMap { try? JSONSerialization.jsonObject(with: Data($0.utf8)) }
            as? [String: Any])
        XCTAssertEqual(body["parentId"] as? String, "work")
        XCTAssertEqual(body["name"] as? String, "Projects")
        XCTAssertEqual(body["sortKey"] as? String, "a00")
        XCTAssertNil(body["content"])
    }

    /// AC-026: a note created from the My Notes `+` goes to the top level with empty content, after the last root.
    func testCreateNoteAtTopLevelSendsEmptyContent() throws {
        try openFolders()
        app.buttons["folders_tree_add_root"].tap()
        app.buttons["folders_add_new_note"].tap()
        let field = app.textFields["folders_add_name_field"]
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        field.typeText("Plan")
        app.buttons["folders_add_create"].tap()

        let deadline = Date().addingTimeInterval(10)
        while !fixture.receipts.contains(where: { $0.method == "POST" }) && Date() < deadline {
            RunLoop.current.run(until: Date().addingTimeInterval(0.1))
        }
        let post = try XCTUnwrap(fixture.receipts.first { $0.method == "POST" })
        XCTAssertEqual(post.path, "/v1/notes")
        let body = try XCTUnwrap(post.body.flatMap { try? JSONSerialization.jsonObject(with: Data($0.utf8)) }
            as? [String: Any])
        XCTAssertTrue(body["parentId"] is NSNull)
        XCTAssertEqual(body["content"] as? String, "")
        XCTAssertEqual(body["sortKey"] as? String, "a10")
    }

    // MARK: Structure — expected values come from design/*.layout.json (UI-1)

    // state:folders-tree-ready
    // intent#SC-004
    func testTreeRowsMatchTheDesign() throws {
        try openFolders()
        let heading = app.buttons["folders_tree_add_root"].frame
        XCTAssertEqual(heading.minX, 335.5, accuracy: 4)
        XCTAssertEqual(heading.minY, 263.3, accuracy: 4)
        let work = row("Work").frame
        XCTAssertEqual(work.minX, 15, accuracy: 4)
        XCTAssertEqual(work.minY, 296.3, accuracy: 4)
        XCTAssertEqual(work.height, 37, accuracy: 2)
        XCTAssertEqual(row("Ideas").frame.minY, work.maxY, accuracy: 4)
    }

    // MARK: Helpers

    private func row(_ name: String) -> XCUIElement {
        app.buttons.matching(identifier: "folders_tree_row").matching(NSPredicate(format: "label == %@", name))
            .firstMatch
    }

    private func waitForDisappearance(of element: XCUIElement) -> Bool {
        let gone = XCTNSPredicateExpectation(predicate: NSPredicate(format: "exists == false"), object: element)
        return XCTWaiter.wait(for: [gone], timeout: 10) == .completed
    }

    // keyboard-open:folders_add_name_field
    /// IME production boundary, open: the real keyboard shows and the sheet's controls stay above its edge.
    func testImeOpenKeepsSheetButtonsAboveKeyboard() throws {
        try openFolders()
        app.buttons["Add to Work"].tap()
        app.buttons["folders_add_new_folder"].tap()
        let field = app.textFields["folders_add_name_field"]
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        field.tap()
        XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 5), "the keyboard did not show")
        let edge = app.keyboards.firstMatch.frame.minY
        XCTAssertTrue(app.buttons["folders_add_create"].frame.maxY <= edge)
        XCTAssertTrue(app.buttons["folders_add_cancel"].frame.maxY <= edge)
        XCTAssertTrue(field.frame.maxY <= edge)
    }

    // keyboard-dismiss:folders_add_name_field
    /// IME production boundary, dismiss: after the keyboard goes the sheet stays open and its controls are restored.
    func testImeDismissKeepsSheetOpenAndRestoresGeometry() throws {
        try openFolders()
        app.buttons["Add to Work"].tap()
        app.buttons["folders_add_new_folder"].tap()
        let field = app.textFields["folders_add_name_field"]
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        field.tap()
        XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 5), "the keyboard did not show")
        let raised = app.buttons["folders_add_create"].frame.maxY
        field.typeText("\n")
        XCTAssertTrue(app.keyboards.firstMatch.waitForNonExistence(timeout: 5), "the keyboard did not hide")
        XCTAssertTrue(app.descendants(matching: .any)["folders_add_name_sheet"].exists)
        XCTAssertGreaterThanOrEqual(app.buttons["folders_add_create"].frame.maxY, raised)
    }

    private static func step(items: [[String: Any]], status: Int = 200, hold: Bool = false) throws -> NotesStep {
        let base = try NotesFixture.homePreviewSteps(items: items, holdFirst: hold)[0]
        return NotesStep(authorization: base.authorization, status: status, body: base.body, hold: hold)
    }

    private func openFolders(
        treeStep: NotesStep? = nil,
        posts: [FixtureRoute]? = nil,
        later: [[String: Any]]? = nil,
        waitForRows: Bool = true
    ) throws {
        let home = try NotesFixture.homePreviewSteps(items: [])
        let initial = try treeStep.map { [$0] } ?? NotesFixture.homePreviewSteps(items: Self.first)
        let reloaded = try NotesFixture.homePreviewSteps(items: later ?? Self.second)
        fixture.registerNotesSteps(home + initial + reloaded + reloaded, scenario: Self.scenarioName)
        fixture.register(posts ?? [
            FixtureRoute(method: "POST", path: "/v1/folders", status: 201, body: Data("{}".utf8)),
            FixtureRoute(method: "POST", path: "/v1/notes", status: 201, body: Data("{}".utf8))
        ], scenario: Self.scenarioName)
        let arguments = [LoopbackFixtureServer.scenarioArgument, Self.scenarioName]
        fixture.configure(for: arguments)
        app.launchArguments += try seededSession("authorizationCodeGrant") + arguments
        app.launch()
        XCTAssertTrue(app.buttons["sample_tab_folders"].waitForExistence(timeout: 20))
        app.buttons["sample_tab_folders"].tap()
        if waitForRows {
            XCTAssertTrue(row("Work").waitForExistence(timeout: 20), "the tree did not load")
        }
    }
}

// MARK: Move to

extension FoldersTreeJourneyTests {
    /// A long tree still scrolls to its end after a failed move: the last folder rests fully above the message.
    func testLongMoveTreeScrollsAboveTheFailureMessage() throws {
        let folders = (1...30).map { Self.item("f\($0)", "folder", "Folder \($0)", key: String(format: "b%02d", $0)) }
        let long = Self.first + folders
        try openFolders(
            treeStep: try Self.step(items: long),
            posts: [FixtureRoute(method: "PATCH", path: "/v1/items/plan/move", status: 500, body: Data("{}".utf8))],
            later: long
        )
        row("Work").tap()
        app.buttons["Options for Roadmap"].tap()
        app.buttons["item_action_move"].tap()
        let destinations = app.buttons.matching(identifier: "move_destination")
        XCTAssertTrue(destinations.firstMatch.waitForExistence(timeout: 10))
        destinations.firstMatch.tap()
        app.buttons["move_confirm_button"].tap()
        let error = app.staticTexts["move_error"]
        XCTAssertTrue(error.waitForExistence(timeout: 10))

        let last = destinations.matching(NSPredicate(format: "label == %@", "Folder 30")).firstMatch
        for _ in 0..<8 where !(last.isHittable && last.frame.maxY <= error.frame.minY) {
            let start = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.75))
            let end = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.25))
            start.press(forDuration: 0.05, thenDragTo: end)
        }
        XCTAssertTrue(last.isHittable)
        XCTAssertLessThanOrEqual(last.frame.maxY, error.frame.minY)
        XCTAssertGreaterThanOrEqual(last.frame.height, 48)
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = "move-long-tree-failed"
        shot.lifetime = .keepAlways
        add(shot)
    }
}
