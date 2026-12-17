import XCTest

/// folders-search (TC-US-2-20, folders-tab#AC-059): rename, favorite and archive from the search results against the
/// shared search-items.json, as Android's FoldersSearchJourneyTest does. The query stays and the results show the
/// current items. The fixture helpers live in FoldersSearchJourneyTestCase.swift.
final class FoldersSearchActionJourneyTests: FoldersSearchJourneyTestCase {
    /// The shared items with the roadmap renamed to "Quarterly roadmap 2".
    private static func renamedItems(from scenario: SharedScenario) throws -> [[String: Any]] {
        try items(from: scenario, roadmap: { item in
            var copy = item
            copy["name"] = "Quarterly roadmap 2"
            return copy
        })
    }

    /// The shared items with the roadmap marked as a favorite.
    private static func favoriteItems(from scenario: SharedScenario) throws -> [[String: Any]] {
        try items(from: scenario, roadmap: { item in
            var copy = item
            copy["isFavorite"] = true
            return copy
        })
    }

    /// The roadmap entry of an items list.
    private static func roadmap(in list: [[String: Any]]) throws -> [String: Any] {
        try XCTUnwrap(list.first { $0["id"] as? String == "roadmap" })
    }

    /// Types at the end of the sheet field's current text.
    private func appendToSheetField(_ text: String) {
        let field = app.descendants(matching: .any)["sheet_rename_field"]
        XCTAssertTrue(field.waitForExistence(timeout: 5), "the rename field did not appear")
        field.coordinate(withNormalizedOffset: CGVector(dx: 0.9, dy: 0.5)).tap()
        field.typeText(text)
    }

    /// The requests the fixture received, for failure messages.
    private func receiptsSummary() -> String {
        fixture.receipts.map { "\($0.method) \($0.path) \($0.query ?? "-") step \($0.step)" }.joined(separator: "; ")
    }

    /// The single request of `method` and `path` the fixture received, decoded.
    private func body(of method: String, _ path: String) throws -> [String: Any] {
        let sent = fixture.receipts.filter { $0.method == method && $0.path == path }
        XCTAssertEqual(sent.count, 1, "\(method) \(path) was not sent exactly once")
        let data = try XCTUnwrap(sent.first?.body)
        return try XCTUnwrap(JSONSerialization.jsonObject(with: Data(data.utf8)) as? [String: Any])
    }

    // folders-tab#AC-059
    /// Rename from a result: one rename request with the new name; the row shows it and the query stays.
    func testRenameFromTheResultsKeepsTheQueryAndShowsTheNewName() throws {
        let search = try SharedScenario.load("search-items.json")
        let renamed = try Self.renamedItems(from: search)
        try openFoldersSearch(
            scenario: search,
            reloaded: renamed,
            routes: [try Self.mergedRoute("PATCH", "/v1/items/roadmap/rename", item: try Self.roadmap(in: renamed))],
            openLoads: 1
        )
        searchField().tap()
        searchField().typeText("plan")
        XCTAssertTrue(row("Quarterly roadmap").waitForExistence(timeout: 10))

        // Act: rename the roadmap from its results row; the sheet closes once the rename merges.
        dismissKeyboardIfShown()
        revealMore("Quarterly roadmap").tap()
        XCTAssertTrue(app.descendants(matching: .any)["item_actions_sheet"].waitForExistence(timeout: 10))
        app.buttons["item_action_rename"].tap()
        appendToSheetField(" 2")
        app.buttons["sheet_save"].tap()
        XCTAssertTrue(app.descendants(matching: .any)["item_actions_sheet"].waitForNonExistence(timeout: 10))

        // Return boundary: the query stays, the row shows the new name, and one rename was sent.
        XCTAssertTrue(
            row("Quarterly roadmap 2").waitForExistence(timeout: 10),
            "the renamed row did not appear; receipts: \(receiptsSummary())"
        )
        XCTAssertEqual(searchField().value as? String, "plan")
        XCTAssertEqual(try body(of: "PATCH", "/v1/items/roadmap/rename")["name"] as? String, "Quarterly roadmap 2")
    }

    // folders-tab#AC-059
    /// Favorite from a result: one favorite request with the opposite state; the sheet closes, the row stays listed
    /// and the query stays. The results row does not show a favorite marker, so the check is request-level for that.
    func testFavoriteFromTheResultsSendsTheStateAndKeepsTheQuery() throws {
        let search = try SharedScenario.load("search-items.json")
        let favorite = try Self.favoriteItems(from: search)
        try openFoldersSearch(
            scenario: search,
            reloaded: favorite,
            routes: [try Self.mergedRoute("PATCH", "/v1/items/roadmap/favorite", item: try Self.roadmap(in: favorite))],
            openLoads: 1
        )
        searchField().tap()
        searchField().typeText("plan")
        XCTAssertTrue(row("Quarterly roadmap").waitForExistence(timeout: 10))

        dismissKeyboardIfShown()
        revealMore("Quarterly roadmap").tap()
        XCTAssertTrue(app.descendants(matching: .any)["item_actions_sheet"].waitForExistence(timeout: 10))
        app.buttons["item_action_favorite"].tap()
        XCTAssertTrue(app.descendants(matching: .any)["item_actions_sheet"].waitForNonExistence(timeout: 10))

        XCTAssertEqual(searchField().value as? String, "plan")
        XCTAssertTrue(row("Quarterly roadmap").waitForExistence(timeout: 10), "the favorited row left the results")
        let sent = try body(of: "PATCH", "/v1/items/roadmap/favorite")
        XCTAssertEqual(sent["isFavorite"] as? Bool, true)
    }

    // folders-tab#AC-059
    /// Archive from a result: one archive request; the sheet closes, the row leaves the results and the query stays.
    func testArchiveFromTheResultsRemovesTheRowAndKeepsTheQuery() throws {
        let search = try SharedScenario.load("search-items.json")
        try openFoldersSearch(
            scenario: search,
            reloaded: try Self.items(from: search, roadmap: { _ in nil }),
            routes: [try Self.mergedRoute("DELETE", "/v1/items/roadmap", item: NSNull())],
            openLoads: 1
        )
        searchField().tap()
        searchField().typeText("plan")
        XCTAssertTrue(row("Quarterly roadmap").waitForExistence(timeout: 10))

        dismissKeyboardIfShown()
        revealMore("Quarterly roadmap").tap()
        XCTAssertTrue(app.descendants(matching: .any)["item_actions_sheet"].waitForExistence(timeout: 10))
        app.buttons["item_action_archive"].tap()
        XCTAssertTrue(app.descendants(matching: .any)["item_actions_sheet"].waitForNonExistence(timeout: 10))

        // Return boundary: the query stays, the archived row is gone, and one archive was sent.
        XCTAssertTrue(
            row("Quarterly roadmap").waitForNonExistence(timeout: 10),
            "the archived row is still listed; receipts: \(receiptsSummary())"
        )
        XCTAssertEqual(searchField().value as? String, "plan")
        XCTAssertEqual(fixture.receipts.filter { $0.method == "DELETE" }.count, 1, "archive was not sent exactly once")
        XCTAssertEqual(fixture.receipts.first { $0.method == "DELETE" }?.path, "/v1/items/roadmap")
    }
}
