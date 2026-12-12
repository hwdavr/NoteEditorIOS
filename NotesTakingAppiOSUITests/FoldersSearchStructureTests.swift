import XCTest

/// home-folders-search UI_contract states UI-1 to UI-11 on the shipped app over the loopback fixture: each state's
/// identifiers, copy, presence or absence, and 37 pt row height (4 pt tolerance). Home takes the first request, the
/// Folders tab takes the next one; the answers are the shared search-items.json items.
final class FoldersSearchStructureTests: UITestHTTPTestCase {
    private static let scenarioName = "search-structure"
    private static let tolerance: CGFloat = 4

    private static func items() throws -> [[String: Any]] {
        let scenario = try SharedScenario.load("search-items.json")
        let mocks = try XCTUnwrap(scenario.json["apiMocks"] as? [[String: Any]])
        return try XCTUnwrap(mocks[1]["response"] as? [[String: Any]])
    }

    /// Signs in and launches the shipped app; `holdHome`, `holdFolders` and `folderStatus` shape the answers.
    private func launch(
        holdHome: Bool = false,
        homeStatus: Int = 200,
        holdFolders: Bool = false,
        folderStatus: Int = 200
    ) throws {
        let items = try Self.items()
        let home = try steps(items: items, hold: holdHome, status: homeStatus)
        let folders = try steps(items: items, hold: holdFolders, status: folderStatus)
        fixture.registerNotesSteps(home + folders + folders, scenario: Self.scenarioName)
        let arguments = [LoopbackFixtureServer.scenarioArgument, Self.scenarioName]
        fixture.configure(for: arguments)
        app.launchArguments += try UITestAuth.seededSession("authorizationCodeGrant") + arguments
        app.launch()
        XCTAssertTrue(app.descendants(matching: .any)["home_search_field"].waitForExistence(timeout: 20)
            || app.buttons["sample_tab_folders"].waitForExistence(timeout: 20), "the app did not reach its first tab")
    }

    private func steps(items: [[String: Any]], hold: Bool, status: Int) throws -> [NotesStep] {
        try NotesFixture.homePreviewSteps(items: items, holdFirst: hold).map {
            status == 200 ? $0 : NotesStep(authorization: $0.authorization, status: status, body: Data(), hold: false)
        }
    }

    private func openFolders() {
        app.buttons["sample_tab_folders"].tap()
    }

    private func homeField() -> XCUIElement { app.descendants(matching: .any)["home_search_field"] }
    private func foldersField() -> XCUIElement { app.descendants(matching: .any)["folders_search_field"] }

    private func rows() -> XCUIElementQuery { app.buttons.matching(identifier: "folders_tree_row") }

    private func assertRowHeight(_ element: XCUIElement, file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertEqual(element.frame.height, 37, accuracy: Self.tolerance, "row height", file: file, line: line)
    }

    // state:home-search-idle
    func testHomeIdleShowsTheFieldWithoutAClearButton() throws {
        try launch()

        XCTAssertTrue(homeField().waitForExistence(timeout: 20))
        XCTAssertEqual(homeField().label, "Search your notes...")
        XCTAssertFalse(app.descendants(matching: .any)["home_search_clear"].exists)
        XCTAssertTrue(app.descendants(matching: .any)["home_folder_card"].firstMatch.waitForExistence(timeout: 10))
    }

    // state:home-search-typing
    func testHomeTypingShowsTheFocusedFieldWithTheQueryAndTheClearButton() throws {
        try launch()
        XCTAssertTrue(homeField().waitForExistence(timeout: 20))

        homeField().tap()
        homeField().typeText("pla")

        XCTAssertEqual(homeField().value as? String, "pla")
        XCTAssertTrue(app.descendants(matching: .any)["home_search_clear"].exists)
        XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 10))
    }

    // state:home-search-results
    func testHomeResultsShowTheFieldWithTheQueryUnfocused() throws {
        try launch()
        XCTAssertTrue(homeField().waitForExistence(timeout: 20))

        homeField().tap()
        homeField().typeText("plan")
        // Wait for the whole query in the field before the search key: the value is read only after it has settled.
        let typed = XCTNSPredicateExpectation(
            predicate: NSPredicate(format: "value == %@", "plan"),
            object: homeField()
        )
        XCTAssertEqual(XCTWaiter().wait(for: [typed], timeout: 10), .completed, "the field did not hold the full query")
        homeField().typeText("\n")

        XCTAssertTrue(app.keyboards.firstMatch.waitForNonExistence(timeout: 10))
        XCTAssertEqual(homeField().value as? String, "plan")
        XCTAssertTrue(app.descendants(matching: .any)["home_search_clear"].exists)
        XCTAssertFalse(app.descendants(matching: .any)["home_search_empty"].exists)
    }

    // state:home-search-no-matches
    func testHomeNoMatchesShowsTheSearchEmptyMessage() throws {
        try launch()
        XCTAssertTrue(homeField().waitForExistence(timeout: 20))

        homeField().tap()
        homeField().typeText("zzqx")

        let message = app.descendants(matching: .any)["home_search_empty"]
        XCTAssertTrue(message.waitForExistence(timeout: 10))
        XCTAssertEqual(message.label, "No notes match your search.")
        XCTAssertEqual(homeField().value as? String, "zzqx")
    }

    // state:home-search-loading
    func testHomeLoadingShowsTheProgressWithTheQueryKept() throws {
        try launch(holdHome: true)
        XCTAssertTrue(app.descendants(matching: .any)["notes_load_progress"].waitForExistence(timeout: 15))

        homeField().tap()
        homeField().typeText("plan")

        XCTAssertEqual(homeField().value as? String, "plan")
        XCTAssertTrue(app.descendants(matching: .any)["home_search_clear"].exists)
        fixture.releaseHeldResponses()
    }

    // state:home-search-failed
    func testHomeFailureShowsOneErrorWithOneRetryAndKeepsTheQuery() throws {
        try launch(homeStatus: 500)
        XCTAssertTrue(app.buttons["home_retry"].waitForExistence(timeout: 15))

        homeField().tap()
        homeField().typeText("plan")

        XCTAssertEqual(app.buttons.matching(identifier: "home_retry").count, 1)
        XCTAssertEqual(homeField().value as? String, "plan")
    }

    // state:folders-search-idle
    // intent#SC-004
    func testFoldersIdleShowsTheFieldAndTheTreeWithoutAClearButton() throws {
        try launch()
        openFolders()

        XCTAssertTrue(foldersField().waitForExistence(timeout: 20))
        XCTAssertFalse(app.descendants(matching: .any)["folders_search_clear"].exists)
        XCTAssertTrue(
            rows().matching(NSPredicate(format: "label == %@", "Work")).firstMatch.waitForExistence(timeout: 10)
        )
        XCTAssertFalse(app.descendants(matching: .any)["folders_search_results"].exists)
    }

    // folders-tab#AC-050
    // state:folders-search-results
    func testResultRowsShowTheTreeIconAndNameWithoutAnExcerptAndTheUntitledLabel() throws {
        // Fixture: sharedContracts/test-scenarios/search-items.json, apiMocks[1] (includeDeleted=true).
        try launch()
        openFolders()
        XCTAssertTrue(foldersField().waitForExistence(timeout: 20))

        foldersField().tap()
        foldersField().typeText("plan\n")

        XCTAssertTrue(app.descendants(matching: .any)["folders_search_results"].waitForExistence(timeout: 10))
        XCTAssertEqual(foldersField().value as? String, "plan")
        XCTAssertTrue(app.descendants(matching: .any)["folders_search_clear"].exists)
        let untitled = rows().matching(NSPredicate(format: "label == %@", "Untitled note")).firstMatch
        XCTAssertTrue(untitled.waitForExistence(timeout: 10))
        XCTAssertEqual(untitled.staticTexts.allElementsBoundByIndex.map(\.label), ["Untitled note"])
        let day = rows().matching(NSPredicate(format: "label == %@", "Day 1 plan")).firstMatch
        XCTAssertEqual(day.staticTexts.allElementsBoundByIndex.map(\.label), ["Day 1 plan"])
        assertRowHeight(day)
    }

    // folders-tab#AC-054
    // state:folders-search-no-matches
    func testFoldersNoMatchesShowsTheEmptyMessageAndNoRows() throws {
        try launch()
        openFolders()
        XCTAssertTrue(foldersField().waitForExistence(timeout: 20))

        foldersField().tap()
        foldersField().typeText("zebra")

        XCTAssertTrue(app.descendants(matching: .any)["folders_search_empty"].waitForExistence(timeout: 10))
        XCTAssertEqual(rows().count, 0)
        XCTAssertEqual(foldersField().value as? String, "zebra")
    }

    // folders-tab#AC-054
    // state:folders-search-loading
    func testFoldersLoadingShowsTheProgressInTheResultsAreaWhileItemsLoad() throws {
        try launch(holdFolders: true)
        openFolders()
        XCTAssertTrue(foldersField().waitForExistence(timeout: 15))

        foldersField().tap()
        foldersField().typeText("plan")
        XCTAssertTrue(app.descendants(matching: .any)["folders_search_progress"].waitForExistence(timeout: 15))

        XCTAssertEqual(foldersField().value as? String, "plan")
        XCTAssertTrue(app.descendants(matching: .any)["folders_search_clear"].exists)
        fixture.releaseHeldResponses()
    }

    // state:folders-search-failed
    func testFoldersFailureShowsOneErrorWithOneRetryAndKeepsTheQuery() throws {
        try launch(folderStatus: 500)
        openFolders()
        XCTAssertTrue(app.descendants(matching: .any)["folders_collections_error"].waitForExistence(timeout: 15))

        foldersField().tap()
        foldersField().typeText("plan")

        XCTAssertEqual(app.buttons.matching(identifier: "folders_collections_retry").count, 1)
        XCTAssertEqual(foldersField().value as? String, "plan")
    }
}
