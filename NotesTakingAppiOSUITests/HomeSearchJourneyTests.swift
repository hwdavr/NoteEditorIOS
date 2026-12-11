import XCTest

final class HomeSearchJourneyTests: UITestHTTPTestCase {
    // home-tab AC-036: typing narrows the Home notes at once, on the shipped app and the Notes fixture.
    // home-tab#AC-036
    func testHomeSearchTypingNarrowsTheNotesAsTheUserTypes() throws {
        let scenario = try SharedScenario.load("notes-authenticated-titles.json")
        let grants = try SharedScenario.load("auth0-token-grants.json")
        try launchCase("titlesLoaded", scenario: scenario, grants: grants)
        expectTitles(["Groceries", "Untitled note", "Untitled note"])

        searchField().tap()
        searchField().typeText("eggs")

        expectTitles(["Groceries"])
    }

    // home-tab AC-006: a query that matches no note shows the search empty message.
    // home-tab#AC-006
    func testHomeSearchWithNoMatchShowsTheSearchEmptyMessage() throws {
        let scenario = try SharedScenario.load("notes-authenticated-titles.json")
        let grants = try SharedScenario.load("auth0-token-grants.json")
        try launchCase("titlesLoaded", scenario: scenario, grants: grants)

        searchField().tap()
        searchField().typeText("zzqx")

        let message = app.descendants(matching: .any)["home_search_empty"]
        XCTAssertTrue(message.waitForExistence(timeout: 10), "no search empty message for a query with no match")
        XCTAssertEqual(message.label, "No notes match your search.")
    }

    // home-tab AC-039: the field accepts a query while the first titles request is still pending.
    // home-tab#AC-039
    func testHomeSearchAcceptsAQueryWhileTheListLoads() throws {
        let scenario = try SharedScenario.load("notes-authenticated-titles.json")
        let grants = try SharedScenario.load("auth0-token-grants.json")
        try launchCase("loadingPending", scenario: scenario, grants: grants)
        XCTAssertTrue(
            app.descendants(matching: .any)["notes_load_progress"].waitForExistence(timeout: 15),
            "Home does not show the loading state while titles are pending"
        )

        searchField().tap()
        searchField().typeText("groceries")
        fixture.releaseHeldResponses()

        expectTitles(["Groceries"])
        XCTAssertEqual(searchField().value as? String, "groceries")
    }

    /// Supplemental (home-tab SC-001): clearing the query restores the whole selected list.
    func testHomeSearchClearRestoresTheWholeList() throws {
        let scenario = try SharedScenario.load("notes-authenticated-titles.json")
        let grants = try SharedScenario.load("auth0-token-grants.json")
        try launchCase("titlesLoaded", scenario: scenario, grants: grants)

        searchField().tap()
        searchField().typeText("eggs")
        expectTitles(["Groceries"])
        app.descendants(matching: .any)["home_search_clear"].tap()

        expectTitles(["Groceries", "Untitled note", "Untitled note"])
    }

    // keyboard-open:home_search_field
    func testHomeSearchFocusOpensTheKeyboardAboveTheFieldAndHidesTheTabBarAndAddButton() throws {
        try launchHomeWithTitles()
        expectTitles(["Groceries", "Untitled note", "Untitled note"])

        searchField().tap()

        let keyboard = try softwareKeyboard()
        let tabBar = app.descendants(matching: .any)["sample_tab_home"]
        if !tabBar.waitForNonExistence(timeout: 5) {
            let snapshot = XCTAttachment(string: app.debugDescription)
            snapshot.name = "keyboard-open-accessibility-tree"
            snapshot.lifetime = .keepAlways
            add(snapshot)
            XCTFail("the tab bar stays shown while the keyboard is open")
        }
        XCTAssertTrue(
            app.descendants(matching: .any)["home_floating_add"].waitForNonExistence(timeout: 5),
            "the add button stays shown while the keyboard is open"
        )
        XCTAssertTrue(
            searchField().frame.maxY <= keyboard.frame.minY,
            "the search field ends below the keyboard top"
        )
    }

    // keyboard-dismiss:home_search_field
    func testHomeSearchSearchKeyDismissesTheKeyboardRestoresTheTabBarAndKeepsTheQuery() throws {
        try launchHomeWithTitles()
        expectTitles(["Groceries", "Untitled note", "Untitled note"])

        searchField().tap()
        let keyboard = try softwareKeyboard()
        searchField().typeText("eggs")
        searchField().typeText("\n")

        XCTAssertTrue(
            keyboard.waitForNonExistence(timeout: 10),
            "the search key did not dismiss the keyboard"
        )
        XCTAssertTrue(
            app.descendants(matching: .any)["sample_tab_home"].waitForExistence(timeout: 5),
            "the tab bar is not restored after the keyboard closes"
        )
        XCTAssertEqual(searchField().value as? String, "eggs")
        expectTitles(["Groceries"])
    }

    private func searchField() -> XCUIElement {
        app.descendants(matching: .any)["home_search_field"]
    }

    /// Launches the shipped app signed in on the `titlesLoaded` Notes fixture (the setup `launchCase` performs) and
    /// waits for the Home tab. The launch is in this file so the IME boundary is checked against the shipped app.
    private func launchHomeWithTitles() throws {
        let scenario = try SharedScenario.load("notes-authenticated-titles.json")
        let grants = try SharedScenario.load("auth0-token-grants.json")
        let entry = try scenario.caseNamed("titlesLoaded")
        let session = try XCTUnwrap(entry["session"] as? String)
        let subject = try NotesFixture.subject(ofSession: session)
        _ = try grants.caseNamed(session)
        fixture.registerNotesSteps(try NotesFixture.steps("titlesLoaded", holdFirst: false), scenario: "titlesLoaded")
        let arguments = [LoopbackFixtureServer.scenarioArgument, "titlesLoaded"]
        fixture.configure(for: arguments)
        let renewal = try NotesFixture.renewalArguments(key: entry["renewal"] as? String, subject: subject)
        app.launchArguments += try UITestAuth.seededSession(session) + arguments + renewal
        app.launch()
        XCTAssertTrue(app.buttons["sample_tab_home"].waitForExistence(timeout: 15), "the signed-in tabs did not open")
    }

    /// The keyboard boundary claim needs the software keyboard on screen. With Simulator's hardware keyboard connected
    /// no software keyboard is drawn, so the test fails instead of passing on a keyboard that is off screen.
    private func softwareKeyboard() throws -> XCUIElement {
        let keyboard = app.keyboards.firstMatch
        XCTAssertTrue(keyboard.waitForExistence(timeout: 10), "the keyboard did not open")
        XCTAssertLessThan(
            keyboard.frame.minY,
            app.frame.maxY,
            "the software keyboard is not on screen: turn off Simulator I/O > Keyboard > Connect Hardware Keyboard"
        )
        return keyboard
    }
}
