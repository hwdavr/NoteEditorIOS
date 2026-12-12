import XCTest

// MARK: Structure — UI-1 to UI-15 of the sheet-actions UI_contract.md

/// Expected frames come from design/mockup_<state>.layout.json (390 x 844, the iPhone 16e screen).
final class SheetActionsJourneyStructureTests: SheetActionsUITestCase {
    private static let folderActions = ["favorite", "move", "description", "rename", "archive"]
    private static let moveButton = CGRect(x: 16, y: 770, width: 358, height: 50)
    private static let editButtonsTop: CGFloat = 748

    private static let designTree: [[String: Any]] = [
        item("personal", "folder", "Personal", key: "a0"),
        item("travel", "folder", "Travel Plans", parent: "personal", key: "a0"),
        item("health", "folder", "Health", parent: "personal", key: "a1"),
        item("hong-kong", "note", "Hong Kong Itinerary", parent: "personal", key: "a2"),
        item("work", "folder", "Work", key: "a1"),
        item("ideas", "folder", "Ideas", key: "a2")
    ]

    // state:folders-folder-actions-enabled
    // intent#SC-004
    func testStructureOfFolderActions() throws {
        try openFolders(tree: Self.designTree)
        openOptions("Personal")
        assertRows(Self.folderActions, top: 538)
    }

    func testStructureOfPendingFolderActions() throws {
        try openPendingFolderArchive()
        assertRows(Self.folderActions, top: 538)
        for action in ["favorite", "move", "description", "rename"] {
            XCTAssertFalse(app.buttons["item_action_\(action)"].isEnabled, "\(action) is enabled while pending")
        }
        // The busy row is not dimmed; it ignores taps instead.
        app.buttons["item_action_archive"].coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        XCTAssertEqual(fixture.receipts.filter { $0.method == "DELETE" }.count, 1)
        fixture.releaseHeldResponses()
    }

    func testStructureOfActionErrorDialog() throws {
        try openPendingFolderArchive()
        fixture.releaseHeldResponses()
        XCTAssertTrue(element("item_action_failed_dialog").waitForExistence(timeout: 10))
        XCTAssertTrue(app.buttons["item_action_failed_ok"].isHittable)
    }

    func testStructureOfNoteActions() throws {
        try openFolders(tree: Self.designTree)
        row("Personal").tap()
        openOptions("Hong Kong Itinerary")
        assertRows(["favorite", "move", "rename", "archive"], top: 590)
        XCTAssertFalse(app.buttons["item_action_description"].exists)
    }

    func testStructureOfRenameSheet() throws {
        try openFolders(tree: Self.designTree)
        openOptions("Personal")
        app.buttons["item_action_rename"].tap()
        assertEdit("sheet_rename_field", top: 684, height: 48)
        XCTAssertFalse(app.buttons["sheet_save"].isEnabled)
        XCTAssertFalse(app.staticTexts["sheet_edit_error"].exists)
    }

    // state:folders-rename-failed
    // intent#SC-004
    func testStructureOfFailedRename() throws {
        try openFolders(
            routes: [FixtureRoute(method: "PATCH", path: "/v1/items/personal/rename", status: 500)],
            tree: Self.designTree
        )
        openOptions("Personal")
        app.buttons["item_action_rename"].tap()
        append(" Trips", to: "sheet_rename_field")
        element("sheet_rename_field").typeText("\n")
        XCTAssertTrue(app.keyboards.firstMatch.waitForNonExistence(timeout: 5))
        app.buttons["sheet_save"].tap()
        XCTAssertTrue(app.staticTexts["sheet_edit_error"].waitForExistence(timeout: 10))
        assertEdit("sheet_rename_field", top: 664, height: 48)
    }

    func testStructureOfDescriptionSheet() throws {
        try openFolders(tree: Self.designTree)
        openOptions("Personal")
        app.buttons["item_action_description"].tap()
        assertDescriptionText(top: 650)
        XCTAssertFalse(app.staticTexts["sheet_edit_error"].exists)
    }

    func testStructureOfFailedDescription() throws {
        try openFolders(
            routes: [FixtureRoute(method: "PATCH", path: "/v1/items/personal/content", status: 500)],
            tree: Self.designTree
        )
        openOptions("Personal")
        app.buttons["item_action_description"].tap()
        append("Team notes", to: "sheet_description_field")
        app.buttons["sheet_save"].tap()
        XCTAssertTrue(app.staticTexts["sheet_edit_error"].waitForExistence(timeout: 10),
                      fixture.receipts.map { "\($0.method) \($0.path)" }.joined(separator: "; "))
        // The keyboard stays up for a multi-line field, so the sheet is compared relative to its buttons.
        let cancel = app.buttons["sheet_cancel"].frame
        let field = element("sheet_description_field").frame
        XCTAssertEqual(cancel.minY - field.minY, 748 - 630, accuracy: 4)
    }

    func testStructureOfMovePicker() throws {
        try openNoteMovePicker()
        assertDestinations(6)
        assertFrame(app.buttons["move_confirm_button"], at: Self.moveButton)
    }

    func testStructureOfFailedMove() throws {
        try openNoteMovePicker(
            routes: [FixtureRoute(method: "PATCH", path: "/v1/items/hong-kong/move", status: 500)]
        )
        app.buttons.matching(identifier: "move_destination").element(boundBy: 4).tap()
        app.buttons["move_confirm_button"].tap()
        let error = app.staticTexts["move_error"]
        XCTAssertTrue(error.waitForExistence(timeout: 10))
        XCTAssertLessThanOrEqual(error.frame.maxY, 770)
        XCTAssertGreaterThanOrEqual(error.frame.minY, 730)
        assertFrame(app.buttons["move_confirm_button"], at: Self.moveButton)
    }

    func testStructureOfLoadingMovePicker() throws {
        try openFolders(tree: Self.designTree, holdLater: true)
        openOptions("Personal")
        app.buttons["item_action_move"].tap()
        XCTAssertTrue(element("move_loading").waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["move_confirm_button"].isEnabled)
        assertFrame(app.buttons["move_confirm_button"], at: Self.moveButton)
        XCTAssertEqual(app.buttons.matching(identifier: "move_destination").count, 0)
        fixture.releaseHeldResponses()
    }

    func testStructureOfEmptyMovePicker() throws {
        try openFolders(tree: [Self.item("work", "note", "Work", key: "a0")])
        openOptions("Work")
        app.buttons["item_action_move"].tap()
        assertDestinations(1)
        XCTAssertFalse(app.buttons["move_confirm_button"].isEnabled)
        assertFrame(app.buttons["move_confirm_button"], at: Self.moveButton)
    }

    func testStructureOfHomeNoteOptions() throws {
        try openHome()
        assertRows(["favorite", "move", "rename", "archive"], top: 590)
    }

    func testStructureOfPendingHomeNoteOptions() throws {
        try openHome(routes: [FixtureRoute(method: "DELETE", path: "/v1/items/hong-kong", status: 500, hold: true)])
        app.buttons["item_action_archive"].tap()
        XCTAssertTrue(element("item_action_progress").waitForExistence(timeout: 5))
        assertRows(["favorite", "move", "rename", "archive"], top: 590)
        XCTAssertFalse(app.buttons["item_action_rename"].isEnabled)
        fixture.releaseHeldResponses()
    }

    // state:home-rename-sheet
    // intent#SC-004
    func testStructureOfHomeRenameSheet() throws {
        try openHome()
        app.buttons["item_action_rename"].tap()
        assertEdit("sheet_rename_field", top: 684, height: 48)
    }

    private func openPendingFolderArchive() throws {
        try openFolders(
            routes: [FixtureRoute(method: "DELETE", path: "/v1/items/personal", status: 500, hold: true)],
            tree: Self.designTree
        )
        openOptions("Personal")
        app.buttons["item_action_archive"].tap()
        XCTAssertTrue(element("item_action_progress").waitForExistence(timeout: 5))
    }

    private func openNoteMovePicker(routes: [FixtureRoute] = []) throws {
        try openFolders(routes: routes, tree: Self.designTree)
        row("Personal").tap()
        openOptions("Hong Kong Itinerary")
        app.buttons["item_action_move"].tap()
        XCTAssertTrue(app.buttons.matching(identifier: "move_destination").firstMatch.waitForExistence(timeout: 10))
    }

    private func openHome(routes: [FixtureRoute] = []) throws {
        let steps = try NotesFixture.homePreviewSteps(items: Self.designTree)
        fixture.registerNotesSteps(
            Array(repeating: steps, count: 4).flatMap { $0 },
            scenario: Self.scenarioName
        )
        fixture.register(routes, scenario: Self.scenarioName)
        let arguments = [LoopbackFixtureServer.scenarioArgument, Self.scenarioName]
        fixture.configure(for: arguments)
        app.launchArguments += try UITestAuth.seededSession("authorizationCodeGrant") + arguments
        app.launch()
        let options = app.buttons.matching(identifier: "home_note_options_button").firstMatch
        XCTAssertTrue(options.waitForExistence(timeout: 20), "Home did not load the note")
        options.tap()
        XCTAssertTrue(element("item_actions_sheet").waitForExistence(timeout: 5))
    }

    /// A multi-line field reports its text area; the frames draw it 16 pt inside the 96 pt box, 14 pt from the top.
    private func assertDescriptionText(top: CGFloat) {
        let field = element("sheet_description_field")
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        let buttonsTop = assertEditButtons()
        XCTAssertEqual(field.frame.minX, 32, accuracy: 4)
        XCTAssertEqual(buttonsTop - field.frame.minY, Self.editButtonsTop - top, accuracy: 4)
        XCTAssertEqual(field.frame.width, 326, accuracy: 5)
    }

    /// The software keyboard lifts the whole sheet, so heights are measured from the sheet's buttons. Without a
    /// keyboard the buttons sit where the frames draw them. Returns the buttons' top.
    private func assertEditButtons() -> CGFloat {
        let keyboardShown = app.keyboards.firstMatch.waitForExistence(timeout: 3)
        let cancel = app.buttons["sheet_cancel"]
        XCTAssertTrue(cancel.waitForExistence(timeout: 5))
        let top = keyboardShown ? cancel.frame.minY : Self.editButtonsTop
        if keyboardShown {
            XCTAssertLessThanOrEqual(cancel.frame.maxY, app.keyboards.firstMatch.frame.minY, "buttons under keyboard")
        }
        assertFrame(cancel, at: CGRect(x: 16, y: top, width: 171, height: 50))
        assertFrame(app.buttons["sheet_save"], at: CGRect(x: 203, y: top, width: 171, height: 50))
        return top
    }

    private func assertFrame(_ element: XCUIElement, at expected: CGRect) {
        XCTAssertTrue(element.waitForExistence(timeout: 5), "\(element) is missing")
        let frame = element.frame
        XCTAssertEqual(frame.minX, expected.minX, accuracy: 4, "\(element.identifier) left")
        XCTAssertEqual(frame.minY, expected.minY, accuracy: 4, "\(element.identifier) top")
        XCTAssertEqual(frame.width, expected.width, accuracy: 5, "\(element.identifier) width")
        XCTAssertEqual(frame.height, expected.height, accuracy: 5, "\(element.identifier) height")
    }

    private func assertRows(_ actions: [String], top: CGFloat) {
        for (index, action) in actions.enumerated() {
            let expected = CGRect(x: 16, y: top + CGFloat(index) * 52, width: 358, height: 52)
            assertFrame(app.buttons["item_action_\(action)"], at: expected)
        }
    }

    private func assertEdit(_ field: String, top: CGFloat, height: CGFloat) {
        XCTAssertTrue(element(field).waitForExistence(timeout: 5))
        let lift = Self.editButtonsTop - assertEditButtons()
        assertFrame(element(field), at: CGRect(x: 16, y: top - lift, width: 358, height: height))
    }

    /// The frames draw 44 pt rows on a 48 pt step; the app keeps the 48 pt touch target, so centres are compared.
    private func assertDestinations(_ count: Int) {
        let rows = app.buttons.matching(identifier: "move_destination")
        XCTAssertTrue(rows.firstMatch.waitForExistence(timeout: 10))
        XCTAssertEqual(rows.count, count)
        for index in 0..<rows.count {
            let frame = rows.element(boundBy: index).frame
            XCTAssertEqual(frame.midY, 175 + CGFloat(index) * 48, accuracy: 4, "row \(index) centre")
            XCTAssertEqual(frame.minX, 16, accuracy: 4, "row \(index) left")
            XCTAssertEqual(frame.width, 358, accuracy: 5, "row \(index) width")
        }
    }
}
