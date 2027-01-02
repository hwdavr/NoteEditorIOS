import XCTest

/// Web bookmarks in the shipped app: the saved blocks over the real client, the keyboard, an interrupted address and
/// the handoff to the system browser.
final class BookmarkJourneyTests: EditorJourneyTestCase {
    private var address: XCUIElement { app.textFields["bookmark_address"] }
    private var card: XCUIElement { app.descendants(matching: .any)["bookmark_block"].firstMatch }

    private func bookmark(_ id: String, _ url: String) -> [String: Any] {
        ["id": id, "type": "web_bookmark", "url": url, "description": "", "checked": false,
         "children": [["text": "Guide", "marks": []]]]
    }

    private struct SharedClient {
        let blocks: [[String: Any]]
        let edited: String
        let expected: [String]
    }

    private func sharedClient(_ file: String) throws -> SharedClient {
        let client = try XCTUnwrap(try SharedScenario.load(file).json["client"] as? [String: Any])
        let item = try XCTUnwrap(client["item"] as? [String: Any])
        let content = try jsonObject(item["content"] as? String)
        return SharedClient(blocks: try XCTUnwrap(content["blocks"] as? [[String: Any]]),
                            edited: try XCTUnwrap(client["editedFirstLine"] as? String),
                            expected: try XCTUnwrap(client["expectedBlocks"] as? [String]))
    }

    private func described(_ content: String?) throws -> [String] {
        let blocks = try XCTUnwrap(try jsonObject(content)["blocks"] as? [[String: Any]])
        return blocks.map { block in
            let type = block["type"] as? String ?? ""
            let id = block["id"] as? String ?? ""
            let text = (block["children"] as? [[String: Any]])?.compactMap { $0["text"] as? String }.joined() ?? ""
            guard type == "web_bookmark" else { return "\(type):\(id):\(text)" }
            return [type, id, block["url"] as? String ?? "", text, block["description"] as? String ?? ""]
                .joined(separator: ":")
        }
    }

    private func lastSentContent() -> String? {
        patchReceipts.last.flatMap { (try? jsonObject($0.body))?["content"] as? String }
    }

    private func openAddressSheet() {
        app.buttons["editor_tool_add"].tap()
        let tile = app.buttons["editor_block_web_bookmark"]
        XCTAssertTrue(tile.appears(within: 5), "No Web bookmark tile")
        if !tile.isHittable { app.descendants(matching: .any)["basic_blocks_panel"].swipeUp() }
        tile.tap()
        XCTAssertTrue(address.appears(within: 5), "The address sheet did not open")
    }

    private func typeAddress(_ text: String) {
        address.tap()
        XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 10), "No software keyboard")
        address.typeText(text)
    }

    /// TC-US-1-05. web-bookmarks#FR-009 web-bookmarks#AC-019 web-bookmarks#AC-027 note-editor#AC-041 intent#SC-001
    func testAnEditBesideSharedBookmarksSendsEveryOneUnchanged() throws {
        let shared = try sharedClient("web-bookmarks.json")
        try open(try codeItem(shared.blocks))
        XCTAssertTrue(card.appears(within: 10))
        XCTAssertEqual(app.descendants(matching: .any).matching(identifier: "bookmark_block").count, 2)

        tapEndOfFirstLine(textField)
        _ = shownKeyboard()
        textField.typeText(String(shared.edited.dropFirst("Before".count)))

        XCTAssertTrue(waitForSave(containing: shared.edited))
        XCTAssertEqual(try described(lastSentContent()), shared.expected)
    }

    /// TC-US-1-07. web-bookmarks#AC-005 note-editor#AC-160 note-editor#AC-188
    /// state:bookmark-add-empty-keyboard keyboard-open:bookmark_address keyboard-dismiss:bookmark_address
    func testTheAddressSheetStaysAboveTheRealKeyboard() throws {
        try open(try codeItem([paragraph("p1", "Before")]))
        openAddressSheet()
        XCTAssertFalse(app.keyboards.firstMatch.exists, "The field must not take focus by itself")

        address.tap()
        let keyboard = shownKeyboard()
        let save = app.buttons["bookmark_save"]
        XCTAssertFalse(save.isEnabled)
        // XCUITest's keyboard frame starts below the system's strip on top of the keys, which belongs to the keyboard.
        let gap = keyboard.frame.minY - save.frame.maxY
        XCTAssertTrue((12...(12 + Self.predictiveBarHeight)).contains(gap), "Save is \(gap) pt above the keys")
        XCTAssertTrue(address.frame.maxY <= save.frame.minY && save.frame.maxY <= keyboard.frame.minY,
                      "The field or Save is under the keyboard")

        address.typeText("\n")
        XCTAssertTrue(keyboard.waitForNonExistence(timeout: 5), "The keyboard did not leave")
        XCTAssertTrue(address.exists, "Dismissing the keyboard closed the sheet")

        typeAddress("https://example.com\n")
        XCTAssertTrue(card.appears(within: 5), "Done did not save the address")
        XCTAssertTrue(app.buttons["bookmark_more"].exists)
    }

    /// web-bookmarks#AC-018
    /// state:bookmark-address-invalid-keyboard
    func testAnInvalidAddressMessageStaysAboveTheRealKeyboard() throws {
        try open(try codeItem([paragraph("p1", "Before")]))
        openAddressSheet()
        address.tap()
        let keyboard = shownKeyboard()
        address.typeText("guide.example")

        let save = app.buttons["bookmark_save"]
        let validation = app.descendants(matching: .any)["bookmark_validation"]
        XCTAssertTrue(validation.appears(within: 5), "No message for an invalid address")
        XCTAssertTrue(address.frame.maxY <= validation.frame.minY && validation.frame.maxY <= save.frame.minY)
        XCTAssertTrue(save.frame.maxY <= keyboard.frame.minY, "Save is under the keyboard")
        XCTAssertFalse(save.isEnabled)
    }

    /// note-editor#AC-041
    /// state:bookmark-body-keyboard keyboard-open:editor_body keyboard-dismiss:editor_body
    func testTheToolbarStaysAboveTheRealBodyKeyboard() throws {
        try open(try codeItem([paragraph("p1", "Before")]))

        textField.tap()
        let bodyKeyboard = app.keyboards.firstMatch
        XCTAssertTrue(bodyKeyboard.waitForExistence(timeout: 10), "No software keyboard")
        XCTAssertTrue(waitForKeyboardSettled(bodyKeyboard), "The keyboard did not settle")
        let add = app.buttons["editor_tool_add"]
        XCTAssertTrue(textField.frame.minY < bodyKeyboard.frame.minY, "The body is under the keyboard")
        XCTAssertTrue(add.frame.maxY <= bodyKeyboard.frame.minY, "No toolbar above the keyboard")
        // Drag from the body down across the keyboard, which dismisses it.
        textField.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.3)).press(
            forDuration: 0.1, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.97))
        )
        XCTAssertTrue(bodyKeyboard.waitForNonExistence(timeout: 10), "The body keyboard stayed open")
        XCTAssertTrue(add.appears(within: 5) && add.frame.maxY <= app.frame.maxY, "The toolbar did not return")
    }

    /// note-editor#AC-030
    /// state:bookmark-title-keyboard keyboard-open:editor_title keyboard-dismiss:editor_title
    func testTheTitleStaysAboveTheRealKeyboard() throws {
        try open(try codeItem([paragraph("p1", "Before")]))

        let title = app.textFields["editor_title"]
        title.tap()
        let titleKeyboard = app.keyboards.firstMatch
        XCTAssertTrue(titleKeyboard.waitForExistence(timeout: 10), "No software keyboard")
        XCTAssertTrue(waitForKeyboardSettled(titleKeyboard), "The keyboard did not settle")
        let add = app.buttons["editor_tool_add"]
        XCTAssertTrue(title.frame.maxY <= titleKeyboard.frame.minY, "The title is under the keyboard")
        XCTAssertTrue(add.waitForNonExistence(timeout: 5), "The toolbar stayed for the title")
        title.typeText("\n")
        XCTAssertTrue(titleKeyboard.waitForNonExistence(timeout: 10), "The title keyboard stayed open")
        XCTAssertTrue(add.appears(within: 5), "The toolbar did not return after the title")
    }

    /// TC-US-1-08. web-bookmarks#FR-005 web-bookmarks#AC-008 web-bookmarks#AC-005 web-bookmarks#AC-019
    /// state:bookmark-address-ready
    func testAnUnfinishedAddressSurvivesLeavingTheAppAndCancelDiscardsIt() throws {
        try open(try codeItem([paragraph("p1", "Before")]))
        openAddressSheet()
        typeAddress("https://example.com/gui")
        XCTAssertEqual(address.value as? String, "https://example.com/gui")

        XCUIDevice.shared.press(.home)
        XCTAssertTrue(app.wait(for: .runningBackground, timeout: 10))
        app.activate()

        XCTAssertTrue(address.appears(within: 10), "The sheet was lost")
        XCTAssertEqual(address.value as? String, "https://example.com/gui")
        app.buttons["bookmark_cancel"].tap()
        XCTAssertTrue(address.waitForNonExistence(timeout: 5))
        XCTAssertTrue(patchReceipts.isEmpty, "An unfinished address reached the note")

        openAddressSheet()
        typeAddress("https://example.com/guide")
        app.buttons["bookmark_save"].tap()
        XCTAssertTrue(card.appears(within: 5))
        XCTAssertTrue(waitForSave(containing: "web_bookmark"))
        let sent = try described(lastSentContent())
        XCTAssertEqual(sent.count, 2)
        XCTAssertTrue(sent.last?.hasSuffix(":https://example.com/guide:example.com:") == true, "\(sent)")
    }

    /// TC-US-1-PLATFORM. web-bookmarks#FR-007 web-bookmarks#AC-010 web-bookmarks#AC-029 intent#SC-002
    func testATapOpensSafariAtTheSavedAddressAndTheNoteIsStillThere() throws {
        let page = "/bookmark-page?from=note"
        try open(try codeItem([paragraph("p1", "Before"),
                               bookmark("b1", fixture.baseURL.absoluteString + page)]))
        XCTAssertTrue(card.appears(within: 10))
        let safari = XCUIApplication(bundleIdentifier: "com.apple.mobilesafari")

        card.tap()

        XCTAssertTrue(safari.wait(for: .runningForeground, timeout: 20), "Safari did not open")
        XCTAssertTrue(waitForReceipt("GET", path: "/bookmark-page", timeout: 20), "Safari did not ask for the page")
        XCTAssertEqual(fixture.receipts.first { $0.path == "/bookmark-page" }?.query, "from=note")
        app.activate()
        XCTAssertTrue(card.appears(within: 10), "The note was not there on return")
        XCTAssertFalse(app.descendants(matching: .any)["bookmark_browser_error"].exists)
        XCTAssertTrue(patchReceipts.isEmpty, "Opening a bookmark changed the note")
        safari.terminate()
    }
}
