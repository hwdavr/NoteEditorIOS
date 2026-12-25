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
        Thread.sleep(forTimeInterval: 1)
        let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        shot.name = "editor-blocks-keyboard"
        shot.lifetime = .keepAlways
        add(shot)
    }

    /// The note of the keyboard frame in the shipped editor.
    private func openBlocksReviewNote() throws -> XCUIElement {
        let rows = [
            ("heading_2", "Scope"), ("bulleted", "Both apps"), ("bulleted", "Shared content rules"),
            ("paragraph", "Notes from Monday are in the shared folder.")
        ]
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
