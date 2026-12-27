import XCTest

/// Review captures of the search and item-sheet states, with the whole screen kept as an attachment.
final class SearchAndSheetReviewCaptureTests: SheetKeyboardScreensTestCase {
    // state:home-search-keyboard
    func testHomeSearchKeyboard() throws {
        try openHomeSearch()
        keepScreenshot("home-search-keyboard")
    }

    // state:folders-search-keyboard
    func testFoldersSearchKeyboard() throws {
        try openFoldersSearchKeyboard()
        keepScreenshot("folders-search-keyboard")
    }

    // state:folders-add-name-keyboard
    func testFoldersAddNameKeyboard() throws {
        try openAddNameKeyboard()
        keepScreenshot("folders-add-name-keyboard")
    }

    // state:item-rename-keyboard
    func testItemRenameKeyboard() throws {
        try openRename(keyboard: true)
        keepScreenshot("item-rename-keyboard")
    }

    // state:item-rename-sheet
    func testItemRenameSheet() throws {
        try openRename(keyboard: false)
        keepScreenshot("item-rename-sheet")
    }

    // state:item-description-keyboard
    func testItemDescriptionKeyboard() throws {
        try openDescription(keyboard: true)
        keepScreenshot("item-description-keyboard")
    }

    // state:item-description-sheet
    func testItemDescriptionSheet() throws {
        try openDescription(keyboard: false)
        keepScreenshot("item-description-sheet")
    }

    private func keepScreenshot(_ name: String) {
        Thread.sleep(forTimeInterval: 1)
        let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        shot.name = name
        shot.lifetime = .keepAlways
        add(shot)
    }
}

/// Opens the search and item-sheet states in the shipped app over the loopback fixture, with the real keyboard.
class SheetKeyboardScreensTestCase: SheetActionsUITestCase {
    func openHomeSearch() throws {
        let items = try Self.homeItems()
        let home = try NotesFixture.homePreviewSteps(items: items)
        fixture.registerNotesSteps(home + home + home, scenario: "home-search-review")
        let arguments = [LoopbackFixtureServer.scenarioArgument, "home-search-review"]
        fixture.configure(for: arguments)
        app.launchArguments += try seededSession("authorizationCodeGrant") + arguments
        app.launch()
        XCTAssertTrue(app.buttons["sample_tab_home"].appears(within: 20))
        try type("plan", into: "home_search_field")
    }

    func openFoldersSearchKeyboard() throws {
        let tree = try FoldersSearchJourneyTestCase.items(from: SharedScenario.load("search-items.json"))
        let home = try NotesFixture.homePreviewSteps(items: [])
        let folders = try NotesFixture.homePreviewSteps(items: tree)
        fixture.registerNotesSteps(home + folders + folders + folders, scenario: "folders-search-review")
        let arguments = [LoopbackFixtureServer.scenarioArgument, "folders-search-review"]
        fixture.configure(for: arguments)
        app.launchArguments += try seededSession("authorizationCodeGrant") + arguments
        app.launch()
        XCTAssertTrue(app.buttons["sample_tab_folders"].appears(within: 20))
        app.buttons["sample_tab_folders"].tap()
        try type("plan", into: "folders_search_field")
    }

    func openAddNameKeyboard() throws {
        try openFolders()
        app.buttons["folders_tree_add_root"].tap()
        app.buttons["folders_add_new_note"].tap()
        try type("Packing list", into: "folders_add_name_field")
    }

    func openRename(keyboard: Bool) throws {
        try openSheet("item_action_rename", field: "sheet_rename_field")
        if keyboard { return }
        element("sheet_rename_field").typeText("\n")
        XCTAssertTrue(app.keyboards.firstMatch.waitForNonExistence(timeout: 10))
    }

    func openDescription(keyboard: Bool) throws {
        try openSheet("item_action_description", field: "sheet_description_field")
        if keyboard { return }
        element("item_edit_heading").tap()
        XCTAssertTrue(app.keyboards.firstMatch.waitForNonExistence(timeout: 10))
    }

    private static func homeItems() throws -> [[String: Any]] {
        func note(_ id: String, _ name: String, _ text: String, in folder: String, key: String) -> [String: Any] {
            var item = item(id, "note", name, parent: folder, key: key)
            item["content"] = text
            return item
        }
        return [
            item("work", "folder", "Work", key: "a0"),
            item("travel", "folder", "Travel", key: "a1"),
            item("personal", "folder", "Personal", key: "a2"),
            note("synthesis", "Project synthesis", "Review the project plan.", in: "work", key: "a0"),
            note("trip", "Travel plans", "Hotel and flights.", in: "travel", key: "a0")
        ]
    }

    private func openSheet(_ action: String, field: String) throws {
        try openFolders()
        openOptions("Work")
        app.buttons[action].tap()
        XCTAssertTrue(element(field).appears(within: 5))
        XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 10))
    }

    private func type(_ text: String, into identifier: String) throws {
        let field = element(identifier)
        XCTAssertTrue(field.appears(within: 10))
        field.tap()
        XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 10))
        field.typeText(text)
    }
}
