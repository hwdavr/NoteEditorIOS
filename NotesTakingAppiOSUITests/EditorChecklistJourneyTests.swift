import XCTest

/// Checklist items in the shipped app with the real keyboard and a loopback server.
final class EditorChecklistJourneyTests: EditorJourneyTestCase {
    private var tool: XCUIElement { app.buttons["editor_tool_checklist"] }
    private var boxes: XCUIElementQuery { app.buttons.matching(identifier: "editor_checkbox") }

    // note-editor#AC-029 note-editor#AC-142 note-editor#AC-144 note-editor#AC-145 note-editor#AC-150
    // note-editor#AC-151 note-editor#AC-152 note-editor#AC-156 state:editor-checklist-keyboard
    /// Turn a line into an item, tick it without the keyboard, continue and end the list, and save it.
    func testMakeAChecklistTickItAndSave() throws {
        let body = try openNote(try noteItem(
            id: noteSyncID, name: "Draft", content: try paragraphDocument([("block-1", "Milk")]), version: 1
        ))
        XCTAssertTrue(tool.isEnabled)
        body.coordinate(withNormalizedOffset: CGVector(dx: 0.9, dy: 0.05)).tap()
        XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 10))
        tool.tap()
        XCTAssertTrue(boxes.firstMatch.waitForExistence(timeout: 5), "No checkbox appeared")
        XCTAssertTrue(tool.isSelected, "The tool is not active in an item")

        body.typeText("\n")
        body.typeText("Eggs")
        XCTAssertEqual(boxes.count, 2)
        body.typeText("\n")
        XCTAssertEqual(boxes.count, 3)
        // The cursor is in a blank item with the keyboard open: every item and the tool stay in view.
        let keyboard = app.keyboards.firstMatch
        XCTAssertTrue(waitForKeyboardSettled(keyboard))
        XCTAssertTrue(tool.isSelected, "The tool is not active in a blank item")
        for control in (0..<3).map({ boxes.element(boundBy: $0) }) + [tool] {
            XCTAssertLessThanOrEqual(control.frame.maxY, keyboard.frame.minY, "A control is under the keyboard")
        }
        body.typeText("\n")
        XCTAssertEqual(boxes.count, 2, "Enter in a blank item did not end the list")
        XCTAssertTrue(
            XCTWaiter.wait(for: [XCTNSPredicateExpectation(
                predicate: NSPredicate(format: "value == %@ AND selected == NO", "inactive"), object: tool
            )], timeout: 5) == .completed,
            "The tool stayed active on a plain line: \(String(describing: tool.value)), selected \(tool.isSelected)"
        )
        XCTAssertEqual(body.value as? String, "Milk\nEggs\n")

        boxes.element(boundBy: 0).tap()
        XCTAssertTrue(app.keyboards.firstMatch.exists, "Ticking closed the keyboard")
        XCTAssertEqual(try lines(waitingFor: ["checkbox:true", "checkbox:false", "paragraph:false"]),
                       ["checkbox:true", "checkbox:false", "paragraph:false"])
    }

    // note-editor#AC-145 note-editor#AC-152 note-editor#AC-157
    /// Ticking does not open the keyboard, and Backspace before the note's first character ends the first item.
    func testTickWithoutTheKeyboardAndBackspaceAtTheStart() throws {
        let body = try openNote(try checklistItem())
        XCTAssertEqual(boxes.count, 2)
        boxes.element(boundBy: 0).tap()
        XCTAssertFalse(app.keyboards.firstMatch.waitForExistence(timeout: 2), "Ticking opened the keyboard")
        XCTAssertEqual(try lines(waitingFor: ["checkbox:true", "checkbox:true"]), ["checkbox:true", "checkbox:true"])

        // The left half of the first letter.
        body.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: 29, dy: 16)).tap()
        XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 10))
        body.typeText(XCUIKeyboardKey.delete.rawValue)
        XCTAssertEqual(body.value as? String, "Milk\nEggs")
        XCTAssertEqual(boxes.count, 1, "Backspace did not end the first item")
    }

    // state:editor-checklist-ready note-editor#AC-145 note-editor#AC-149
    func testItemsStandInRowsOf32BesideTheirText() throws {
        let body = try openChecklistReviewNote()
        XCTAssertEqual(boxes.count, 3)
        let frames = (0..<3).map { boxes.element(boundBy: $0).frame }
        for frame in frames {
            XCTAssertEqual(frame.minX, 0, accuracy: 1)
            XCTAssertEqual(frame.width, 44, accuracy: 1)
            XCTAssertEqual(frame.height, 32, accuracy: 1)
        }
        // From the design's layout: one row, then the wrapped item with one line more.
        XCTAssertEqual(frames[1].minY - frames[0].minY, 32, accuracy: 4)
        XCTAssertEqual(frames[2].minY - frames[1].minY, 53, accuracy: 4)
        XCTAssertEqual(frames[0].minY - body.frame.minY, 21, accuracy: 4)
        XCTAssertEqual(boxes.element(boundBy: 0).label, "Confirm the date")
        XCTAssertEqual(boxes.element(boundBy: 0).value as? String, "Checkbox, ticked")
        XCTAssertEqual(boxes.element(boundBy: 1).value as? String, "Checkbox, not ticked")
        XCTAssertTrue(app.buttons["editor_tool_checklist"].isEnabled)
    }

    // state:editor-checklist-readonly note-editor#AC-148 note-editor#AC-149
    func testReadOnlyCheckboxesAreShownAndDisabled() throws {
        var item = try checklistItem()
        item["accessRole"] = "read_only"
        _ = try openNote(item)
        XCTAssertEqual(boxes.count, 2)
        for index in 0..<2 { XCTAssertFalse(boxes.element(boundBy: index).isEnabled) }
        boxes.element(boundBy: 0).tap()
        XCTAssertTrue(patchReceipts.isEmpty, "A read-only checkbox changed the note")
        assertToolbarDisabled()
    }

    private func checklistItem() throws -> [String: Any] {
        let blocks: [[String: Any]] = [("block-1", "Milk", false), ("block-2", "Eggs", true)].map {
            ["id": $0.0, "type": "checkbox", "checked": $0.2, "children": [["text": $0.1, "marks": []]]]
        }
        let data = try JSONSerialization.data(withJSONObject: ["version": 1, "blocks": blocks])
        return try noteItem(
            id: noteSyncID, name: "Draft", content: try XCTUnwrap(String(bytes: data, encoding: .utf8)), version: 1
        )
    }

    private func openNote(_ item: [String: Any]) throws -> XCUIElement {
        let syncSave = try SharedScenario.load("note-editor-sync-save.json")
        try launchSaveHome(
            scenario: syncSave, items: [item], patchOutcomes: Array(repeating: "saved", count: 8)
        )
        openHomeNote(containing: "Draft")
        let body = app.textViews["editor_body"]
        XCTAssertTrue(body.waitForExistence(timeout: 15), "The production editor body did not appear")
        return body
    }

    /// The lines of the last save as `type:checked`, once they are `expected` or the wait is over.
    private func lines(waitingFor expected: [String]) throws -> [String] {
        var found: [String] = []
        let deadline = Date().addingTimeInterval(15)
        while Date() < deadline {
            if let body = patchReceipts.last?.body {
                let document = try jsonObject(try jsonObject(body)["content"] as? String)
                found = (document["blocks"] as? [[String: Any]] ?? []).map {
                    "\($0["type"] as? String ?? "?"):\($0["checked"] as? Bool ?? false)"
                }
                if found == expected { return found }
            }
            Thread.sleep(forTimeInterval: 0.2)
        }
        return found
    }
}
