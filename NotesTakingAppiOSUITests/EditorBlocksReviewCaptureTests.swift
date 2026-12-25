import XCTest

/// Block types in the shipped editor (UI_contract.md of note-editor-blocks): what a screen reader is given, and the
/// review capture of the state with a keyboard.
final class EditorBlocksReviewCaptureTests: EditorJourneyTestCase {
    private func lines(_ type: String) -> XCUIElementQuery {
        app.descendants(matching: .any).matching(identifier: "editor_line_\(type)")
    }

    // state:editor-blocks-keyboard keyboard-open:editor_body note-editor#AC-164 note-editor#AC-165 note-editor#AC-167
    func testEditorBlocksKeyboard() throws {
        let body = try openBlocksReviewNote()
        XCTAssertEqual(lines("heading_2").firstMatch.label, "Heading 2, Scope")
        XCTAssertEqual(lines("bulleted").count, 2)
        // After the last word of the second bullet.
        let second = lines("bulleted").element(boundBy: 1).frame
        app.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: 340, dy: second.midY)).tap()
        let keyboard = app.keyboards.firstMatch
        XCTAssertTrue(keyboard.waitForExistence(timeout: 10))
        body.typeText("\n")
        XCTAssertEqual(lines("bulleted").count, 3)
        XCTAssertTrue(waitForKeyboardSettled(keyboard))
        XCTAssertTrue(app.buttons["editor_tool_add"].frame.maxY <= keyboard.frame.minY)
        Thread.sleep(forTimeInterval: 1)
        let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        shot.name = "editor-blocks-keyboard"
        shot.lifetime = .keepAlways
        add(shot)
    }

    // state:editor-blocks-panel note-editor#AC-160 note-editor#AC-161 note-editor#AC-162 note-editor#AC-187
    func testAddOpensThePanelAndATileChangesTheLine() throws {
        let body = try openBlocksReviewNote()
        // The end of the last line.
        let end = body.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: 340, dy: 150))
        end.tap()
        XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 10))
        let add = app.buttons["editor_tool_add"]
        add.tap()
        let panel = app.descendants(matching: .any)["basic_blocks_panel"]
        XCTAssertTrue(panel.waitForExistence(timeout: 5))
        XCTAssertTrue(app.keyboards.firstMatch.waitForNonExistence(timeout: 5))
        XCTAssertTrue(add.isSelected)

        add.tap()
        XCTAssertTrue(panel.waitForNonExistence(timeout: 5))
        add.tap()
        app.buttons["editor_back"].tap()
        XCTAssertTrue(panel.waitForNonExistence(timeout: 5))
        XCTAssertTrue(body.exists)

        add.tap()
        XCTAssertTrue(app.buttons["editor_block_heading_1"].waitForExistence(timeout: 5))
        app.buttons["editor_block_heading_1"].tap()
        XCTAssertTrue(panel.waitForNonExistence(timeout: 5))
        XCTAssertEqual(lines("heading_1").firstMatch.label,
                       "Heading 1, Notes from Monday are in the shared folder.")

        add.tap()
        panel.swipeUp()
        XCTAssertFalse(app.buttons["editor_block_code"].isEnabled)
    }

    // state:editor-blocks-panel-advanced note-editor#AC-160 note-editor#AC-187
    func testEditorBlocksPanelAdvanced() throws {
        let body = try openBlocksReviewNote([
            ("heading_1", "Goals"), ("paragraph", "Ship the update in January."), ("heading_2", "Scope"),
            ("bulleted", "Both apps"), ("bulleted", "Shared content rules for every block type on each platform"),
            ("heading_3", "Steps"), ("numbered", "Freeze the design"), ("numbered", "Test on a real device"),
            ("heading_4", "From the review"), ("quote", "Keep the note as the writer left it")
        ])
        // As in the frame, the full stop is typed here, so an edit is waiting to sync.
        let quote = lines("quote").firstMatch.frame
        app.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: 340, dy: quote.midY)).tap()
        XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 10))
        body.typeText(".")
        app.buttons["editor_tool_add"].tap()
        let panel = app.descendants(matching: .any)["basic_blocks_panel"]
        XCTAssertTrue(panel.waitForExistence(timeout: 5))
        XCTAssertTrue(app.keyboards.firstMatch.waitForNonExistence(timeout: 5))
        panel.swipeUp(velocity: .fast)
        panel.swipeUp(velocity: .fast)
        XCTAssertTrue(app.buttons["editor_block_pie_chart"].isHittable)
        XCTAssertFalse(app.buttons["editor_block_pie_chart"].isEnabled)
        // Back to the start of the note, as the frame shows it.
        body.swipeDown(velocity: .fast)
        XCTAssertTrue(panel.exists)
        Thread.sleep(forTimeInterval: 1)
        let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        shot.name = "editor-blocks-panel-advanced"
        shot.lifetime = .keepAlways
        add(shot)
    }
}

extension EditorJourneyTestCase {
    /// The note of the keyboard frame in the shipped editor.
    func openBlocksReviewNote(_ rows: [(String, String)] = [
        ("heading_2", "Scope"), ("bulleted", "Both apps"), ("bulleted", "Shared content rules"),
        ("paragraph", "Notes from Monday are in the shared folder.")
    ]) throws -> XCUIElement {
        let blocks: [[String: Any]] = rows.enumerated().map { index, row in
            ["id": "\(index)", "type": row.0, "checked": false, "children": [["text": row.1, "marks": []]]]
        }
        let data = try JSONSerialization.data(withJSONObject: ["version": 1, "blocks": blocks])
        let item = try noteItem(id: noteSyncID, name: "Launch plan",
                                content: try XCTUnwrap(String(bytes: data, encoding: .utf8)), version: 1)
        // The first save is never answered, so the note stays "Pending sync" as in the frame.
        try prepareSaveHome(scenario: try SharedScenario.load("note-editor-sync-save.json"), items: [item],
                            heldPatch: 0)
        app.launch()
        openHomeNote(containing: "Launch plan")
        let body = app.textViews["editor_body"]
        XCTAssertTrue(body.waitForExistence(timeout: 15), "The production editor body did not appear")
        return body
    }
}
