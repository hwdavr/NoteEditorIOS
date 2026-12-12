import XCTest

extension AuthenticatedHomeJourneyTests {
    /// fix-home-folder-filter (home-tab FR-002 / AC-004): the Home folder strip leads with All Notes.
    func testHomeFolderFilterAllNotesCardLeadsRecentFolders() throws {
        try launchHomePreviewFixture()

        let allNotes = app.descendants(matching: .any)["home_all_notes_card"]
        XCTAssertTrue(allNotes.waitForExistence(timeout: 10), "Home has no All Notes folder card")
        let firstFolder = app.descendants(matching: .any).matching(identifier: "home_folder_card").firstMatch
        XCTAssertTrue(firstFolder.exists, "Home shows no folder cards")
        XCTAssertLessThan(allNotes.frame.minX, firstFolder.frame.minX, "All Notes is not the first folder card")
        XCTAssertTrue(allNotes.isSelected, "All Notes is not selected when Home opens")
        XCTAssertTrue(allNotes.staticTexts["2 notes"].exists, "All Notes does not show the total of 2 notes")
    }

    /// fix-home-folder-filter (home-tab FR-002 / AC-004): selecting a folder limits the Notes section to its notes.
    func testHomeFolderFilterSelectingAFolderFiltersTheNotesBelow() throws {
        try launchHomePreviewFixture()

        XCTAssertTrue(app.staticTexts["Direct"].waitForExistence(timeout: 20), "the Projects note is not displayed")
        app.staticTexts["Plans"].tap()
        XCTAssertTrue(app.staticTexts["Nested"].waitForExistence(timeout: 10), "the Plans folder note is not displayed")
        XCTAssertFalse(app.staticTexts["Direct"].exists, "selecting Plans still displays the Projects note Direct")
    }

    /// fix-home-folder-filter TC-03 (home-tab FR-002 / AC-004; AC-024): a parent folder lists its subfolder's notes.
    func testHomeFolderFilterParentIncludesSubfolderNotes() throws {
        try launchHomePreviewFixture()

        app.staticTexts["Projects"].tap()
        XCTAssertTrue(
            app.staticTexts["Direct"].waitForExistence(timeout: 10),
            "the Projects note Direct is not displayed"
        )
        XCTAssertTrue(app.staticTexts["Nested"].exists, "Projects hides its subfolder note Nested")
    }

    /// fix-home-folder-filter TC-04 (home-tab FR-002 / AC-004): All Notes restores every note after a folder filter.
    func testHomeFolderFilterReselectingAllNotesRestoresEveryNote() throws {
        try launchHomePreviewFixture()

        app.staticTexts["Plans"].tap()
        XCTAssertTrue(app.staticTexts["Nested"].waitForExistence(timeout: 10), "the Plans folder note is not displayed")
        app.descendants(matching: .any)["home_all_notes_card"].tap()
        XCTAssertTrue(app.staticTexts["Direct"].waitForExistence(timeout: 10), "All Notes does not restore Direct")
        XCTAssertTrue(app.staticTexts["Nested"].exists, "All Notes hides Nested")
        XCTAssertTrue(app.descendants(matching: .any)["home_all_notes_card"].isSelected, "All Notes is not selected")
    }

    /// Fix Plan Decision 5: tapping the selected folder keeps it selected and filtered.
    func testHomeFolderFilterTappingTheSelectedFolderKeepsItSelected() throws {
        try launchHomePreviewFixture()

        app.staticTexts["Plans"].tap()
        app.staticTexts["Plans"].tap()

        XCTAssertEqual(app.staticTexts["home_notes_heading"].label, "Notes in Plans")
        XCTAssertTrue(selectedFolderCard().exists, "the tapped folder is no longer selected")
        XCTAssertTrue(app.staticTexts["Nested"].exists, "the folder note is hidden")
        XCTAssertFalse(app.staticTexts["Direct"].exists, "the filter was lost")
    }

    /// Fix Plan Decisions 1 and 5: the All Notes card keeps the total while a folder is selected, and the selection
    /// survives a switch to Folders and back.
    func testHomeFolderFilterSelectedFolderSurvivesATabSwitch() throws {
        try launchHomePreviewFixture()
        let allNotes = app.descendants(matching: .any)["home_all_notes_card"]

        app.staticTexts["Plans"].tap()
        XCTAssertTrue(allNotes.staticTexts["2 notes"].exists, "All Notes lost its total while Plans is selected")
        app.buttons["sample_tab_folders"].tap()
        XCTAssertTrue(app.descendants(matching: .any)["folders_tree_add_root"].waitForExistence(timeout: 10))
        app.buttons["sample_tab_home"].tap()

        XCTAssertTrue(app.staticTexts["home_notes_heading"].waitForExistence(timeout: 10))
        XCTAssertEqual(app.staticTexts["home_notes_heading"].label, "Notes in Plans")
        XCTAssertFalse(allNotes.isSelected, "All Notes is selected after returning")
        XCTAssertTrue(allNotes.staticTexts["2 notes"].exists, "All Notes lost its total after returning")
        XCTAssertTrue(app.staticTexts["Nested"].exists, "the folder note is hidden after returning")
        XCTAssertFalse(app.staticTexts["Direct"].exists, "the filter was lost after returning")
    }

    /// fix-home-folder-filter TC-05 (home-tab FR-002 / AC-004): an empty folder shows the empty-notes message.
    func testHomeFolderFilterEmptyFolderShowsNoNotes() throws {
        try launchHomePreviewFixture()

        app.staticTexts["Empty"].tap()
        XCTAssertTrue(app.descendants(matching: .any)["notes_empty_message"].waitForExistence(timeout: 10),
                      "the empty folder does not show the empty-notes message")
        XCTAssertFalse(app.staticTexts["Direct"].exists, "the empty folder still lists Direct")
        XCTAssertFalse(app.staticTexts["Nested"].exists, "the empty folder still lists Nested")
    }

    /// home-tab AC-027 / AC-028: the heading names the selected folder and reads "Notes" for All Notes.
    func testHomeFolderFilterHeadingNamesTheSelectedFolder() throws {
        try launchHomePreviewFixture()

        let heading = app.staticTexts["home_notes_heading"]
        XCTAssertEqual(heading.label, "Notes")
        app.staticTexts["Plans"].tap()
        XCTAssertEqual(heading.label, "Notes in Plans")
        app.staticTexts["Empty"].tap()
        XCTAssertEqual(heading.label, "Notes in Empty")
        app.descendants(matching: .any)["home_all_notes_card"].tap()
        XCTAssertEqual(heading.label, "Notes")
    }

    // state:folder-border-populated
    /// UI-01 to UI-03 layouts: the selected card and, relative to it, the heading below. Offsets are taken from the
    /// card because the design's status bar is taller than the simulator's.
    func testHomeFolderFilterSelectedStatesMatchTheDesignBounds() throws {
        try launchHomePreviewFixture()
        XCTAssertEqual(app.frame.width, 390, accuracy: 0.1, "the design frames are 390 wide")
        let allNotes = app.descendants(matching: .any)["home_all_notes_card"]
        let heading = app.staticTexts["home_notes_heading"]

        assertDesignBounds(card: allNotes, cardLeft: 16, heading: heading)
        app.staticTexts["Empty"].tap()
        assertDesignBounds(card: selectedFolderCard(), cardLeft: 120, heading: heading)
        app.staticTexts["Plans"].tap()
        assertDesignBounds(card: selectedFolderCard(), cardLeft: 328, heading: heading)
    }

    private func selectedFolderCard() -> XCUIElement {
        app.descendants(matching: .any)
            .matching(NSPredicate(format: "identifier == %@ AND selected == true", "home_folder_card"))
            .firstMatch
    }

    private func assertDesignBounds(card: XCUIElement, cardLeft: CGFloat, heading: XCUIElement) {
        XCTAssertTrue(card.isSelected, "the measured card is not selected")
        XCTAssertEqual(card.frame.minX, cardLeft, accuracy: 4, "card left")
        XCTAssertEqual(card.frame.width, 96, accuracy: 4.8, "card width")
        XCTAssertEqual(card.frame.height, 103, accuracy: 5.15, "card height")
        XCTAssertEqual(heading.frame.minX, 16, accuracy: 4, "heading left")
        XCTAssertEqual(heading.frame.minY - card.frame.minY, 119, accuracy: 4, "heading below the card")
        XCTAssertEqual(heading.frame.height, 22, accuracy: 1.1, "heading height")
    }

    /// home-tab AC-027: a folder name too long for one line is truncated, so the heading stays one line high.
    func testHomeFolderFilterLongFolderNameKeepsTheHeadingOnOneLine() throws {
        let longName = "Quarterly planning notes and follow ups for the whole team"
        try launchHomePreviewFixture(renamingFolder: "Projects", to: longName)
        let heading = app.staticTexts["home_notes_heading"]
        let singleLineHeight = heading.frame.height

        app.staticTexts[longName].tap()

        XCTAssertEqual(heading.label, "Notes in \(longName)")
        XCTAssertEqual(heading.frame.height, singleLineHeight, accuracy: 1, "the long heading wraps")
        XCTAssertLessThanOrEqual(heading.frame.maxX, app.windows.firstMatch.frame.maxX, "the heading leaves the screen")
    }

    /// Registers the shared home-preview-items fixture and launches the signed-in app on it.
    func launchHomePreviewFixture(renamingFolder folder: String? = nil, to newName: String = "") throws {
        var scenario = try SharedScenario.load("home-preview-items.json")
        try scenario.requireScenarioID("home-preview-items")
        if let folder { scenario = try scenario.renamingItem(folder, to: newName) }
        let scenarioName = scenario.name.replacingOccurrences(of: ".json", with: "")
        fixture.registerNotesSteps(try NotesFixture.homePreviewSteps(scenario: scenario), scenario: scenarioName)
        let arguments = [LoopbackFixtureServer.scenarioArgument, scenarioName]
        fixture.configure(for: arguments)
        app.launchArguments += try UITestAuth.seededSession("authorizationCodeGrant") + arguments
        app.launch()
        XCTAssertTrue(
            app.staticTexts["Direct body"].waitForExistence(timeout: 20),
            "Home did not load the fixture notes"
        )
    }
}

private extension SharedScenario {
    /// The same shared scenario with one listed item renamed, for layout limits the shared names do not reach.
    func renamingItem(_ name: String, to newName: String) throws -> SharedScenario {
        var json = json
        guard var mocks = json["apiMocks"] as? [[String: Any]],
              var items = mocks.first?["response"] as? [[String: Any]],
              let index = items.firstIndex(where: { $0["name"] as? String == name }) else {
            throw SharedScenarioError.malformed(self.name)
        }
        items[index]["name"] = newName
        mocks[0]["response"] = items
        json["apiMocks"] = mocks
        return SharedScenario(name: self.name, json: json)
    }
}
