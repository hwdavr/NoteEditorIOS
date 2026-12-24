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

    func formulaDocument(
        _ source: String, prefix: String = "Energy is ", suffix: String = " today."
    ) throws -> String {
        let children: [[String: Any]] = [
            ["text": prefix, "marks": []],
            ["type": "formula", "source": source],
            ["text": suffix, "marks": []]
        ]
        let block: [String: Any] = [
            "id": "formula-block", "type": "paragraph", "checked": false, "children": children
        ]
        let data = try JSONSerialization.data(withJSONObject: ["version": 1, "blocks": [block]], options: [.sortedKeys])
        return String(data: data, encoding: .utf8) ?? ""
    }

    func formulaReviewBackgroundDocument() throws -> String {
        try markedDocument([
            [("Discuss ", []), ("roadmap", ["bold"]), (" for the next release.", [])]
        ])
    }

    func formulaTitleReviewDocument() throws -> String {
        try markedDocument([
            [("Discuss roadmap for the next release.", [])],
            [("Confirm priorities and share the updated timeline.", [])]
        ])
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

extension EditorJourneyTestCase {
    /// Waits until the keyboard finished sliding in (its frame is inside the screen), not only until it exists.
    func waitForKeyboardSettled(_ keyboard: XCUIElement, timeout: TimeInterval = 6) -> Bool {
        let deadline = Date().addingTimeInterval(timeout)
        let screenBottom = app.windows.firstMatch.frame.maxY
        var previousFrame: CGRect?
        var stableSamples = 0
        while Date() < deadline {
            if keyboard.exists {
                let frame = keyboard.frame
                if frame.height >= 180, frame.minY <= screenBottom - 180, frame.maxY >= screenBottom - 80 {
                    if let previousFrame, abs(previousFrame.minY - frame.minY) < 1,
                       abs(previousFrame.height - frame.height) < 1 {
                        stableSamples += 1
                    } else {
                        stableSamples = 0
                    }
                    if stableSamples >= 2 { return true }
                } else {
                    stableSamples = 0
                }
                previousFrame = frame
            } else {
                previousFrame = nil
                stableSamples = 0
            }
            Thread.sleep(forTimeInterval: 0.2)
        }
        return false
    }
}
