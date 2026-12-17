import XCTest

// Shared More-sheet and item-mutation fixtures for the editor test classes: More, rename and Move to.

extension EditorJourneyTestCase {
    /// The More scenario name and the mutation rows of an eligible note.
    static let moreScenario = "editor-more"
    static let moreMutationIDs = ["editor_more_favorite", "editor_more_move", "editor_more_rename",
            "editor_more_archive"]

    var moreNoteID: String { "note-more-\(runTag)" }

    /// The eligible saved note `Groceries` (version 4), a favorite when `favorite` is set.
    func moreNote(favorite: Bool = false) throws -> [String: Any] {
        var item = try noteItem(
            id: moreNoteID, name: "Groceries",
            content: try paragraphDocument([("block-1", "Milk, eggs, bread")]), version: 4
        )
        item["isFavorite"] = favorite
        return item
    }

    /// A `200` answer to an item mutation (the `merged` body of note-editor-sync-save.json) on `method` `path`, or the
    /// failing `status`. `hold` withholds it until the test releases it.
    func itemMutationRoute(
        _ method: String, _ path: String, status: Int = 200, hold: Bool = false
    ) throws -> FixtureRoute {
        let scenario = try SharedScenario.load(NotesFixture.syncFile)
        let merged = try NotesFixture.syncRoute(from: scenario, outcome: "saved", id: moreNoteID)
        return FixtureRoute(
            method: method, path: path, status: status,
            body: status == 200 ? merged.body : Data("{}".utf8), headers: merged.headers, hold: hold
        )
    }

    /// Launches on Home with the saved notes in `items` (the eligible `Groceries` note when nil). Every editor open
    /// consumes list steps, so the list is scripted several times unless `listSteps` gives the exact order. The
    /// Favorite change answers `merged` (200) or the failing 500, withheld when `hold` is set; `extraRoutes` answer the
    /// other item mutations of the scenario.
    func launchMoreHome(
        homePreview: SharedScenario,
        syncSave: SharedScenario,
        failing: Bool = false,
        hold: Bool = false,
        items: [[String: Any]]? = nil,
        listSteps: [NotesStep]? = nil,
        extraRoutes: [FixtureRoute] = []
    ) throws {
        let list: [[String: Any]]
        if let items {
            list = items
        } else {
            list = [try moreNote()]
        }
        let steps = try NotesFixture.homePreviewSteps(scenario: homePreview, items: list)
        fixture.registerNotesSteps(
            listSteps ?? Array(repeating: steps, count: 6).flatMap { $0 }, scenario: Self.moreScenario
        )
        let merged = try NotesFixture.syncRoute(from: syncSave, outcome: "saved", id: moreNoteID)
        let favorite = FixtureRoute(
            method: "PATCH", path: "/v1/items/\(moreNoteID)/favorite", status: failing ? 500 : 200,
            body: failing ? Data("{}".utf8) : merged.body, headers: merged.headers, hold: hold
        )
        fixture.register([favorite] + extraRoutes, scenario: Self.moreScenario)
        let arguments = [LoopbackFixtureServer.scenarioArgument, Self.moreScenario]
        fixture.configure(for: arguments)
        app.terminate()
        app.launchArguments = ["-UITesting", "-UITestAPIBaseURL", fixture.baseURL.absoluteString]
            + (try seededSession("authorizationCodeGrant")) + arguments
        app.launch()
        XCTAssertTrue(app.buttons["home_floating_add"].waitForExistence(timeout: 20), "Home did not open")
    }

    /// Polls until the element exists and is disabled, or the timeout passed.
    func waitUntilDisabled(_ element: XCUIElement, timeout: TimeInterval = 10) -> Bool {
        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline {
            if element.exists && !element.isEnabled { return true }
            Thread.sleep(forTimeInterval: 0.2)
        }
        return element.exists && !element.isEnabled
    }

    /// Opens the eligible note named `name` and its More sheet; returns the sheet element.
    func openMoreOfEligibleNote(named name: String = "Groceries") -> XCUIElement {
        openHomeNote(containing: name)
        XCTAssertTrue(app.textViews["editor_body"].waitForExistence(timeout: 15),
                "The production editor body did not appear")
        app.buttons["editor_more"].tap()
        let sheet = app.descendants(matching: .any)["editor_more_sheet"]
        XCTAssertTrue(sheet.waitForExistence(timeout: 10), "More did not open its action sheet")
        return sheet
    }
}
