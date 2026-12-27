import XCTest

/// The tabs and item sheets in dark theme, and the gap between a sheet's buttons and the keyboard.
final class DarkThemeSheetTests: SheetActionsUITestCase {
    // app-navigation-and-settings#AC-008 intent#SC-006
    func testTheTabsAndTheirSheetsAreDarkWhenTheDeviceIsDark() throws {
        setDeviceTheme(.dark)
        try openFolders()
        row("Work").tap()
        assertScreenIsDark("folders", in: app)
        app.buttons["sample_tab_home"].tap()
        assertScreenIsDark("home", in: app)
        app.buttons["sample_tab_settings"].tap()
        XCTAssertTrue(element("sample_settings_content").appears(within: 5))
        assertScreenIsDark("settings", in: app)
        app.buttons["sample_tab_folders"].tap()
        app.buttons["folders_tree_add_root"].tap()
        XCTAssertTrue(app.buttons["folders_add_new_folder"].appears(within: 5))
        assertScreenIsDark("add-sheet", in: app)
        app.buttons["folders_add_new_folder"].tap()
        XCTAssertTrue(app.textFields["folders_add_name_field"].appears(within: 5))
        assertScreenIsDark("add-name-sheet", in: app)
    }

    // app-navigation-and-settings#AC-008 intent#SC-006
    func testItemSheetsAreDarkWhenTheDeviceIsDark() throws {
        setDeviceTheme(.dark)
        try openFolders()
        openOptions("Work")
        assertScreenIsDark("item-options", in: app)
        app.buttons["item_action_move"].tap()
        XCTAssertTrue(app.buttons.matching(identifier: "move_destination").firstMatch.appears(within: 10))
        assertScreenIsDark("move", in: app)
    }

    // app-navigation-and-settings#AC-009 intent#SC-009 keyboard-open:folders_add_name_field
    func testTheAddNameSheetEndsTwelveAboveTheKeyboard() throws {
        try openFolders()
        app.buttons["folders_tree_add_root"].tap()
        app.buttons["folders_add_new_folder"].tap()
        XCTAssertTrue(app.textFields["folders_add_name_field"].appears(within: 5))
        assertTwelveAboveKeyboard([app.buttons["folders_add_create"], app.buttons["folders_add_cancel"]], in: app)
        assertClearOfKeyboard("folders_add_create")
    }

    // app-navigation-and-settings#AC-009 intent#SC-009 keyboard-open:sheet_rename_field
    func testTheRenameSheetEndsTwelveAboveTheKeyboard() throws {
        try assertEditSheetGap(action: "item_action_rename", field: "sheet_rename_field")
        assertClearOfKeyboard("sheet_save")
    }

    // app-navigation-and-settings#AC-009 intent#SC-009 keyboard-open:sheet_description_field
    func testTheDescriptionSheetEndsTwelveAboveTheKeyboard() throws {
        try assertEditSheetGap(action: "item_action_description", field: "sheet_description_field")
        assertClearOfKeyboard("sheet_save")
    }

    private func assertEditSheetGap(action: String, field: String) throws {
        try openFolders()
        openOptions("Work")
        app.buttons[action].tap()
        element(field).tap()
        assertTwelveAboveKeyboard([app.buttons["sheet_save"], app.buttons["sheet_cancel"]], in: app)
    }

    private func assertClearOfKeyboard(_ identifier: String) {
        let keyboard = app.keyboards.firstMatch
        XCTAssertTrue(keyboard.waitForExistence(timeout: 10), "No software keyboard")
        XCTAssertTrue(app.buttons[identifier].frame.maxY <= keyboard.frame.minY, "\(identifier) is under the keyboard")
    }
}
