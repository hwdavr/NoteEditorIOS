import XCTest

/// folders-search (home-folders-search US-2): search on the Folders tab against the shared search-items.json
/// (apiMocks[1], includeDeleted=true) through the shipped app and the loopback fixture. The Folders tab takes one
/// `includeDeleted=true` request on opening and one on each reload after a change; the answers are the shared items,
/// with the roadmap moved to Travel Plans for the reload after a move.
final class FoldersSearchJourneyTests: FoldersSearchJourneyTestCase {
    // folders-tab#AC-049
    func testResultRowsOpenAndCloseOpenSheetsAndKeepTheSharedLimits() throws {
        // Fixture: sharedContracts/test-scenarios/search-items.json, apiMocks[1] (includeDeleted=true).
        let search = try SharedScenario.load("search-items.json")
        try openFoldersSearch(scenario: search)
        searchField().tap()
        searchField().typeText("plan")
        XCTAssertTrue(app.descendants(matching: .any)["folders_search_results"].waitForExistence(timeout: 10))
        XCTAssertTrue(row("Day 1 plan").waitForExistence(timeout: 5))

        // A folder collapses and opens in the results; selecting a note opens the production editor.
        row("Travel Plans").tap()
        XCTAssertFalse(row("Day 1 plan").exists)
        row("Travel Plans").tap()
        XCTAssertTrue(row("Day 1 plan").waitForExistence(timeout: 5))
        row("Hong Kong Itinerary").tap()
        let title = app.textFields["editor_title"]
        let body = app.textViews["editor_body"]
        XCTAssertTrue(title.waitForExistence(timeout: 15), "A searched note did not open the editor")
        XCTAssertTrue(body.waitForExistence(timeout: 10), "The searched note body did not open")
        XCTAssertEqual(title.value as? String, "Hong Kong Itinerary")
        XCTAssertEqual(body.value as? String, "Hotel and ferry plan")
        XCTAssertTrue(
            fixture.receipts.contains { $0.method == "GET" && $0.query == "includeDeleted=true" && $0.step == 2 },
            "Opening the searched note did not load its detail"
        )
        app.buttons["editor_back"].tap()
        XCTAssertTrue(app.buttons["sample_tab_folders"].isSelected, "Back did not return to the Folders tab")
        XCTAssertTrue(searchField().waitForExistence(timeout: 10), "Back did not return to the Folders screen")

        // A shared result's more button opens its actions sheet; the sheet closes without a request.
        // The query stays across the editor (search context is kept), so it is not typed again.
        XCTAssertEqual(searchField().value as? String, "plan", "the query did not stay across the editor")
        XCTAssertTrue(app.descendants(matching: .any)["folders_search_results"].waitForExistence(timeout: 10))
        let requests = fixture.receipts.count
        dismissKeyboardIfShown()
        revealMore("Release plan").tap()
        XCTAssertTrue(app.descendants(matching: .any)["item_actions_sheet"].waitForExistence(timeout: 10))
        XCTAssertFalse(app.buttons["item_action_move"].isEnabled, "a read-only shared item must not offer move")
        dismissSheet()
        XCTAssertEqual(fixture.receipts.count, requests)
    }

    // folders-tab#AC-059
    func testMoveFromTheResultsReturnsWithTheQueryAndTheUpdatedMatches() throws {
        // Fixture: sharedContracts/test-scenarios/search-items.json, apiMocks[1] (includeDeleted=true).
        let search = try SharedScenario.load("search-items.json")
        try openFoldersSearch(
            scenario: search,
            reloaded: try Self.items(from: search, moved: true),
            routes: [try Self.mergedRoute("PATCH", "/v1/items/roadmap/move", item: try Self.movedRoadmap(from: search))]
        )
        searchField().tap()
        searchField().typeText("plan")
        XCTAssertTrue(row("Quarterly roadmap").waitForExistence(timeout: 10))

        // Act: move the roadmap to Travel Plans from its results row.
        dismissKeyboardIfShown()
        revealMore("Quarterly roadmap").tap()
        XCTAssertTrue(app.descendants(matching: .any)["item_actions_sheet"].waitForExistence(timeout: 10))
        app.descendants(matching: .any)["item_action_move"].tap()
        app.buttons.matching(identifier: "move_destination")
            .matching(NSPredicate(format: "label CONTAINS %@", "Travel Plans")).firstMatch.tap()
        app.buttons["move_confirm_button"].tap()
        XCTAssertTrue(app.descendants(matching: .any)["item_actions_sheet"].waitForNonExistence(timeout: 10))

        // Return boundary: the query stays, the roadmap is listed under Travel Plans, and the move was sent.
        // The results reload once the move merges: wait for that load (the fourth Folders request) before asserting.
        let deadline = Date().addingTimeInterval(20)
        while !fixture.receipts.contains(where: { $0.method == "GET" && $0.step == 3 }) && Date() < deadline {
            Thread.sleep(forTimeInterval: 0.2)
        }
        XCTAssertTrue(fixture.receipts.contains { $0.method == "GET" && $0.step == 3 }, "the results were not reloaded")
        XCTAssertEqual(searchField().value as? String, "plan")
        XCTAssertTrue(app.descendants(matching: .any)["folders_search_results"].waitForExistence(timeout: 20))
        let patch = try XCTUnwrap(fixture.receipts.first { $0.method == "PATCH" })
        XCTAssertEqual(patch.path, "/v1/items/roadmap/move")

        // A second gesture on the returned results: the same row opens its sheet again, and Back closes it.
        revealMore("Quarterly roadmap").tap()
        XCTAssertTrue(app.descendants(matching: .any)["item_actions_sheet"].waitForExistence(timeout: 10))
        dismissSheet()
        XCTAssertEqual(searchField().value as? String, "plan")
    }

    // keyboard-open:folders_search_field
    func testFocusingTheFieldOpensTheKeyboardAboveTheFieldAndHidesTheTabBar() throws {
        try openFoldersSearch(scenario: try SharedScenario.load("search-items.json"))

        searchField().tap()

        let keyboard = app.keyboards.firstMatch
        XCTAssertTrue(keyboard.waitForExistence(timeout: 10), "the keyboard did not open")
        XCTAssertLessThan(keyboard.frame.minY, app.frame.maxY, "the software keyboard is not on screen")
        XCTAssertFalse(app.buttons["sample_tab_folders"].isHittable, "the tab bar stayed above the keyboard")
        XCTAssertTrue(
            searchField().frame.maxY <= keyboard.frame.minY,
            "the search field ends below the keyboard top"
        )
    }

    // keyboard-dismiss:folders_search_field
    func testTheSearchKeyDismissesTheKeyboardRestoresTheTabBarAndKeepsTheQuery() throws {
        try openFoldersSearch(scenario: try SharedScenario.load("search-items.json"))
        searchField().tap()
        searchField().typeText("plan")
        XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 10))

        dismissKeyboardIfShown()

        XCTAssertTrue(app.keyboards.firstMatch.waitForNonExistence(timeout: 10), "the keyboard stayed open")
        let tabBar = app.buttons["sample_tab_folders"]
        XCTAssertTrue(tabBar.waitForExistence(timeout: 10))
        XCTAssertLessThanOrEqual(
            tabBar.frame.maxY,
            app.frame.maxY,
            "the tab bar is not back at the bottom of the screen"
        )
        XCTAssertLessThan(searchField().frame.maxY, tabBar.frame.minY, "the search field overlaps the restored tab bar")
        XCTAssertEqual(searchField().value as? String, "plan")
    }

    // folders-tab (plan risk 4): the 48 pt more targets overlap the next 37 pt row, so a touch near the shared edge of
    // two adjacent rows must open the row that was touched, for every adjacent pair on screen.
    func testTappingNearTheEdgeOfAdjacentRowsOpensTheTouchedRow() throws {
        try openFoldersSearch(scenario: try SharedScenario.load("search-items.json"))
        searchField().tap()
        searchField().typeText("plan")
        XCTAssertTrue(app.descendants(matching: .any)["folders_search_results"].waitForExistence(timeout: 20))

        let names = visibleRowNames()
        XCTAssertGreaterThanOrEqual(names.count, 3, "the plan results show fewer than three rows to test adjacency")
        for index in 0..<(names.count - 1) {
            touchEdge(of: names[index], fraction: 0.9, expecting: names[index])
            dismissSheet()
            touchEdge(of: names[index + 1], fraction: 0.1, expecting: names[index + 1])
            dismissSheet()
        }
    }

    /// Labels of the result rows on screen above the tab bar, top to bottom.
    private func visibleRowNames() -> [String] {
        let limit = app.windows.firstMatch.frame.height * 0.8
        return app.buttons.matching(identifier: "folders_tree_row").allElementsBoundByIndex
            .filter { $0.frame.minY >= 0 && $0.frame.maxY < limit }
            .sorted { $0.frame.minY < $1.frame.minY }
            .map(\.label)
    }

    /// Taps the more target of `name` at `fraction` of its height and expects the sheet of `expecting` to open.
    private func touchEdge(of name: String, fraction: CGFloat, expecting: String) {
        moreButton(for: name).coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: fraction)).tap()
        XCTAssertTrue(
            app.descendants(matching: .any)["item_actions_sheet"].waitForExistence(timeout: 10),
            "no actions sheet opened for \(name)"
        )
        // The heading combines its name and subtitle into one label ("Work, Folder options"); the name comes first.
        let heading = app.descendants(matching: .any)["item_actions_heading"].label
        XCTAssertTrue(
            heading == expecting || heading.hasPrefix("\(expecting), "),
            "a touch at the edge of \(name) opened the sheet of \(heading)"
        )
    }
}

// MARK: Add during search (group 4): TC-US-2-21

extension FoldersSearchJourneyTests {
    private static let addScenario = "folders-search-add"

    private func bodyObject(_ text: String?) throws -> [String: Any] {
        try XCTUnwrap(text.flatMap { try? JSONSerialization.jsonObject(with: Data($0.utf8)) } as? [String: Any])
    }

    private func waitForPOST(_ path: String, timeout: TimeInterval = 15) -> Bool {
        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline {
            if fixture.receipts.contains(where: { $0.method == "POST" && $0.path == path }) { return true }
            RunLoop.current.run(until: Date().addingTimeInterval(0.1))
        }
        return false
    }

    // folders-tab#AC-060
    /// A note added from a search result clears the query; on return the note is listed under its folder in the tree.
    func testAddingANoteFromAResultClearsTheQueryAndListsTheNoteInTheTree() throws {
        let search = try SharedScenario.load("search-items.json")
        let createReplay = try SharedScenario.load("note-editor-create-replay.json")
        let base = try Self.items(from: search)
        var steps = try NotesFixture.homePreviewSteps(items: [])
        for _ in 0..<4 { steps += try NotesFixture.homePreviewSteps(items: base) }
        fixture.registerNotesSteps(steps, scenario: Self.addScenario)
        fixture.register([try NotesFixture.createRoute(from: createReplay, outcome: "created", hold: true)],
                         scenario: Self.addScenario)
        let arguments = [LoopbackFixtureServer.scenarioArgument, Self.addScenario]
        fixture.configure(for: arguments)
        app.launchArguments += try seededSession("authorizationCodeGrant") + arguments
        app.launch()
        XCTAssertTrue(app.buttons["sample_tab_folders"].waitForExistence(timeout: 20))
        app.buttons["sample_tab_folders"].tap()
        XCTAssertTrue(searchField().waitForExistence(timeout: 20), "the Folders search field did not appear")

        searchField().tap()
        searchField().typeText("plan")
        XCTAssertTrue(app.descendants(matching: .any)["folders_search_results"].waitForExistence(timeout: 10))
        dismissKeyboardIfShown()
        let add = app.buttons["Add to Travel Plans"]
        XCTAssertTrue(add.waitForExistence(timeout: 5), "the Travel Plans result has no add button")
        add.tap()
        app.buttons["folders_add_new_note"].tap()
        let field = app.textFields["folders_add_name_field"]
        XCTAssertTrue(field.waitForExistence(timeout: 5), "the name field did not open")
        field.tap()
        field.typeText("Trip plan")
        app.buttons["folders_add_create"].tap()

        XCTAssertTrue(waitForPOST("/v1/notes"), "the note was never created")
        let post = try XCTUnwrap(fixture.receipts.first { $0.method == "POST" && $0.path == "/v1/notes" })
        let body = try bodyObject(post.body)
        XCTAssertEqual(body["parentId"] as? String, "travel", "the note was not created in the result's folder")
        XCTAssertEqual(body["name"] as? String, "Trip plan")
        let clientID = body["id"] as? String ?? ""
        XCTAssertFalse(clientID.isEmpty, "the create request carries no client ID")

        // The created note joins the list; every list step after Home carries it, so each load gets the same answer.
        let note: [String: Any] = [
            "id": clientID, "userId": "fixture-account", "type": "note", "parentId": "travel", "name": "Trip plan",
            "content": "", "sortKey": "a0", "version": 1, "deviceId": "fixture-device", "lastSyncedVersion": 1,
            "createdAt": "2026-01-01T00:00:00Z", "updatedAt": "2026-05-01T00:00:00Z", "deletedAt": NSNull(),
            "isFavorite": false, "isShared": false, "accessRole": "full_access"
        ]
        var later = try NotesFixture.homePreviewSteps(items: [])
        for _ in 0..<10 { later += try NotesFixture.homePreviewSteps(items: base + [note]) }
        fixture.registerNotesSteps(later, scenario: Self.addScenario)
        fixture.releaseHeldResponses()

        let title = app.textFields["editor_title"]
        XCTAssertTrue(title.waitForExistence(timeout: 15), "the created note did not open in the editor")
        app.buttons["editor_back"].tap()
        XCTAssertTrue(searchField().waitForExistence(timeout: 10), "Back did not return to the Folders screen")
        XCTAssertFalse(
            app.descendants(matching: .any)["folders_search_results"].exists, "the query was not cleared after the add"
        )
        XCTAssertNotEqual(searchField().value as? String, "plan", "the query was not cleared after the add")
        XCTAssertTrue(row("Trip plan").waitForExistence(timeout: 15), "the new note is not listed in the tree")
    }
}
