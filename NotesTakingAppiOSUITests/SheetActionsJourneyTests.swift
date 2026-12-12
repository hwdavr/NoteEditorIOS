import XCTest

/// sheet-actions (folders-tab FR-011 to FR-015, home-tab FR-012 to FR-014): favorite, rename, description, move and
/// archive through the real app against the loopback fixture, with the contracted request and the reloaded tree.
final class SheetActionsJourneyTests: SheetActionsUITestCase {
    /// AC-034: favorite sends the opposite state with the item's version and closes the sheet once merged.
    func testFavoriteSendsOneRequestAndCloses() throws {
        try openFolders(routes: [merged("PATCH", "/v1/items/work/favorite")])
        openOptions("Work")
        app.buttons["item_action_favorite"].tap()
        XCTAssertTrue(element("item_actions_sheet").waitForNonExistence(timeout: 10))
        let body = try body(of: "PATCH", "/v1/items/work/favorite")
        XCTAssertEqual(body["isFavorite"] as? Bool, true)
        XCTAssertEqual(body["lastSyncedVersion"] as? Int, 3)
    }

    /// AC-036 / AC-037: Save is disabled until the name changes; a merged rename shows the new name.
    func testRenameAppliesTheNewName() throws {
        try openFolders(routes: [merged("PATCH", "/v1/items/work/rename")], reload: Self.renamed)
        openOptions("Work")
        app.buttons["item_action_rename"].tap()
        XCTAssertFalse(app.buttons["sheet_save"].isEnabled)
        append(" Trips", to: "sheet_rename_field")
        app.buttons["sheet_save"].tap()
        XCTAssertTrue(row("Work Trips").waitForExistence(timeout: 10))
        XCTAssertEqual(try body(of: "PATCH", "/v1/items/work/rename")["name"] as? String, "Work Trips")
    }

    /// AC-038: a rejected rename keeps the sheet, the entered name and Retry.
    func testFailedRenameKeepsTheEnteredNameWithRetry() throws {
        try openFolders(routes: [FixtureRoute(method: "PATCH", path: "/v1/items/work/rename", status: 500)])
        openOptions("Work")
        app.buttons["item_action_rename"].tap()
        append(" Trips", to: "sheet_rename_field")
        app.buttons["sheet_save"].tap()
        XCTAssertTrue(app.staticTexts["sheet_edit_error"].waitForExistence(timeout: 10))
        XCTAssertEqual(app.buttons["sheet_save"].label, "Retry")
        XCTAssertEqual(element("sheet_rename_field").value as? String, "Work Trips")
        XCTAssertTrue(row("Work").exists)
    }

    /// AC-039 / AC-040: the description is saved as the folder's content.
    func testDescriptionIsSavedAsContent() throws {
        try openFolders(routes: [merged("PATCH", "/v1/items/work/content")])
        openOptions("Work")
        app.buttons["item_action_description"].tap()
        append("Team notes", to: "sheet_description_field")
        app.buttons["sheet_save"].tap()
        XCTAssertTrue(element("item_edit_sheet").waitForNonExistence(timeout: 10))
        XCTAssertEqual(try body(of: "PATCH", "/v1/items/work/content")["content"] as? String, "Team notes")
    }

    /// AC-041 / AC-042: a move to My Notes sends an explicit null parent and closes the picker.
    func testMoveToTopLevelSendsNullParent() throws {
        try openFolders(routes: [merged("PATCH", "/v1/items/plan/move")])
        row("Work").tap()
        openOptions("Roadmap")
        app.buttons["item_action_move"].tap()
        let destinations = app.buttons.matching(identifier: "move_destination")
        XCTAssertTrue(destinations.firstMatch.waitForExistence(timeout: 10))
        XCTAssertFalse(app.buttons["move_confirm_button"].isEnabled)
        destinations.firstMatch.tap()
        app.buttons["move_confirm_button"].tap()
        XCTAssertTrue(element("move_screen").waitForNonExistence(timeout: 10))
        XCTAssertTrue(row("Work").waitForExistence(timeout: 10), "the Folders tree did not return")
        XCTAssertTrue(try body(of: "PATCH", "/v1/items/plan/move")["parentId"] is NSNull)
    }

    /// AC-045: a merged archive closes the sheet and the folder leaves the tree.
    func testArchiveRemovesTheFolder() throws {
        try openFolders(routes: [merged("DELETE", "/v1/items/work")], reload: Self.withoutWork)
        openOptions("Work")
        app.buttons["item_action_archive"].tap()
        XCTAssertTrue(element("item_actions_sheet").waitForNonExistence(timeout: 10))
        XCTAssertTrue(row("Work").waitForNonExistence(timeout: 10))
        XCTAssertTrue(row("Ideas").exists)
    }

    // MARK: IME production boundary (behavior: sheet-stays-open)

    // keyboard-open:sheet_rename_field
    func testImeOpenRenameKeepsButtonsAboveKeyboard() throws {
        try assertKeyboardOpens(action: "item_action_rename", field: "sheet_rename_field")
    }

    // keyboard-dismiss:sheet_rename_field
    func testImeDismissRenameKeepsSheetOpen() throws {
        try assertKeyboardOpens(action: "item_action_rename", field: "sheet_rename_field")
        let raised = app.buttons["sheet_cancel"].frame.maxY
        element("sheet_rename_field").typeText("\n")
        assertSheetStaysAfterDismiss(raised: raised)
    }

    func testImeOpenDescriptionKeepsButtonsAboveKeyboard() throws {
        try assertKeyboardOpens(action: "item_action_description", field: "sheet_description_field")
    }

    // The multi-line field has no return-to-close key, so a tap on the sheet's heading closes the keyboard.
    func testImeDismissDescriptionKeepsSheetOpen() throws {
        try assertKeyboardOpens(action: "item_action_description", field: "sheet_description_field")
        let raised = app.buttons["sheet_cancel"].frame.maxY
        element("item_edit_heading").tap()
        assertSheetStaysAfterDismiss(raised: raised)
    }

    // MARK: Helpers

    private func assertKeyboardOpens(action: String, field: String) throws {
        try openFolders()
        openOptions("Work")
        app.buttons[action].tap()
        element(field).tap()
        XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 5), "the keyboard did not show")
        let edge = app.keyboards.firstMatch.frame.minY
        XCTAssertTrue(element(field).frame.maxY <= edge, "under the keyboard")
        XCTAssertTrue(app.buttons["sheet_save"].frame.maxY <= edge, "under the keyboard")
        XCTAssertTrue(app.buttons["sheet_cancel"].frame.maxY <= edge, "under the keyboard")
    }

    private func assertSheetStaysAfterDismiss(raised: CGFloat) {
        XCTAssertTrue(app.keyboards.firstMatch.waitForNonExistence(timeout: 5), "the keyboard did not hide")
        XCTAssertTrue(element("item_edit_sheet").exists)
        XCTAssertGreaterThanOrEqual(app.buttons["sheet_cancel"].frame.maxY, raised)
    }

    private func body(of method: String, _ path: String) throws -> [String: Any] {
        let sent = fixture.receipts.filter { $0.method == method && $0.path == path }
        XCTAssertEqual(sent.count, 1, "\(method) \(path)")
        let data = try XCTUnwrap(sent.first?.body)
        return try XCTUnwrap(JSONSerialization.jsonObject(with: Data(data.utf8)) as? [String: Any])
    }
}

/// The sheet-actions fixture tree and gestures, shared by the journey and structure UI tests.
class SheetActionsUITestCase: UITestHTTPTestCase {
    static let scenarioName = "sheet-actions"

    static func item(
        _ id: String,
        _ type: String,
        _ name: String,
        parent: String? = nil,
        key: String
    ) -> [String: Any] {
        [
            "id": id, "userId": "fixture-account", "type": type, "parentId": parent as Any? ?? NSNull(),
            "name": name, "content": "", "sortKey": key, "version": 3, "deviceId": "fixture-device",
            "lastSyncedVersion": 3, "createdAt": "2026-01-01T00:00:00Z", "updatedAt": "2026-05-01T00:00:00Z",
            "deletedAt": NSNull(), "isFavorite": false, "isShared": false, "accessRole": "full_access"
        ]
    }

    fileprivate static let tree: [[String: Any]] = [
        item("work", "folder", "Work", key: "a0"),
        item("plan", "note", "Roadmap", parent: "work", key: "a0"),
        item("ideas", "folder", "Ideas", key: "a1")
    ]

    fileprivate static let renamed: [[String: Any]] = [
        item("work", "folder", "Work Trips", key: "a0"),
        item("ideas", "folder", "Ideas", key: "a1")
    ]

    fileprivate static let withoutWork = [item("ideas", "folder", "Ideas", key: "a1")]

    func merged(_ method: String, _ path: String) -> FixtureRoute {
        FixtureRoute(method: method, path: path, body: Data(#"{"status":"merged","item":null}"#.utf8))
    }

    func element(_ identifier: String) -> XCUIElement {
        app.descendants(matching: .any).matching(identifier: identifier).firstMatch
    }

    func row(_ name: String) -> XCUIElement {
        app.buttons.matching(identifier: "folders_tree_row").matching(NSPredicate(format: "label == %@", name))
            .firstMatch
    }

    func openOptions(_ name: String) {
        app.buttons["Options for \(name)"].tap()
        XCTAssertTrue(element("item_actions_sheet").waitForExistence(timeout: 5))
    }

    /// Types at the end of the field's current text.
    func append(_ text: String, to identifier: String) {
        let field = element(identifier)
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        field.coordinate(withNormalizedOffset: CGVector(dx: 0.9, dy: 0.5)).tap()
        field.typeText(text)
    }

    /// Home takes the first request, Folders the second; every later load (picker or reload) gets `reload`.
    func openFolders(
        routes: [FixtureRoute] = [],
        reload: [[String: Any]]? = nil,
        tree: [[String: Any]]? = nil,
        holdLater: Bool = false
    ) throws {
        let home = try NotesFixture.homePreviewSteps(items: [])
        let initial = try NotesFixture.homePreviewSteps(items: tree ?? Self.tree)
        let later = try NotesFixture.homePreviewSteps(items: reload ?? tree ?? Self.tree, holdFirst: holdLater)
        fixture.registerNotesSteps(
            home + initial + Array(repeating: later, count: 4).flatMap { $0 },
            scenario: Self.scenarioName
        )
        fixture.register(routes, scenario: Self.scenarioName)
        let arguments = [LoopbackFixtureServer.scenarioArgument, Self.scenarioName]
        fixture.configure(for: arguments)
        app.launchArguments += try UITestAuth.seededSession("authorizationCodeGrant") + arguments
        app.launch()
        XCTAssertTrue(app.buttons["sample_tab_folders"].waitForExistence(timeout: 20))
        app.buttons["sample_tab_folders"].tap()
        let first = (tree ?? Self.tree).first?["name"] as? String ?? ""
        XCTAssertTrue(row(first).waitForExistence(timeout: 20), "the tree did not load")
    }
}
