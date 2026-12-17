import XCTest

/// Shared base for the folders-search journey classes: opens the Folders tab on the search field against a
/// loopback fixture and provides the result-row, sheet, and keyboard helpers. It declares no test methods, so each
/// journey file is its own XCTestCase class.
class FoldersSearchJourneyTestCase: UITestHTTPTestCase {
    private static let scenarioName = "folders-search"

    /// The `includeDeleted=true` items of `scenario` (`search-items.json`, apiMocks[1]); `moved` puts the roadmap under
    /// Travel Plans, as the reload after a move answers it.
    static func items(from scenario: SharedScenario, moved: Bool = false) throws -> [[String: Any]] {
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

    /// The items of `scenario` with each roadmap entry passed through `change`; a nil result removes it (archived).
    static func items(
        from scenario: SharedScenario,
        roadmap change: @escaping ([String: Any]) -> [String: Any]?
    ) throws -> [[String: Any]] {
        try items(from: scenario).compactMap { item in
            item["id"] as? String == "roadmap" ? change(item) : item
        }
    }

    /// The roadmap as the move merges it: under Travel Plans.
    static func movedRoadmap(from scenario: SharedScenario) throws -> [String: Any] {
        try XCTUnwrap(items(from: scenario, moved: true).first { $0["id"] as? String == "roadmap" })
    }

    static func mergedRoute(_ method: String, _ path: String, item: Any) throws -> FixtureRoute {
        let merged: [String: Any] = ["status": "merged", "item": item]
        return FixtureRoute(method: method, path: path, body: try JSONSerialization.data(withJSONObject: merged))
    }

    /// Launches the shipped app signed in, opens the Folders tab and waits for the search field. The opening loads
    /// answer the shared items; every load after a change answers `reloaded` (the shared items by default), and the
    /// change itself answers `routes`.
    /// `openLoads` is the number of unmoved Folders loads before the change: 2 when the tab takes one more load on
    /// opening (the move journey), 1 when the change follows the opening directly.
    func openFoldersSearch(
        scenario: SharedScenario,
        reloaded: [[String: Any]]? = nil,
        routes: [FixtureRoute] = [],
        openLoads: Int = 2
    ) throws {
        let home = try NotesFixture.homePreviewSteps(items: [])
        let opened = try NotesFixture.homePreviewSteps(items: Self.items(from: scenario))
        let after = try NotesFixture.homePreviewSteps(items: reloaded ?? Self.items(from: scenario))
        let openings = Array(repeating: opened, count: openLoads).flatMap { $0 }
        // Home, the openings, then the loads after the change (the merge reloads the results, and the tab may load
        // once more).
        fixture.registerNotesSteps(home + openings + after + after + after, scenario: Self.scenarioName)
        fixture.register(routes, scenario: Self.scenarioName)
        let arguments = [LoopbackFixtureServer.scenarioArgument, Self.scenarioName]
        fixture.configure(for: arguments)
        app.launchArguments += try seededSession("authorizationCodeGrant") + arguments
        app.launch()
        XCTAssertTrue(app.buttons["sample_tab_folders"].waitForExistence(timeout: 20))
        app.buttons["sample_tab_folders"].tap()
        XCTAssertTrue(searchField().waitForExistence(timeout: 20), "the Folders search field did not appear")
    }

    func searchField() -> XCUIElement {
        app.descendants(matching: .any)["folders_search_field"]
    }

    func row(_ name: String) -> XCUIElement {
        app.buttons.matching(identifier: "folders_tree_row").matching(NSPredicate(format: "label == %@", name))
            .firstMatch
    }

    /// The more button drawn on the same line as the row: rows sit 37 pt apart, so the nearest button by centre line
    /// is the row's own button.
    func moreButton(for name: String) -> XCUIElement {
        let target = row(name).frame
        let buttons = app.buttons.matching(identifier: "folders_tree_more").allElementsBoundByIndex
        return buttons.min { abs($0.frame.midY - target.midY) < abs($1.frame.midY - target.midY) }
            ?? app.buttons.element
    }

    /// Scrolls the results until the row's more button is hittable above the tab bar, then returns it.
    func revealMore(_ name: String) -> XCUIElement {
        let list = app.descendants(matching: .any)["folders_search_results"]
        let limit = app.windows.firstMatch.frame.height * 0.8
        for _ in 0..<10 where !(moreButton(for: name).isHittable && moreButton(for: name).frame.maxY < limit) {
            list.swipeUp()
        }
        return moreButton(for: name)
    }

    /// The scrim above the sheet dismisses it (as the tree journeys do); swipe-down does not.
    func dismissSheet() {
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.12)).tap()
        XCTAssertTrue(app.descendants(matching: .any)["item_actions_sheet"].waitForNonExistence(timeout: 10))
    }

    /// Dismisses the search keyboard with its search key when it still has focus; the query stays.
    func dismissKeyboardIfShown() {
        if app.keyboards.firstMatch.exists { searchField().typeText("\n") }
    }
}
