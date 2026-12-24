import XCTest

final class EditorLinkJourneyTests: EditorJourneyTestCase {
    // note-editor#AC-006 note-editor#AC-008 note-editor#AC-124 note-editor#AC-135 note-editor#AC-136
    // keyboard-open:editor_body keyboard-open:link_picker_search
    /// Link a note from the picker, open it through the link and come back to the note that holds the link.
    func testLinkANoteOpenItAndComeBack() throws {
        let body = try openPickerFromANewNote()

        let search = app.textFields["link_picker_search"]
        XCTAssertTrue(search.waitForExistence(timeout: 10), "The picker did not open")
        search.tap()
        search.typeText("groc")
        let row = app.buttons.matching(identifier: "link_picker_note").firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 15), "The target was not offered")
        assertAboveKeyboard([search, row])
        row.tap()

        XCTAssertTrue(body.waitForExistence(timeout: 10))
        XCTAssertEqual(body.value as? String, "Groceries")
        // Inside the label, which is the only text of the first line.
        body.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: 30, dy: 8)).tap()
        let open = app.buttons["editor_link_open"]
        XCTAssertTrue(open.waitForExistence(timeout: 10), "The link actions did not appear")
        assertAboveKeyboard([open, app.buttons["editor_link_remove"], app.buttons["editor_tool_link"]])
        open.tap()

        let title = app.textFields["editor_title"]
        XCTAssertTrue(app.textViews["editor_body"].waitForExistence(timeout: 15))
        XCTAssertTrue(
            XCTWaiter.wait(for: [XCTNSPredicateExpectation(
                predicate: NSPredicate(format: "value == %@", "Groceries"), object: title
            )], timeout: 15) == .completed,
            "The linked note did not open"
        )
        app.buttons["editor_back"].tap()

        XCTAssertTrue(body.waitForExistence(timeout: 10))
        XCTAssertEqual(body.value as? String, "Groceries", "The note with the link lost its text")
        XCTAssertNotEqual(title.value as? String, "Groceries", "Back stayed on the linked note")
    }

    // note-editor#AC-125 keyboard-dismiss:link_picker_search
    func testTheSearchKeyClosesTheKeyboardAndKeepsThePickerAndQuery() throws {
        _ = try openPickerFromANewNote()
        let search = app.textFields["link_picker_search"]
        XCTAssertTrue(search.waitForExistence(timeout: 10), "The picker did not open")
        search.tap()
        search.typeText("groc")
        let row = app.buttons.matching(identifier: "link_picker_note").firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 15), "The target was not offered")
        assertAboveKeyboard([search, row])

        search.typeText("\n")

        XCTAssertTrue(app.keyboards.firstMatch.waitForNonExistence(timeout: 10), "The keyboard stayed open")
        XCTAssertEqual(search.value as? String, "groc")
        XCTAssertTrue(row.isHittable, "The result is not shown")
    }

    // note-editor#AC-141
    /// A read-only note offers its link to a screen reader as a link over the label, which opens the target.
    func testAReadOnlyNoteOffersItsLinkAsALink() throws {
        var item = try linkedItem()
        item["accessRole"] = "read_only"
        let target = try noteItem(id: "link-target", name: "Groceries", content: try paragraphDocument(
            [("block-1", "Milk")]), version: 1)
        let home = try XCTUnwrap(homeSteps([item, target]).first)
        fixture.registerNotesSteps(Array(repeating: home, count: 8), scenario: "editor-link")
        let arguments = [LoopbackFixtureServer.scenarioArgument, "editor-link"]
        fixture.configure(for: arguments)
        app.launchArguments += try seededSession("authorizationCodeGrant") + arguments
        app.launch()
        openHomeNote(containing: "Draft")

        let link = app.links["Groceries"]
        XCTAssertTrue(link.waitForExistence(timeout: 15), "The link is not exposed as a link")
        link.tap()

        XCTAssertTrue(
            XCTWaiter.wait(for: [XCTNSPredicateExpectation(
                predicate: NSPredicate(format: "value == %@", "Groceries"), object: app.textFields["editor_title"]
            )], timeout: 15) == .completed,
            "The linked note did not open"
        )
    }

    // note-editor#AC-141
    /// The draft kept after a conflict offers its link to a screen reader as a link.
    func testTheConflictDraftOffersItsLinkAsALink() throws {
        let syncSave = try SharedScenario.load("note-editor-sync-save.json")
        try launchSaveHome(scenario: syncSave, items: [try linkedItem()], patchOutcomes: ["conflict"], heldPatch: 0)
        openHomeNote(containing: "Draft")
        editDraftAndWaitForFirstSave(answerAfterEdit: true)
        XCTAssertTrue(app.buttons["editor_view_draft"].waitForExistence(timeout: 15), "No conflict dialog")
        app.buttons["editor_view_draft"].tap()

        XCTAssertTrue(app.links["Groceries"].waitForExistence(timeout: 10), "The draft's link is not a link")
    }

    /// The draft note with "Groceries" on its first line linked to another note.
    private func linkedItem() throws -> [String: Any] {
        let blocks: [[String: Any]] = [
            ["id": "block-1", "type": "paragraph", "checked": false, "children": [
                ["text": "Groceries", "marks": [], "linkTargetId": "link-target", "inlineId": "link-target"]
            ]],
            ["id": "block-2", "type": "paragraph", "checked": false, "children": [["text": "Draft", "marks": []]]]
        ]
        let data = try JSONSerialization.data(withJSONObject: ["version": 1, "blocks": blocks])
        return try noteItem(
            id: noteSyncID, name: "Draft", content: try XCTUnwrap(String(bytes: data, encoding: .utf8)), version: 1
        )
    }

    private func openPickerFromANewNote() throws -> XCUIElement {
        let scenario = try SharedScenario.load("home-preview-items.json")
        let items = try editorItems(from: scenario, id: "link-target", title: "Groceries", body: "Milk and eggs")
        let home = try NotesFixture.homePreviewSteps(scenario: scenario, items: items)[0]
        fixture.registerNotesSteps(Array(repeating: home, count: 8), scenario: "editor-link")
        let arguments = [LoopbackFixtureServer.scenarioArgument, "editor-link"]
        fixture.configure(for: arguments)
        app.launchArguments += try seededSession("authorizationCodeGrant") + arguments
        app.launch()

        XCTAssertTrue(app.buttons["home_floating_add"].waitForExistence(timeout: 20), "Home did not open")
        app.buttons["home_floating_add"].tap()
        let body = app.textViews["editor_body"]
        XCTAssertTrue(body.waitForExistence(timeout: 15), "The new note did not open")
        body.tap()
        app.buttons["editor_tool_link"].tap()
        return body
    }

    private func assertAboveKeyboard(_ controls: [XCUIElement], file: StaticString = #filePath, line: UInt = #line) {
        let keyboard = app.keyboards.firstMatch
        XCTAssertTrue(keyboard.waitForExistence(timeout: 10), "The keyboard is not open", file: file, line: line)
        for control in controls {
            XCTAssertTrue(control.frame.maxY <= keyboard.frame.minY,
                          "\(control.identifier) is under the keyboard", file: file, line: line)
        }
    }
}
