import XCTest

/// Diagrams in the shipped app: adding, filling, saving and recovering them, their options and the real keyboard.
final class EditorMermaidJourneyTests: EditorJourneyTestCase {
    private var sourceField: XCUIElement { app.textViews["mermaid_source"] }
    private let flowchart = "flowchart TD\nA[Start]\nB[Finish]\nA --> B"

    private func diagram(_ id: String, _ text: String) -> [String: Any] {
        ["id": id, "type": "mermaid", "children": [["text": text, "marks": []]], "checked": false]
    }

    // state:mermaid-source-empty-keyboard state:mermaid-template-confirm mermaid-diagrams#AC-001
    // mermaid-diagrams#AC-002 mermaid-diagrams#AC-007 mermaid-diagrams#AC-014 mermaid-diagrams#AC-030
    // mermaid-diagrams#AC-031 mermaid-diagrams#AC-032 note-editor#AC-029 note-editor#AC-030 note-editor#AC-041
    // note-editor#AC-163 keyboard-open:mermaid_source keyboard-dismiss:mermaid_source
    func testADiagramIsAddedFilledSavedAndReopened() throws {
        try open(try codeItem([paragraph("p1", "Intro")]))
        tapEndOfFirstLine(textField)
        _ = shownKeyboard()

        app.buttons["editor_tool_add"].tap()
        let tile = app.buttons["editor_block_mermaid"]
        XCTAssertTrue(tile.appears(within: 5))
        XCTAssertTrue(tile.isEnabled, "The Mermaid tile is off")
        tile.tap()

        XCTAssertTrue(sourceField.appears(within: 5), "No diagram card")
        let keyboard = shownKeyboard()
        XCTAssertTrue(sourceField.frame.maxY <= keyboard.frame.minY, "The keyboard covers the source")
        XCTAssertTrue(app.buttons["editor_tool_undo"].frame.maxY <= keyboard.frame.minY, "No toolbar above it")
        XCTAssertFalse(app.buttons["editor_tool_add"].isEnabled, "Add is on inside a diagram")

        app.buttons["mermaid_template_flowchart"].tap()
        XCTAssertEqual(sourceField.value as? String, flowchart)
        XCTAssertTrue(waitForSave(containing: "\"type\":\"mermaid\""), "It was not saved as a diagram")

        sourceField.typeText("\nB --> A")
        app.buttons["mermaid_template_state"].tap()
        XCTAssertTrue(app.buttons["mermaid_template_cancel"].appears(within: 5), "No confirmation")
        app.buttons["mermaid_template_cancel"].tap()
        XCTAssertEqual(sourceField.value as? String, flowchart + "\nB --> A", "Cancel changed the source")

        app.buttons["mermaid_template_sequence"].tap()
        XCTAssertTrue(app.buttons["mermaid_template_replace"].appears(within: 5), "No confirmation")
        app.buttons["mermaid_template_replace"].tap()
        XCTAssertEqual(sourceField.value as? String, "sequenceDiagram\nparticipant A\nparticipant B\nA->>B: Hello")
        app.buttons["editor_tool_undo"].tap()
        XCTAssertEqual(sourceField.value as? String, flowchart + "\nB --> A", "Undo did not bring it back")

        XCTAssertTrue(waitForSave(containing: "B --> A"), "The typed source was never saved")
        app.buttons["editor_back"].tap()
        XCTAssertTrue(app.buttons["home_floating_add"].appears(within: 15), "Back did not return to Home")
        try reopenWhatTheServerStored(expecting: flowchart + "\nB --> A")
    }

    /// A new launch that is served the content the app last sent, so nothing local can stand in for it.
    private func reopenWhatTheServerStored(expecting source: String) throws {
        let sent = patchReceipts.compactMap { (try? jsonObject($0.body))?["content"] as? String }
        let content = try XCTUnwrap(sent.last, "Nothing was sent")
        app.terminate()
        XCTAssertEqual(app.state, XCUIApplication.State.notRunning, "The first launch is still running")
        var item = try noteItem(id: noteSyncID, name: "Snippets", content: content, version: 1)
        item["accessRole"] = "full_access"
        try open(item)
        XCTAssertTrue(sourceField.appears(within: 15), "The stored note lost its diagram")
        XCTAssertEqual(sourceField.value as? String, source)
        XCTAssertEqual(textField.value as? String, "Intro")
    }

    // state:mermaid-options state:mermaid-options-empty mermaid-diagrams#AC-018 mermaid-diagrams#AC-019
    // mermaid-diagrams#AC-020
    func testOptionsCopyTheSourceAndDeleteTheDiagram() throws {
        try open(try codeItem([paragraph("p1", "Intro"), diagram("m1", flowchart), diagram("m2", "")]))
        XCTAssertTrue(sourceField.appears(within: 10))

        app.buttons.matching(identifier: "mermaid_more").element(boundBy: 1).tap()
        XCTAssertTrue(app.buttons["mermaid_option_copy"].appears(within: 5))
        XCTAssertFalse(app.buttons["mermaid_option_copy"].isEnabled, "Copy is offered on an empty diagram")
        XCTAssertTrue(app.buttons["mermaid_option_delete"].isEnabled)
        app.buttons["mermaid_option_delete"].tap()
        XCTAssertEqual(app.textViews.matching(identifier: "mermaid_source").count, 1, "The diagram is still there")

        app.buttons["mermaid_more"].tap()
        app.buttons["mermaid_option_copy"].tap()
        XCTAssertTrue(element("code_copied").appears(within: 5), "Copied is not shown")
        app.buttons["mermaid_more"].tap()
        XCTAssertTrue(app.buttons["mermaid_option_delete"].appears(within: 5))
        app.buttons["mermaid_option_delete"].tap()
        XCTAssertFalse(sourceField.appears(within: 1), "The diagram is still there")
        app.buttons["editor_tool_undo"].tap()
        XCTAssertTrue(sourceField.appears(within: 5), "Undo did not bring the diagram back")
        XCTAssertEqual(sourceField.value as? String, flowchart)
    }

    // mermaid-diagrams#AC-008 mermaid-diagrams#AC-021 mermaid-diagrams#AC-034 mermaid-diagrams#AC-035
    func testADiagramDraftSurvivesLeavingAndRestart() throws {
        try open(try codeItem([paragraph("p1", "Intro"), diagram("m1", "a")]), refetches: 3, outcomes: ["saved"],
                 heldPatch: 0)
        tapEndOfFirstLine(sourceField)
        _ = shownKeyboard()
        sourceField.typeText("bc")
        XCTAssertTrue(waitForReceipt("PATCH", path: "/v1/notes/\(noteSyncID)"), "The edit was never sent")
        app.buttons["editor_back"].tap()
        XCTAssertTrue(app.buttons["home_floating_add"].appears(within: 15), "Back did not return to Home")

        app.terminate()
        app.launchArguments = ["-UITesting", "-UITestAPIBaseURL", fixture.baseURL.absoluteString,
                               LoopbackFixtureServer.scenarioArgument, Self.saveScenario]
        fixture.configure(for: app.launchArguments)
        app.launch()
        XCTAssertTrue(app.buttons["home_floating_add"].appears(within: 20), "Home did not open again")
        openHomeNote(containing: "Snippets")

        XCTAssertTrue(sourceField.appears(within: 15), "The draft lost its diagram")
        XCTAssertEqual(sourceField.value as? String, "abc")
        XCTAssertEqual(textField.value as? String, "Intro")
    }

    // state:mermaid-conflict-draft mermaid-diagrams#AC-009 mermaid-diagrams#AC-022
    func testAConflictingDraftShowsItsDiagramSourceToCopyOnly() throws {
        try open(try codeItem([paragraph("p1", "Intro"), diagram("m1", "a")]), outcomes: ["conflict"], heldPatch: 0,
                 afterEditor: [try latestStep()])
        tapEndOfFirstLine(sourceField)
        _ = shownKeyboard()
        sourceField.typeText("bc")
        XCTAssertTrue(waitForReceipt("PATCH", path: "/v1/notes/\(noteSyncID)"), "The edit was never sent")
        fixture.releaseHeldResponses()

        XCTAssertTrue(app.buttons["editor_view_draft"].appears(within: 15), "No conflict dialog")
        app.buttons["editor_view_draft"].tap()
        let kept = app.textViews["mermaid_draft_source"]
        XCTAssertTrue(kept.appears(within: 10), "The draft view has no diagram source")
        XCTAssertEqual(kept.value as? String, "abc")
        XCTAssertFalse(app.buttons["mermaid_more"].exists, "A kept draft can be changed")
        XCTAssertFalse(app.buttons["mermaid_template_flowchart"].exists, "A kept draft offers a starter")
        app.buttons["mermaid_draft_copy"].tap()
        XCTAssertTrue(element("code_copied").appears(within: 5), "Copied is not shown")
    }
}
