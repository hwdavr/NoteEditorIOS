import XCTest

/// Fixture and control helpers for the US-2 formatting tests.
extension EditorJourneyTestCase {
    static let markedNoteName = "Marked"
    /// The first line of the marked note carries one bold word; the second is plain.
    static let boldWord = "roadmap"

    var markedItem: [String: Any] {
        get throws {
            try noteItem(
                id: noteSyncID, name: Self.markedNoteName,
                content: try markedDocument([
                    [("Discuss ", []), (Self.boldWord, ["bold"]), (" today", [])], [("Second line", [])]
                ]),
                version: 1
            )
        }
    }

    /// A version-1 document whose paragraphs are given as runs of text with marks.
    func markedDocument(_ paragraphs: [[(text: String, marks: [String])]]) throws -> String {
        let blocks: [[String: Any]] = paragraphs.enumerated().map { index, runs in
            [
                "id": "block-\(index + 1)", "type": "paragraph", "checked": false,
                "children": runs.map { ["text": $0.text, "marks": $0.marks] as [String: Any] }
            ]
        }
        let data = try JSONSerialization.data(withJSONObject: ["version": 1, "blocks": blocks], options: [.sortedKeys])
        return String(data: data, encoding: .utf8) ?? ""
    }

    func openMarkedNote(
        patchOutcomes: [String] = ["saved"],
        extraItems: [[String: Any]] = [],
        savedItem: [String: Any]? = nil
    ) throws -> XCUIElement {
        let syncSave = try SharedScenario.load("note-editor-sync-save.json")
        let refetch = try savedItem ?? savedCopy(noteSyncID)
        try launchSaveHome(
            scenario: syncSave, items: [try markedItem] + extraItems,
            refetches: Array(repeating: [refetch], count: savedItem == nil ? 1 : 6),
            patchOutcomes: patchOutcomes
        )
        openHomeNote(containing: Self.markedNoteName)
        let body = app.textViews["editor_body"]
        XCTAssertTrue(body.waitForExistence(timeout: 15), "The production editor body did not appear")
        return body
    }

    /// Double-taps the bold word of the first line, which selects it.
    func selectBoldWord(in body: XCUIElement) {
        body.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: 80, dy: 10)).doubleTap()
    }

    func hasFocus(_ element: XCUIElement) -> Bool { element.value(forKey: "hasKeyboardFocus") as? Bool ?? false }

    func markControl(_ name: String) -> XCUIElement { app.buttons["editor_format_\(name)"] }

}
