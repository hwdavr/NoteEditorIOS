import XCTest

/// Layout of the block states in the shipped editor, with sizes from the design frames of note-editor-blocks.
final class EditorBlocksJourneyTests: EditorJourneyTestCase {
    private let frameRows: [(String, String)] = [
        ("heading_1", "Goals"), ("paragraph", "Ship the update in January."), ("heading_2", "Scope"),
        ("bulleted", "Both apps"), ("bulleted", "Shared content rules"),
        ("heading_3", "Steps"), ("numbered", "Freeze the design"), ("numbered", "Test on a real device"),
        ("heading_4", "From the review"), ("quote", "Keep the note as the writer left it.")
    ]

    private func lines(_ type: String) -> XCUIElementQuery {
        app.descendants(matching: .any).matching(identifier: "editor_line_\(type)")
    }

    private func assertRows(_ type: String, apart distance: CGFloat) {
        XCTAssertEqual(lines(type).count, 2)
        let first = lines(type).element(boundBy: 0).frame
        let second = lines(type).element(boundBy: 1).frame
        XCTAssertEqual(second.minY - first.minY, distance, accuracy: 4, "\(type) rows")
    }

    private func openPanel() -> XCUIElement {
        app.buttons["editor_tool_add"].tap()
        let panel = app.descendants(matching: .any)["basic_blocks_panel"]
        XCTAssertTrue(panel.appears(within: 5))
        return panel
    }

    // state:editor-blocks-ready note-editor#AC-164 note-editor#AC-165 note-editor#AC-166
    func testTypedLinesStandInTheRowsOfTheFrame() throws {
        let body = try openBlocksReviewNote(frameRows)
        assertRows("bulleted", apart: 32)
        assertRows("numbered", apart: 32)
        let tops = ["heading_1", "heading_2", "heading_3", "heading_4", "quote"].map {
            lines($0).firstMatch.frame.minY
        }
        XCTAssertEqual(tops, tops.sorted())
        XCTAssertGreaterThanOrEqual(tops[0], body.frame.minY - 4)
        XCTAssertTrue(app.buttons["editor_tool_add"].isEnabled)
    }

    // state:editor-blocks-more note-editor#AC-166 note-editor#AC-174 note-editor#AC-175
    func testCheckboxesAndToggleArrowsKeepTheirTargets() throws {
        _ = try openBlocksReviewNote([
            ("checkbox", "Confirm the date"), ("checkbox", "Book the demo room"), ("toggle", "Open questions"),
            ("paragraph", "Who writes the release notes?"), ("toggle", "Last year's notes")
        ])
        let arrows = app.buttons.matching(identifier: "editor_toggle")
        XCTAssertEqual(arrows.count, 2)
        for index in 0..<2 {
            XCTAssertEqual(arrows.element(boundBy: index).frame.width, 44, accuracy: 1)
            XCTAssertEqual(arrows.element(boundBy: index).frame.height, 32, accuracy: 1)
        }
        let boxes = app.buttons.matching(identifier: "editor_checkbox")
        XCTAssertEqual(boxes.element(boundBy: 1).frame.minY - boxes.element(boundBy: 0).frame.minY, 32, accuracy: 4)
    }

    // state:editor-blocks-keyboard note-editor#AC-164 note-editor#AC-167
    func testTypedLinesAndTheToolbarStayInViewWithTheKeyboard() throws {
        _ = try openBlocksReviewNote()
        let second = lines("bulleted").element(boundBy: 1).frame
        app.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: 340, dy: second.midY)).tap()
        let keyboard = app.keyboards.firstMatch
        XCTAssertTrue(keyboard.waitForExistence(timeout: 10))
        XCTAssertTrue(waitForKeyboardSettled(keyboard))
        assertRows("bulleted", apart: 32)
        XCTAssertTrue(lines("bulleted").element(boundBy: 1).frame.maxY <= keyboard.frame.minY)
        XCTAssertTrue(app.buttons["editor_tool_add"].frame.maxY <= keyboard.frame.minY)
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
        XCTAssertTrue(app.buttons["editor_block_code"].isEnabled, "Code is an advanced block that works")
        XCTAssertTrue(app.buttons["editor_block_mermaid"].isEnabled, "Mermaid is an advanced block that works")
        XCTAssertTrue(app.buttons["editor_block_web_bookmark"].isEnabled, "Web bookmark is a block that works")
    }

    // state:editor-blocks-panel note-editor#AC-160 note-editor#AC-161 document-blocks#AC-001
    func testThePanelHasTwoColumnsOfTiles() throws {
        _ = try openBlocksReviewNote(frameRows)
        let panel = openPanel()
        XCTAssertEqual(panel.frame.height, 304, accuracy: 4)
        let text = app.buttons["editor_block_text"].frame
        let heading = app.buttons["editor_block_heading_1"].frame
        let below = app.buttons["editor_block_heading_2"].frame
        XCTAssertEqual(text.width, 175, accuracy: 4)
        XCTAssertEqual(text.height, 48, accuracy: 2)
        XCTAssertEqual(heading.minX - text.maxX, 8, accuracy: 1)
        XCTAssertEqual(below.minY - text.maxY, 8, accuracy: 1)
        XCTAssertTrue(app.buttons["editor_tool_add"].frame.maxY <= panel.frame.minY)
    }

    // state:editor-blocks-panel-advanced note-editor#AC-160 note-editor#AC-187 document-blocks#AC-001
    func testTheScrolledPanelShowsDisabledAdvancedBlocks() throws {
        _ = try openBlocksReviewNote(frameRows)
        let panel = openPanel()
        panel.swipeUp(velocity: .fast)
        panel.swipeUp(velocity: .fast)
        XCTAssertEqual(app.buttons["editor_block_quote"].frame.width, 358, accuracy: 4)
        XCTAssertTrue(app.buttons["editor_block_code"].isEnabled, "Code is an advanced block that works")
        XCTAssertTrue(app.buttons["editor_block_mermaid"].isEnabled, "Mermaid is an advanced block that works")
        XCTAssertTrue(app.buttons["editor_block_web_bookmark"].isEnabled, "Web bookmark is a block that works")
        for name in ["bar_chart", "line_chart", "pie_chart"] {
            XCTAssertFalse(app.buttons["editor_block_\(name)"].isEnabled, name)
        }
    }

    // state:editor-blocks-readonly note-editor#AC-175
    func testAReadOnlyNoteShowsItsBlocksWithEveryToolDisabled() throws {
        var item = try noteItem(id: noteSyncID, name: "Launch plan", content: """
        {"version":1,"blocks":[{"id":"1","type":"checkbox","checked":false,"children":[{"text":"Book","marks":[]}]},\
        {"id":"2","type":"toggle","checked":false,"expanded":false,"children":[{"text":"Last year","marks":[]}]}]}
        """, version: 1)
        item["accessRole"] = "read_only"
        try prepareSaveHome(scenario: try SharedScenario.load("note-editor-sync-save.json"), items: [item],
                            heldPatch: 0)
        app.launch()
        openHomeNote(containing: "Launch plan")
        XCTAssertTrue(app.textViews["editor_body"].appears(within: 15))
        XCTAssertFalse(app.buttons["editor_checkbox"].isEnabled)
        XCTAssertTrue(app.buttons["editor_toggle"].isEnabled)
        assertToolbarDisabled()
    }
}
