import XCTest

/// Save with a page lookup in the shipped app: the shipped client reaches a loopback TLS server that stands in for the
/// reserved test host, and what it finds is saved with the note.
final class BookmarkLookupJourneyTests: EditorJourneyTestCase {
    private var pages: LoopbackPageServer?
    private var address: XCUIElement { app.textFields["bookmark_address"] }
    private var card: XCUIElement { app.descendants(matching: .any)["bookmark_block"].firstMatch }
    private var progress: XCUIElement { app.descendants(matching: .any)["bookmark_preview_progress"] }

    override func tearDown() {
        pages?.stop()
        super.tearDown()
    }

    /// Starts the page server and returns the launch arguments that send the test host to it.
    private func startPages(answer: @escaping @Sendable (PageServerReceipt) -> PageServerAnswer) throws -> [String] {
        let authority = try TestCertificateAuthority()
        let server = try LoopbackPageServer(identity: authority.identity(for: "guide.example"), answer: answer)
        pages = server
        return ["-UITestPageHost", "guide.example", "-UITestPagePort", String(server.port),
                "-UITestPageAnchor", authority.certificateData.base64EncodedString()]
    }

    private func submit(_ url: String) {
        app.buttons["editor_tool_add"].tap()
        let tile = app.buttons["editor_block_web_bookmark"]
        XCTAssertTrue(tile.appears(within: 5), "No Web bookmark tile")
        if !tile.isHittable { app.descendants(matching: .any)["basic_blocks_panel"].swipeUp() }
        tile.tap()
        XCTAssertTrue(address.appears(within: 5), "The address sheet did not open")
        address.tap()
        _ = shownKeyboard()
        address.typeText(url)
        app.buttons["bookmark_save"].tap()
    }

    /// TC-US-2-PLATFORM. web-bookmarks#AC-013
    func testLookedUpDetailsAreStillThereAfterTheNoteIsLeftAndOpenedAgain() throws {
        let scenario = try SharedScenario.load("web-bookmarks-responses.json")
        let entry = try XCTUnwrap((scenario.json["cases"] as? [[String: Any]])?.first)
        let url = try XCTUnwrap(entry["address"] as? String)
        let exchange = try XCTUnwrap((entry["exchanges"] as? [[String: Any]])?.first)
        let body = try XCTUnwrap(exchange["body"] as? String)
        let expected = try XCTUnwrap(entry["expected"] as? [String: Any])
        let title = try XCTUnwrap(expected["title"] as? String)
        let description = try XCTUnwrap(expected["description"] as? String)
        let head = "HTTP/1.1 200 OK\r\nContent-Type: text/html; charset=utf-8\r\n"
            + "Content-Length: \(body.utf8.count)\r\nConnection: close\r\n\r\n"
        let response = Data((head + body).utf8)
        let arguments = try startPages { _ in .bytes(response) }
        try open(try codeItem([paragraph("p1", "Private field journal")]), arguments: arguments)

        submit(url)

        XCTAssertTrue(card.appears(within: 10), "No card after the lookup")
        XCTAssertFalse(address.exists, "The sheet stayed open")
        XCTAssertTrue(card.label.contains(title), card.label)
        XCTAssertTrue(waitForSave(containing: "web_bookmark"))
        let sent = try XCTUnwrap(patchReceipts.last.flatMap { (try? jsonObject($0.body))?["content"] as? String })
        XCTAssertTrue(sent.contains(title) && sent.contains(description) && sent.contains("guide.example"))

        // The service now holds what was sent; leave, and open the note again from Home.
        let saved = try noteItem(id: noteSyncID, name: "Snippets", content: sent, version: 2)
        fixture.configure(for: [LoopbackFixtureServer.scenarioArgument, Self.saveScenario])
        fixture.registerNotesSteps(try homeSteps([saved]) + homeSteps([saved]) + homeSteps([saved]),
                                   scenario: Self.saveScenario)
        app.buttons["editor_back"].tap()
        XCTAssertTrue(app.buttons["home_floating_add"].appears(within: 15), "Home did not come back")
        openHomeNote(containing: "Snippets")

        XCTAssertTrue(card.appears(within: 15), "The card was not there after reopening")
        XCTAssertTrue(card.label.contains(title), card.label)
        let value = card.value as? String ?? ""
        XCTAssertTrue(value.contains(description) && value.contains(url), value)

        let receipts = pages?.receipts ?? []
        XCTAssertEqual(receipts.map(\.url), [url])
        for receipt in receipts {
            XCTAssertNil(receipt.headers["authorization"])
            XCTAssertNil(receipt.headers["cookie"])
            XCTAssertNil(receipt.headers["referer"])
            XCTAssertFalse(receipt.raw.contains("Private field journal") || receipt.raw.contains(noteSyncID))
        }
    }

    /// TC-US-2-11. web-bookmarks#AC-031
    func testTheSheetShowsProgressUntilTheDeadlineAndThenTheNoteIsSaved() throws {
        let arguments = try startPages { _ in .silence }
        try open(try codeItem([paragraph("p1", "Before")]), arguments: arguments)

        submit("https://guide.example/slow")

        XCTAssertTrue(progress.appears(within: 2), "No progress while the page is awaited")
        XCTAssertFalse(app.buttons["bookmark_save"].isEnabled)
        XCTAssertTrue(app.buttons["bookmark_cancel"].isEnabled)
        XCTAssertFalse(card.exists, "The note changed before the wait ended")
        XCTAssertTrue(patchReceipts.isEmpty, "A save was sent before the wait ended")

        XCTAssertTrue(card.appears(within: 10), "The wait did not end")
        XCTAssertFalse(address.exists)
        XCTAssertTrue(card.label.contains("guide.example"), card.label)
        XCTAssertTrue(waitForSave(containing: "https://guide.example/slow"))
        XCTAssertEqual(pages?.receipts.count, 1)
    }
}
