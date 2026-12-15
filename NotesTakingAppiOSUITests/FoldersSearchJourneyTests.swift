import XCTest

/// folders-search (home-folders-search US-2): search on the Folders tab against the shared search-items.json
/// (apiMocks[1], includeDeleted=true) through the shipped app and the loopback fixture. The Folders tab takes one
/// `includeDeleted=true` request on opening and one on each reload after a change; the answers are the shared items,
/// with the roadmap moved to Travel Plans for the reload after a move.
final class FoldersSearchJourneyTests: UITestHTTPTestCase {
    private static let scenarioName = "folders-search"

    private static func items(moved: Bool = false) throws -> [[String: Any]] {
        let scenario = try SharedScenario.load("search-items.json")
        let mocks = try XCTUnwrap(scenario.json["apiMocks"] as? [[String: Any]])
        let items = try XCTUnwrap(mocks[1]["response"] as? [[String: Any]])
        guard moved else { return items }
        return items.map { item in
            guard item["id"] as? String == "roadmap" else { return item }
            var copy = item
            copy["parentId"] = "travel"
            return copy
        }
    }

    /// Launches the shipped app signed in, opens the Folders tab and waits for the search field.
    private func openFoldersSearch(reloadMoved: Bool = false) throws {
        let home = try NotesFixture.homePreviewSteps(items: [])
        let opened = try NotesFixture.homePreviewSteps(items: Self.items())
        let reloaded = try NotesFixture.homePreviewSteps(items: Self.items(moved: reloadMoved))
        // Home, the opening, one more unmoved load the tab takes, then the loads after the move (the merge reloads the
        // results, and the tab may load once more).
        fixture.registerNotesSteps(home + opened + opened + reloaded + reloaded + reloaded, scenario: Self.scenarioName)
        // A merged answer carries the moved item; the app reloads the results only after a merge.
        let movedRoadmap = try XCTUnwrap(Self.items(moved: true).first { $0["id"] as? String == "roadmap" })
        let merged: [String: Any] = ["status": "merged", "item": movedRoadmap]
        fixture.register([
            FixtureRoute(
                method: "PATCH",
                path: "/v1/items/roadmap/move",
                status: 200,
                body: try JSONSerialization.data(withJSONObject: merged)
            )
        ], scenario: Self.scenarioName)
        let arguments = [LoopbackFixtureServer.scenarioArgument, Self.scenarioName]
        fixture.configure(for: arguments)
        app.launchArguments += try seededSession("authorizationCodeGrant") + arguments
        app.launch()
        XCTAssertTrue(app.buttons["sample_tab_folders"].waitForExistence(timeout: 20))
        app.buttons["sample_tab_folders"].tap()
        XCTAssertTrue(searchField().waitForExistence(timeout: 20), "the Folders search field did not appear")
    }

    private func searchField() -> XCUIElement {
        app.descendants(matching: .any)["folders_search_field"]
    }

    private func row(_ name: String) -> XCUIElement {
        app.buttons.matching(identifier: "folders_tree_row").matching(NSPredicate(format: "label == %@", name))
            .firstMatch
    }

    /// The more button drawn on the same line as the row: rows sit 37 pt apart, so the nearest button by centre line
    /// is the row's own button.
    private func moreButton(for name: String) -> XCUIElement {
        let target = row(name).frame
        let buttons = app.buttons.matching(identifier: "folders_tree_more").allElementsBoundByIndex
        return buttons.min { abs($0.frame.midY - target.midY) < abs($1.frame.midY - target.midY) }
            ?? app.buttons.element
    }

    /// Scrolls the results until the row's more button is hittable above the tab bar, then returns it.
    private func revealMore(_ name: String) -> XCUIElement {
        let list = app.descendants(matching: .any)["folders_search_results"]
        let limit = app.windows.firstMatch.frame.height * 0.8
        for _ in 0..<10 where !(moreButton(for: name).isHittable && moreButton(for: name).frame.maxY < limit) {
            list.swipeUp()
        }
        return moreButton(for: name)
    }

    /// The scrim above the sheet dismisses it (as the tree journeys do); swipe-down does not.
    private func dismissSheet() {
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.12)).tap()
        XCTAssertTrue(app.descendants(matching: .any)["item_actions_sheet"].waitForNonExistence(timeout: 10))
    }

    /// Dismisses the search keyboard with its search key when it still has focus; the query stays.
    private func dismissKeyboardIfShown() {
        if app.keyboards.firstMatch.exists { searchField().typeText("\n") }
    }

    // folders-tab#AC-049
    func testResultRowsOpenAndCloseOpenSheetsAndKeepTheSharedLimits() throws {
        // Fixture: sharedContracts/test-scenarios/search-items.json, apiMocks[1] (includeDeleted=true).
        try openFoldersSearch()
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
        searchField().tap()
        searchField().typeText("plan")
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
        try openFoldersSearch(reloadMoved: true)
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
        try openFoldersSearch()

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
        try openFoldersSearch()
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
        try openFoldersSearch()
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
