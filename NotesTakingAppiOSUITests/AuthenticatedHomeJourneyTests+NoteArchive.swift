import XCTest

extension AuthenticatedHomeJourneyTests {
    /// home-tab FR-011 (AC-031): the options sheet opens from a Home note and offers Archive for an editable note.
    func testHomeNoteArchiveOptionsSheetOffersArchive() throws {
        try launchHomePreviewFixture()

        app.buttons.matching(identifier: "home_note_options_button").firstMatch.tap()
        let archive = app.buttons["home_note_archive_action"]
        XCTAssertTrue(archive.waitForExistence(timeout: 10), "the options sheet has no Archive row")
        XCTAssertTrue(archive.isEnabled, "Archive is disabled for an editable note")
        let favorite = app.descendants(matching: .any).matching(identifier: "home_note_favorite_action").firstMatch
        XCTAssertTrue(favorite.exists, "favorite row is missing")
        XCTAssertFalse(favorite.isEnabled, "favorite is enabled")
        attachScreenshot("UI-03 home-note-options-archive-enabled")
    }

    /// home-tab FR-010 (AC-030) / AC-029 on iOS: when the server does not answer merged, the sheet shows the error,
    /// the note stays on Home, and the request was the single Archive DELETE for that note.
    func testHomeNoteArchiveFailureShowsAlertAndKeepsTheNote() throws {
        try launchHomePreviewFixture()
        let optionsButtons = app.buttons.matching(identifier: "home_note_options_button")
        let noteCountBefore = optionsButtons.count
        XCTAssertGreaterThan(noteCountBefore, 0, "Home shows no note options buttons")

        optionsButtons.firstMatch.tap()
        let archive = app.buttons["home_note_archive_action"]
        XCTAssertTrue(archive.waitForExistence(timeout: 10), "the options sheet has no Archive row")
        archive.tap()

        let dialog = app.descendants(matching: .any).matching(identifier: "home_note_archive_failed_dialog").firstMatch
        XCTAssertTrue(dialog.waitForExistence(timeout: 10), "a failed archive shows no error dialog")
        XCTAssertTrue(dialog.staticTexts["Couldn't archive note"].exists, "the dialog title is missing")
        XCTAssertTrue(dialog.staticTexts["Your note wasn't changed. Try again."].exists, "the dialog text is missing")
        attachScreenshot("UI-04 home-note-options-archive-failed")
        app.buttons["home_note_archive_failed_ok"].tap()
        XCTAssertFalse(dialog.exists, "the error dialog stays after OK")

        XCTAssertEqual(
            app.buttons.matching(identifier: "home_note_options_button").count,
            noteCountBefore,
            "a note left Home after a failed archive"
        )
        XCTAssertTrue(
            fixture.receipts.contains { $0.method == "DELETE" && $0.path.hasPrefix("/v1/items/") },
            "no Archive DELETE was sent to the Notes endpoint"
        )
    }

    /// home-tab FR-010 (AC-029) and UI-05: while the Archive DELETE is in flight, the sheet keeps its open state, the
    /// Archive row is locked and shows the progress arc, and the label stays "Archive". The held answer is a failure,
    /// so releasing it also shows the error dialog and keeps the note.
    func testHomeNoteArchiveInFlightShowsProgressAndLocksTheRow() throws {
        try launchHomePreviewFixture()
        fixture.register(
            [FixtureRoute(method: "DELETE", path: "/v1/items/note-1", status: 500, hold: true)],
            scenario: "home-preview-items"
        )

        app.buttons.matching(identifier: "home_note_options_button").firstMatch.tap()
        let archive = app.buttons["home_note_archive_action"]
        XCTAssertTrue(archive.waitForExistence(timeout: 10), "the options sheet has no Archive row")
        archive.tap()

        let progress = app.descendants(matching: .any).matching(identifier: "home_note_archive_progress").firstMatch
        XCTAssertTrue(progress.waitForExistence(timeout: 10), "no progress arc while the archive is in flight")
        // A tap on the locked row must not send a second DELETE; the coordinate tap bypasses the hittable check.
        archive.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        Thread.sleep(forTimeInterval: 1)
        XCTAssertEqual(
            fixture.receipts.filter { $0.method == "DELETE" }.count,
            1,
            "a locked Archive row sent a second DELETE"
        )
        XCTAssertTrue(app.staticTexts["Archive"].exists, "the Archive label changed while in flight")
        XCTAssertEqual(archive.value as? String, "Archiving…", "the row does not announce its progress")
        XCTAssertFalse(
            app.descendants(matching: .any).matching(identifier: "home_note_archive_failed_dialog").firstMatch.exists,
            "the error dialog showed before the answer"
        )
        attachScreenshot("UI-05 home-note-options-archive-pending")
        // A swipe down must not dismiss the sheet while the request is in flight.
        app.staticTexts["Note options"].swipeDown(velocity: .fast)
        Thread.sleep(forTimeInterval: 1)
        XCTAssertTrue(archive.exists, "the sheet was dismissed while the archive was in flight")
        XCTAssertTrue(progress.exists, "the progress arc left while the archive was in flight")

        fixture.releaseHeldResponses()
        let dialog = app.descendants(matching: .any).matching(identifier: "home_note_archive_failed_dialog").firstMatch
        XCTAssertTrue(dialog.waitForExistence(timeout: 10), "the released failure shows no error dialog")
        app.buttons["home_note_archive_failed_ok"].tap()
        XCTAssertTrue(
            fixture.receipts.contains { $0.method == "DELETE" && $0.path == "/v1/items/note-1" },
            "the Archive DELETE was not sent for note-1"
        )
    }

    /// home-tab AC-032 and note-sharing AC-023: every option of a read-only note is disabled and nothing is sent.
    func testHomeReadOnlyNoteOptionsAreAllDisabled() throws {
        let scenario = try SharedScenario.load("home-preview-items.json")
        let mocks = try XCTUnwrap(scenario.json["apiMocks"] as? [[String: Any]])
        let items = try XCTUnwrap(mocks.first?["response"] as? [[String: Any]]).map { item in
            item.merging(["accessRole": "read_only"]) { _, readOnly in readOnly }
        }
        let name = "home-preview-items"
        fixture.registerNotesSteps(try NotesFixture.homePreviewSteps(items: items), scenario: name)
        let arguments = [LoopbackFixtureServer.scenarioArgument, name]
        fixture.configure(for: arguments)
        app.launchArguments += try UITestAuth.seededSession("authorizationCodeGrant") + arguments
        app.launch()
        XCTAssertTrue(app.staticTexts["Direct body"].waitForExistence(timeout: 20), "Home did not load the notes")

        app.buttons.matching(identifier: "home_note_options_button").firstMatch.tap()
        let archive = app.buttons["home_note_archive_action"]
        XCTAssertTrue(archive.waitForExistence(timeout: 10), "the options sheet has no Archive row")
        XCTAssertFalse(archive.isEnabled, "Archive is enabled for a read-only note")
        for identifier in ["home_note_favorite_action", "home_note_move_action", "home_note_rename_action"] {
            let row = app.descendants(matching: .any).matching(identifier: identifier).firstMatch
            XCTAssertTrue(row.exists, "\(identifier) is missing")
            XCTAssertFalse(row.isEnabled, "\(identifier) is enabled")
        }
        archive.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        XCTAssertFalse(fixture.receipts.contains { $0.method == "DELETE" }, "a read-only note sent a DELETE")
    }

    /// Captures the current screen as a kept test attachment, for the ui-verification conformance review.
    private func attachScreenshot(_ name: String) {
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
