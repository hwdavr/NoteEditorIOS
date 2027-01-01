import XCTest

/// Review captures of the diagram states that need the real keyboard, and of the scrolled blocks panel
/// (UI_contract.md of mermaid-diagrams).
final class EditorMermaidReviewCaptureTests: EditorJourneyTestCase {
    private var sourceField: XCUIElement { app.textViews["mermaid_source"] }
    private let flowchart = "flowchart TD\nA[Start]\nB[Finish]\nA --> B"

    // state:mermaid-panel mermaid-diagrams#AC-001
    func testMermaidPanel() throws {
        try openLaunchPlan()
        editForPendingSync()
        app.buttons["editor_tool_add"].tap()
        let panel = element("basic_blocks_panel")
        XCTAssertTrue(panel.appears(within: 5))
        panel.swipeUp(velocity: .fast)
        XCTAssertTrue(app.buttons["editor_block_mermaid"].isHittable)
        keep("mermaid-panel", keyboard: false)
    }

    // state:mermaid-source-keyboard mermaid-diagrams#AC-030
    func testMermaidSourceKeyboard() throws {
        try openDiagramNote("flowchart TD\nA[Start]\nB[Finish]\nA --> ")
        let frame = sourceField.frame
        app.coordinate(withNormalizedOffset: .zero)
            .withOffset(CGVector(dx: frame.maxX - 8, dy: frame.maxY - 10)).tap()
        _ = shownKeyboard()
        sourceField.typeText("B")
        assertAbove(sourceField, "editor_tool_undo")
        keep("mermaid-source-keyboard")
    }

    // state:mermaid-source-empty-keyboard mermaid-diagrams#AC-001
    func testMermaidSourceEmptyKeyboard() throws {
        try openDiagramNote("")
        editForPendingSync()
        sourceField.tap()
        _ = shownKeyboard()
        sourceField.typeText("a" + XCUIKeyboardKey.delete.rawValue)
        assertAbove(sourceField, "editor_tool_undo")
        keep("mermaid-source-empty-keyboard")
    }

    // state:mermaid-body-keyboard mermaid-diagrams#AC-002
    func testMermaidBodyKeyboard() throws {
        try openDiagramNote(flowchart, overview: "Diagram overvie")
        tapEndOfFirstLine(textField)
        _ = shownKeyboard()
        textField.typeText("w")
        assertAbove(textField, "editor_tool_add")
        keep("mermaid-body-keyboard")
    }

    // state:mermaid-title-keyboard mermaid-diagrams#AC-002
    func testMermaidTitleKeyboard() throws {
        try openDiagramNote(flowchart, title: "Build note")
        let title = app.textFields["editor_title"]
        title.coordinate(withNormalizedOffset: CGVector(dx: 0.95, dy: 0.5)).tap()
        _ = shownKeyboard()
        title.typeText("s")
        XCTAssertEqual(title.value as? String, "Build notes")
        XCTAssertFalse(app.buttons["editor_tool_undo"].exists, "The toolbar stays over a focused title")
        keep("mermaid-title-keyboard")
    }

    /// A diagram between two lines of text, whose first save is never answered so the note stays "Pending sync".
    private func openDiagramNote(
        _ source: String, title: String = "Build notes", overview: String = "Diagram overview"
    ) throws {
        let diagram: [String: Any] = [
            "id": "m1", "type": "mermaid", "children": [["text": source, "marks": []]], "checked": false
        ]
        var item = try codeItem([
            paragraph("p1", overview), diagram, paragraph("p2", "Continue your notes here.")
        ])
        item["name"] = title
        try prepareSaveHome(scenario: try SharedScenario.load("note-editor-sync-save.json"), items: [item],
                            heldPatch: 0)
        app.launch()
        openHomeNote(containing: title)
        XCTAssertTrue(sourceField.appears(within: 15), "The diagram did not open")
    }

    /// The note of the panel's frame.
    private func openLaunchPlan() throws {
        let rows = [
            ("heading_1", "Goals"), ("paragraph", "Ship the update in January."), ("heading_2", "Scope"),
            ("bulleted", "Both apps"), ("bulleted", "Shared content rules for every block type on each platform"),
            ("heading_3", "Steps"), ("numbered", "Freeze the design"), ("numbered", "Test on a real device"),
            ("heading_4", "From the review"), ("quote", "Keep the note as the writer left it.")
        ]
        var item = try codeItem(rows.enumerated().map { index, row in
            ["id": "\(index)", "type": row.0, "checked": false, "children": [["text": row.1, "marks": []]]]
        })
        item["name"] = "Launch plan"
        try prepareSaveHome(scenario: try SharedScenario.load("note-editor-sync-save.json"), items: [item],
                            heldPatch: 0)
        app.launch()
        openHomeNote(containing: "Launch plan")
        XCTAssertTrue(textField.appears(within: 15), "The note did not open")
    }

    /// A space at the end of the first line: nothing visible changes, and the note waits to sync as in the frames.
    private func editForPendingSync() {
        tapEndOfFirstLine(textField)
        _ = shownKeyboard()
        textField.typeText(" ")
        XCTAssertTrue(element("editor_sync_status").appears(within: 10), "No sync status")
    }

    private func assertAbove(_ field: XCUIElement, _ tool: String) {
        let keyboard = app.keyboards.firstMatch
        XCTAssertTrue(waitForKeyboardSettled(keyboard))
        XCTAssertLessThanOrEqual(field.frame.maxY, keyboard.frame.minY, "The keyboard covers the field")
        XCTAssertLessThanOrEqual(app.buttons[tool].frame.maxY, keyboard.frame.minY, "No toolbar above it")
    }

    private func keep(_ name: String, keyboard: Bool = true) {
        if keyboard { XCTAssertTrue(waitForKeyboardSettled(app.keyboards.firstMatch)) }
        Thread.sleep(forTimeInterval: 1)
        let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        shot.name = name
        shot.lifetime = .keepAlways
        add(shot)
    }
}
