import XCTest

/// Review capture of the checklist state with a keyboard (UI_contract.md of note-editor-checklists).
final class EditorChecklistReviewCaptureTests: EditorJourneyTestCase {
    private var boxes: XCUIElementQuery { app.buttons.matching(identifier: "editor_checkbox") }

    // state:editor-checklist-keyboard note-editor#AC-030 note-editor#AC-144 note-editor#AC-150
    func testEditorChecklistKeyboard() throws {
        let body = try openChecklistReviewNote()
        // After the last word of the third item.
        let third = boxes.element(boundBy: 2).frame
        app.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: 340, dy: third.midY)).tap()
        let keyboard = app.keyboards.firstMatch
        XCTAssertTrue(keyboard.waitForExistence(timeout: 10))
        body.typeText("\n")
        XCTAssertEqual(boxes.count, 4)
        XCTAssertTrue(app.buttons["editor_tool_checklist"].isSelected)
        XCTAssertTrue(waitForKeyboardSettled(keyboard))
        XCTAssertLessThanOrEqual(app.buttons["editor_tool_checklist"].frame.maxY, keyboard.frame.minY)
        Thread.sleep(forTimeInterval: 1)
        let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        shot.name = "editor-checklist-keyboard"
        shot.lifetime = .keepAlways
        add(shot)
    }
}

extension EditorJourneyTestCase {
    /// The note of the checklist frames in the shipped editor.
    func openChecklistReviewNote() throws -> XCUIElement {
        func block(_ id: String, _ text: String, _ type: String = "checkbox", checked: Bool = false,
                   bold: String = "") -> [String: Any] {
            var children: [[String: Any]] = [["text": text, "marks": []]]
            if !bold.isEmpty { children.insert(["text": bold, "marks": ["bold"]], at: 0) }
            return ["id": id, "type": type, "checked": checked, "children": children]
        }
        let blocks = [
            block("1", "Before the release:", "paragraph"),
            block("2", "Confirm the date", checked: true),
            block("3", "Send the draft announcement to the design and support teams for review"),
            block("4", " the demo room", bold: "Book"),
            block("5", "Notes from Monday are in the shared folder.", "paragraph")
        ]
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
