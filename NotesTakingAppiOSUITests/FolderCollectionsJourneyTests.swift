import XCTest

/// Folders → collection → back, against the loopback fixture serving `folder-collections-items.json`: Home takes the
/// first request (active items) and every opening of the Folders tab takes one `includeDeleted=true` request.
final class FolderCollectionsJourneyTests: UITestHTTPTestCase {
    private static let scenarioName = "folder-collections"

    /// AC-013 / AC-018: the tiles count the account's items and each opens the same items.
    func testOpenEachCollection() throws {
        try openFolders()

        XCTAssertTrue(tile("all_notes").label.contains("2 notes"), tile("all_notes").label)
        XCTAssertTrue(tile("favorites").label.contains("2 items"), tile("favorites").label)
        XCTAssertTrue(tile("archive").label.contains("2 items"), tile("archive").label)

        tile("all_notes").tap()
        XCTAssertEqual(app.staticTexts["collection_title"].label, "All Notes")
        XCTAssertEqual(noteCards.count, 2)
        XCTAssertEqual(folderRows.count, 0)
        XCTAssertTrue(card(containing: "Day 1: arrive and check in.").exists)
        XCTAssertTrue(card(containing: "Untitled note").exists)
        app.buttons["collection_back"].tap()

        tile("favorites").tap()
        XCTAssertEqual(noteCards.count, 1)
        XCTAssertEqual(folderRows.count, 1)
        XCTAssertEqual(folderRows.firstMatch.label, "Travel Plans")
        app.buttons["collection_back"].tap()

        tile("archive").tap()
        XCTAssertTrue(card(containing: "Draft ideas").exists)
        XCTAssertEqual(folderRows.firstMatch.label, "Old Projects")

        let includeDeleted = fixture.receipts.filter { $0.query == "includeDeleted=true" }
        XCTAssertEqual(includeDeleted.count, 1, "one request feeds the counts and every list")
    }

    /// AC-019: a collection with nothing in it says so.
    func testEmptyCollection() throws {
        try openFolders(withoutFavorites: true)

        XCTAssertTrue(tile("favorites").label.contains("0 items"), tile("favorites").label)
        tile("favorites").tap()

        XCTAssertTrue(app.staticTexts["collection_empty"].waitForExistence(timeout: 10))
        XCTAssertEqual(app.staticTexts["collection_empty"].label, "No items yet")
    }

    /// AC-020 / AC-016: back returns to the tiles by button and edge swipe; leaving the tab reloads on the tiles.
    func testBackReturnsToTiles() throws {
        try openFolders()

        tile("archive").tap()
        app.buttons["collection_back"].tap()
        XCTAssertTrue(tile("archive").waitForExistence(timeout: 10))

        tile("archive").tap()
        let edge = app.coordinate(withNormalizedOffset: CGVector(dx: 0.01, dy: 0.5))
        edge.press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.8, dy: 0.5)))
        XCTAssertTrue(tile("archive").waitForExistence(timeout: 10), "the edge swipe did not go back")

        tile("archive").tap()
        app.buttons["sample_tab_home"].tap()
        app.buttons["sample_tab_folders"].tap()
        XCTAssertTrue(waitForCounts(), "the tab did not reload its counts")
        XCTAssertFalse(app.staticTexts["collection_title"].exists)
        XCTAssertEqual(fixture.receipts.filter { $0.query == "includeDeleted=true" }.count, 2)
    }

    /// AC-021: tapping a row does nothing.
    func testRowsAreReadOnly() throws {
        try openFolders()
        tile("favorites").tap()
        let requests = fixture.receipts.count

        noteCards.firstMatch.tap()
        folderRows.firstMatch.tap()

        XCTAssertEqual(app.staticTexts["collection_title"].label, "Favorites")
        XCTAssertEqual(noteCards.count, 1)
        XCTAssertEqual(folderRows.count, 1)
        XCTAssertEqual(fixture.receipts.count, requests)
    }

    // MARK: Structure — expected values come from design/*.layout.json (UI-1 to UI-7)

    func testReadyTilesMatchTheDesign() throws {
        try openFolders()
        assertTiles()
    }

    func testLoadingTilesAreDisabledWithProgress() throws {
        try openFolders(collections: .held)

        assertTiles()
        XCTAssertFalse(tile("all_notes").isEnabled)
        XCTAssertTrue(app.descendants(matching: .any)["folders_collections_progress"].firstMatch.exists)
    }

    func testFailedShowsTheMessageAndRetryUnderTheTiles() throws {
        try openFolders(collections: .failing)

        assertTiles()
        XCTAssertFalse(tile("all_notes").isEnabled)
        let message = app.staticTexts["folders_collections_error"].frame
        XCTAssertEqual(message.minX, 15, accuracy: 4)
        XCTAssertEqual(message.minY, 265, accuracy: 4)
        XCTAssertTrue(app.buttons["folders_collections_retry"].isHittable)
    }

    func testAllNotesRowsMatchTheDesign() throws {
        try openFolders()
        tile("all_notes").tap()
        assertListGeometry()
    }

    func testListRowsMatchTheDesign() throws {
        try openFolders()
        tile("favorites").tap()
        assertListGeometry()
    }

    func testArchiveRowsMatchTheDesign() throws {
        try openFolders()
        tile("archive").tap()
        assertListGeometry()
    }

    func testEmptyMessageIsCentred() throws {
        try openFolders(withoutFavorites: true)
        tile("favorites").tap()

        let message = app.staticTexts["collection_empty"].frame
        XCTAssertEqual(message.midX, 195, accuracy: 4)
        XCTAssertEqual(message.minY, 377, accuracy: 4)
    }

    // MARK: Helpers

    private enum CollectionsAnswer {
        case loaded
        case held
        case failing
    }

    private func assertTiles() {
        XCTAssertEqual(app.frame.width, 390, accuracy: 0.1, "Review requires the 390 x 844 pt viewport")
        for (name, left) in [("all_notes", 15.0), ("favorites", 134.0), ("archive", 253.0)] {
            let frame = tile(name).frame
            XCTAssertEqual(frame.minX, left, accuracy: 4, name)
            XCTAssertEqual(frame.minY, 155, accuracy: 4, name)
            XCTAssertEqual(frame.width, 112, accuracy: 5.6, name)
            XCTAssertEqual(frame.height, 98, accuracy: 4.9, name)
        }
    }

    private var noteCards: XCUIElementQuery {
        app.descendants(matching: .any).matching(identifier: "collection_note_card")
    }

    private var folderRows: XCUIElementQuery {
        app.descendants(matching: .any).matching(identifier: "collection_folder_row")
    }

    /// The list screen's geometry from the approved frames: title at 48 pt, rows from 113 pt, 8 pt apart.
    private func assertListGeometry() {
        let title = app.staticTexts["collection_title"].frame
        XCTAssertEqual(title.minX, 48, accuracy: 4)
        XCTAssertEqual(title.midY, 84, accuracy: 4)
        let folders = folderRows.allElementsBoundByIndex.map(\.frame)
        let notes = noteCards.allElementsBoundByIndex.map(\.frame)
        let rows = (folders + notes).sorted { $0.minY < $1.minY }
        XCTAssertFalse(rows.isEmpty)
        XCTAssertEqual(rows[0].minY, 113, accuracy: 4)
        for row in rows {
            XCTAssertEqual(row.minX, 15, accuracy: 4)
            XCTAssertEqual(row.width, 350, accuracy: 17.5)
        }
        for (previous, next) in zip(rows, rows.dropFirst()) {
            XCTAssertEqual(next.minY, previous.maxY + 8, accuracy: 4)
        }
        for folder in folders { XCTAssertEqual(folder.height, 48, accuracy: 4) }
        // A card with a preview is the designed 84 pt; one without (an untitled, empty note) is title-only.
        for note in notes {
            XCTAssertTrue(abs(note.height - 84) <= 4.2 || abs(note.height - 49) <= 4, "note card height \(note.height)")
        }
    }

    private func card(containing text: String) -> XCUIElement {
        noteCards.matching(NSPredicate(format: "label CONTAINS %@", text)).firstMatch
    }

    private func tile(_ name: String) -> XCUIElement {
        app.buttons["folders_collection_\(name)"]
    }

    private func waitForCounts() -> Bool {
        guard tile("all_notes").waitForExistence(timeout: 10) else { return false }
        let loaded = XCTNSPredicateExpectation(
            predicate: NSPredicate(format: "isEnabled == true"),
            object: tile("all_notes")
        )
        return XCTWaiter.wait(for: [loaded], timeout: 20) == .completed
    }

    private func openFolders(
        withoutFavorites: Bool = false,
        collections answer: CollectionsAnswer = .loaded
    ) throws {
        let scenario = try SharedScenario.load("folder-collections-items.json")
        guard let mocks = scenario.json["apiMocks"] as? [[String: Any]], mocks.count == 2,
              var all = mocks[0]["response"] as? [[String: Any]],
              let active = mocks[1]["response"] as? [[String: Any]] else {
            throw SharedScenarioError.malformed("folder-collections-items.json")
        }
        if withoutFavorites {
            all = all.map { $0.merging(["isFavorite": false]) { _, new in new } }
        }
        let home = try NotesFixture.homePreviewSteps(items: active)
        let loaded = try NotesFixture.homePreviewSteps(items: all, holdFirst: answer == .held)
        // With no step left the fixture answers 404, which is the failed load.
        let collections = answer == .failing ? [] : loaded + loaded + loaded
        fixture.registerNotesSteps(home + collections, scenario: Self.scenarioName)
        let arguments = [LoopbackFixtureServer.scenarioArgument, Self.scenarioName]
        fixture.configure(for: arguments)
        app.launchArguments += try UITestAuth.seededSession("authorizationCodeGrant") + arguments
        app.launch()
        XCTAssertTrue(
            app.staticTexts["Hong Kong Itinerary"].waitForExistence(timeout: 20),
            "Home did not load the fixture notes"
        )
        app.buttons["sample_tab_folders"].tap()
        switch answer {
        case .loaded: XCTAssertTrue(waitForCounts(), "the collection counts did not load")
        case .held: XCTAssertTrue(tile("all_notes").waitForExistence(timeout: 10))
        case .failing: XCTAssertTrue(app.buttons["folders_collections_retry"].waitForExistence(timeout: 20))
        }
    }
}
