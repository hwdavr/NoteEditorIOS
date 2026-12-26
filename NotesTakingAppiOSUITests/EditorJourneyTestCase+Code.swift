import XCTest

/// Code-block fixture and control helpers shared by the code journey test classes.
extension EditorJourneyTestCase {
    func paragraph(_ id: String, _ text: String) -> [String: Any] {
        ["id": id, "type": "paragraph", "children": [["text": text, "marks": []]], "checked": false]
    }

    func code(_ id: String, _ text: String) -> [String: Any] {
        ["id": id, "type": "code", "language": "kotlin", "children": [["text": text, "marks": []]], "checked": false]
    }

    func codeItem(_ blocks: [[String: Any]], access: String = "full_access") throws -> [String: Any] {
        let data = try JSONSerialization.data(withJSONObject: ["version": 1, "blocks": blocks], options: [.sortedKeys])
        var item = try noteItem(id: noteSyncID, name: "Snippets",
                                content: try XCTUnwrap(String(bytes: data, encoding: .utf8)), version: 1)
        item["accessRole"] = access
        return item
    }

    func open(
        _ item: [String: Any], refetches: Int = 0, outcomes: [String] = Array(repeating: "saved", count: 6),
        heldPatch: Int? = nil, afterEditor: [NotesStep] = [], arguments: [String] = []
    ) throws {
        try launchSaveHome(scenario: try SharedScenario.load("note-editor-sync-save.json"), items: [item],
                           refetches: Array(repeating: [item], count: refetches), patchOutcomes: outcomes,
                           afterEditor: afterEditor, heldPatch: heldPatch, extraArguments: arguments)
        openHomeNote(containing: "Snippets")
        XCTAssertTrue(app.textFields["editor_title"].appears(within: 15), "The editor did not open")
    }

    var codeField: XCUIElement { app.textViews["code_block_input"] }
    var textField: XCUIElement { app.textViews["editor_body"].firstMatch }

    func waitForSave(containing fragment: String) -> Bool {
        let deadline = Date().addingTimeInterval(20)
        while Date() < deadline {
            if patchReceipts.contains(where: {
                ((try? jsonObject($0.body))?["content"] as? String)?.contains(fragment) == true
            }) { return true }
            Thread.sleep(forTimeInterval: 0.2)
        }
        return false
    }

    /// The keyboard, once the first-use tip of a new device is out of the way.
    func shownKeyboard() -> XCUIElement {
        let keyboard = app.keyboards.firstMatch
        XCTAssertTrue(keyboard.waitForExistence(timeout: 10), "No software keyboard")
        if app.buttons["Continue"].exists { app.buttons["Continue"].tap() }
        XCTAssertTrue(waitForKeyboardSettled(keyboard), "The keyboard did not settle")
        return keyboard
    }

    /// Taps the keys themselves, so the keyboard applies whatever it applies to a person's typing.
    func tapKeys(_ names: [String]) {
        for name in names {
            let key = app.keyboards.keys[name]
            XCTAssertTrue(key.appears(within: 5), "No \(name) key")
            key.tap()
        }
    }

    /// Right of the first line's text, so the cursor lands at its end.
    func tapEndOfFirstLine(_ field: XCUIElement) {
        field.coordinate(withNormalizedOffset: .zero)
            .withOffset(CGVector(dx: min(field.frame.width, 260) - 8, dy: 10)).tap()
    }
}
