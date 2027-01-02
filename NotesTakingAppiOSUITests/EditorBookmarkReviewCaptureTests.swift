import XCTest

/// Review captures of the bookmark states that need the real keyboard, and of the scrolled blocks panel
/// (UI_contract.md of web-bookmarks).
final class EditorBookmarkReviewCaptureTests: EditorJourneyTestCase {
    private let intro = "Reference for our next field visit."
    private var address: XCUIElement { app.textFields["bookmark_address"] }

    // state:bookmark-panel web-bookmarks#AC-001
    func testBookmarkPanel() throws {
        try openJournal(bookmarked: false)
        app.buttons["editor_tool_add"].tap()
        let panel = element("basic_blocks_panel")
        XCTAssertTrue(panel.appears(within: 5))
        panel.swipeUp(velocity: .fast)
        XCTAssertTrue(app.buttons["editor_block_web_bookmark"].isHittable)
        keep("bookmark-panel", keyboard: false)
    }

    // state:bookmark-add-empty-keyboard web-bookmarks#AC-002
    func testBookmarkAddEmptyKeyboard() throws {
        try openAddressField()
        XCTAssertFalse(app.buttons["bookmark_save"].isEnabled)
        keep("bookmark-add-empty-keyboard")
    }

    // state:bookmark-address-invalid-keyboard web-bookmarks#AC-018
    func testBookmarkAddressInvalidKeyboard() throws {
        try openAddressField()
        address.typeText("guide.example/field-notes")
        XCTAssertTrue(element("bookmark_validation").appears(within: 5))
        keep("bookmark-address-invalid-keyboard")
    }

    // state:bookmark-body-keyboard web-bookmarks#AC-026
    func testBookmarkBodyKeyboard() throws {
        try openJournal(intro: String(intro.dropLast()), holdsSave: true)
        tapEndOfFirstLine(textField)
        _ = shownKeyboard()
        textField.typeText(".")
        XCTAssertTrue(element("editor_sync_status").appears(within: 10), "No sync status")
        keep("bookmark-body-keyboard")
    }

    // state:bookmark-title-keyboard note-editor#AC-030
    func testBookmarkTitleKeyboard() throws {
        try openJournal(title: "Field journa", holdsSave: true)
        let title = app.textFields["editor_title"]
        title.coordinate(withNormalizedOffset: CGVector(dx: 0.95, dy: 0.5)).tap()
        _ = shownKeyboard()
        title.typeText("l")
        XCTAssertTrue(element("editor_sync_status").appears(within: 10), "No sync status")
        keep("bookmark-title-keyboard")
    }

    private func openAddressField() throws {
        try openJournal(bookmarked: false)
        app.buttons["editor_tool_add"].tap()
        let tile = app.buttons["editor_block_web_bookmark"]
        XCTAssertTrue(tile.appears(within: 5))
        if !tile.isHittable { element("basic_blocks_panel").swipeUp() }
        tile.tap()
        XCTAssertTrue(address.appears(within: 5))
        address.tap()
        _ = shownKeyboard()
    }

    /// The note of the frames; a held first save keeps it "Pending sync".
    private func openJournal(
        title: String = "Field journal", intro: String? = nil, bookmarked: Bool = true, holdsSave: Bool = false
    ) throws {
        var blocks = [paragraph("p1", intro ?? self.intro)]
        if bookmarked {
            blocks.append([
                "id": "b1", "type": "web_bookmark", "url": "https://guide.example/field-notes", "checked": false,
                "description": "A short guide to recording observations outdoors.",
                "children": [["text": "Field notes", "marks": []]]
            ])
        }
        blocks.append(paragraph("p2", "Add trail conditions below."))
        var item = try codeItem(blocks)
        item["name"] = title
        try prepareSaveHome(scenario: try SharedScenario.load("note-editor-sync-save.json"), items: [item],
                            heldPatch: holdsSave ? 0 : nil)
        app.launch()
        openHomeNote(containing: title)
        XCTAssertTrue(app.textFields["editor_title"].appears(within: 15), "The editor did not open")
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
