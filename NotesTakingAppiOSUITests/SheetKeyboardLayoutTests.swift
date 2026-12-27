import XCTest

/// Structural checks of the keyboard and item-sheet states against their frames, on the real keyboard: the 16 pt
/// margins and gaps, the control sizes, and the buttons ending 12 pt above the keyboard.
final class SheetKeyboardLayoutTests: SheetKeyboardScreensTestCase {
    // state:home-search-keyboard
    func testHomeSearchKeyboard() throws {
        try openHomeSearch()
        assertSearch("home_search_field", drawn: CGRect(x: 16, y: 74, width: 314, height: 40))
    }

    // state:folders-search-keyboard
    func testFoldersSearchKeyboard() throws {
        try openFoldersSearchKeyboard()
        assertSearch("folders_search_field", drawn: CGRect(x: 15, y: 66, width: 309, height: 37))
    }

    // state:folders-add-name-keyboard
    func testFoldersAddNameKeyboard() throws {
        try openAddNameKeyboard()
        assertSheet("folders_add_name_field", drawn: CGRect(x: 16, y: 412, width: 358, height: 48),
                    buttons: ["folders_add_cancel", "folders_add_create"], keyboard: true)
    }

    // state:item-rename-keyboard
    func testItemRenameKeyboard() throws {
        try openRename(keyboard: true)
        assertSheet("sheet_rename_field", drawn: CGRect(x: 16, y: 412, width: 358, height: 48),
                    buttons: ["sheet_cancel", "sheet_save"], keyboard: true)
    }

    // state:item-rename-sheet
    func testItemRenameSheet() throws {
        try openRename(keyboard: false)
        assertSheet("sheet_rename_field", drawn: CGRect(x: 16, y: 684, width: 358, height: 48),
                    buttons: ["sheet_cancel", "sheet_save"], keyboard: false)
    }

    // state:item-description-keyboard
    func testItemDescriptionKeyboard() throws {
        try openDescription(keyboard: true)
        assertSheet("sheet_description_field", drawn: CGRect(x: 16, y: 364, width: 358, height: 96),
                    buttons: ["sheet_cancel", "sheet_save"], keyboard: true)
    }

    // state:item-description-sheet
    func testItemDescriptionSheet() throws {
        try openDescription(keyboard: false)
        assertSheet("sheet_description_field", drawn: CGRect(x: 16, y: 636, width: 358, height: 96),
                    buttons: ["sheet_cancel", "sheet_save"], keyboard: false)
    }

    /// The identifier sits on the text input, which lies inside the drawn box.
    private func assertSearch(_ identifier: String, drawn: CGRect) {
        let field = element(identifier)
        XCTAssertTrue(field.isHittable, "\(identifier) is not hittable")
        let message = "\(identifier) \(field.frame) not in \(drawn)"
        XCTAssertTrue(drawn.insetBy(dx: -4, dy: -4).contains(field.frame), message)
        XCTAssertLessThanOrEqual(field.frame.maxY, app.keyboards.firstMatch.frame.minY)
    }

    private func assertSheet(_ identifier: String, drawn: CGRect, buttons: [String], keyboard: Bool) {
        let field = element(identifier)
        let cancel = app.buttons[buttons[0]]
        let confirm = app.buttons[buttons[1]]
        XCTAssertTrue(field.isHittable && cancel.isHittable, "The sheet is not reachable")
        // The real keyboard is taller than the drawn one, so with it open only the margins and gaps are compared.
        let box = keyboard ? drawn.offsetBy(dx: 0, dy: field.frame.midY - drawn.midY) : drawn
        let message = "\(identifier) \(field.frame) not in \(box)"
        XCTAssertTrue(box.insetBy(dx: -4, dy: -4).contains(field.frame), message)
        XCTAssertLessThanOrEqual(field.frame.maxY, cancel.frame.minY, "The buttons cover the field")
        XCTAssertEqual(cancel.frame.minX, 16, accuracy: 4)
        XCTAssertEqual(cancel.frame.width, 171, accuracy: 9)
        XCTAssertEqual(cancel.frame.height, 50, accuracy: 4)
        XCTAssertEqual(confirm.frame.minX - cancel.frame.maxX, 16, accuracy: 4)
        XCTAssertEqual(confirm.frame.minY, cancel.frame.minY, accuracy: 1)
        XCTAssertEqual(confirm.frame.width, 171, accuracy: 9)
        if keyboard {
            assertTwelveAboveKeyboard([cancel, confirm], in: app)
        } else {
            XCTAssertEqual(cancel.frame.minY, 748, accuracy: 4)
        }
    }
}
