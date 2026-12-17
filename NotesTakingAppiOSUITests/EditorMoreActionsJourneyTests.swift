import XCTest

// MARK: US-2 More actions (group 3): TC-US-2-12, TC-US-2-13, TC-US-2-14

final class EditorMoreActionsJourneyTests: EditorJourneyTestCase {
    // note-editor#AC-032
    /// An eligible saved note enables Favorite, Move to, Rename and Archive; Favorite runs the note action and sends
    /// it.
    func testEligibleNoteMoreEnablesActionsAndFavoriteSendsRequest() throws {
        let homePreview = try SharedScenario.load("home-preview-items.json")
        let syncSave = try SharedScenario.load("note-editor-sync-save.json")
        try launchMoreHome(homePreview: homePreview, syncSave: syncSave)
        _ = openMoreOfEligibleNote()

        for identifier in Self.moreMutationIDs {
            XCTAssertTrue(waitUntilEnabled(app.buttons[identifier]),
                    "More action \(identifier) is not enabled for an eligible note")
        }
        app.buttons["editor_more_favorite"].tap()
        XCTAssertTrue(waitForReceipt("PATCH", path: "/v1/items/\(moreNoteID)/favorite"), "Favorite was never sent")
        XCTAssertEqual(patchReceipts.count, 1, "Favorite was not sent exactly once")
        let sent = try jsonObject(patchReceipts.first?.body)
        XCTAssertEqual(sent["isFavorite"] as? Bool, true, "Favorite did not request isFavorite true")
        XCTAssertTrue(fixture.receipts.allSatisfy { $0.method != "POST" }, "A More action created a note")
    }

    // note-editor#AC-034
    /// While a More action is in flight the other mutation actions are blocked; once it completes they are enabled
    /// again
    /// and no save was sent for the edit typed meanwhile.
    func testHeldMoreActionBlocksOtherActionsAndEditsUntilItCompletes() throws {
        let homePreview = try SharedScenario.load("home-preview-items.json")
        let syncSave = try SharedScenario.load("note-editor-sync-save.json")
        try launchMoreHome(homePreview: homePreview, syncSave: syncSave, hold: true)
        let sheet = openMoreOfEligibleNote()
        XCTAssertTrue(waitUntilEnabled(app.buttons["editor_more_favorite"]),
                "Favorite is not enabled for an eligible note")
        app.buttons["editor_more_favorite"].tap()
        XCTAssertTrue(waitForReceipt("PATCH", path: "/v1/items/\(moreNoteID)/favorite"),
                "The held action was never sent")
        for identifier in Self.moreMutationIDs.dropFirst() {
            XCTAssertTrue(waitUntilDisabled(app.buttons[identifier]),
                    "Mutation action \(identifier) stayed enabled while another action runs")
        }
        // In flight: an edit attempt on the editor body (the edit route for AC-034). The probe is attached either way;
        // the edit is typed only when the body is reachable.
        let inFlightBody = app.textViews["editor_body"]
        let reachable = inFlightBody.exists && inFlightBody.isHittable
        let probe = XCTAttachment(string: "editor_body hittable while the held action runs: \(reachable)")
        probe.lifetime = .keepAlways
        add(probe)
        if reachable {
            inFlightBody.tap()
            inFlightBody.typeText(" typed during action")
        }
        XCTAssertEqual(patchReceipts.count, 1, "Only the held action may be sent while it runs")

        fixture.releaseHeldResponses()
        XCTAssertTrue(
            app.descendants(matching: .any)["editor_more_sheet"].waitForNonExistence(timeout: 15) || !sheet.exists,
            "The More sheet did not close after the action completed"
        )
        XCTAssertTrue(app.buttons["editor_more"].waitForExistence(timeout: 15),
                "The editor did not return after the action")
        app.buttons["editor_more"].tap()
        XCTAssertTrue(app.descendants(matching: .any)["editor_more_sheet"].waitForExistence(timeout: 10),
                "More did not reopen")
        for identifier in Self.moreMutationIDs {
            XCTAssertTrue(waitUntilEnabled(app.buttons[identifier]),
                    "More action \(identifier) is still blocked after the action completed")
        }
        XCTAssertEqual(patchReceipts.count, 1, "The blocked edit reached a save")
        XCTAssertTrue(fixture.receipts.allSatisfy { $0.method != "POST" }, "A More action created a note")
    }

    // note-editor#AC-035
    /// A failed More action shows the existing failure dialog, keeps the saved note and does not send a second request.
    func testFailedMoreActionShowsFailureAndKeepsSavedNote() throws {
        let homePreview = try SharedScenario.load("home-preview-items.json")
        let syncSave = try SharedScenario.load("note-editor-sync-save.json")
        try launchMoreHome(homePreview: homePreview, syncSave: syncSave, failing: true)
        _ = openMoreOfEligibleNote()
        XCTAssertTrue(waitUntilEnabled(app.buttons["editor_more_favorite"]),
                "Favorite is not enabled for an eligible note")
        app.buttons["editor_more_favorite"].tap()

        let dialog = app.descendants(matching: .any).matching(identifier: "item_action_failed_dialog").firstMatch
        XCTAssertTrue(dialog.waitForExistence(timeout: 15), "A failed More action showed no failure dialog")
        XCTAssertTrue(waitForReceipt("PATCH", path: "/v1/items/\(moreNoteID)/favorite"),
                "The failing action was never sent")
        XCTAssertEqual(patchReceipts.count, 1, "The failing action was not sent exactly once")
        XCTAssertTrue(fixture.receipts.allSatisfy { $0.method != "POST" }, "A failed More action created a note")

        app.buttons["item_action_failed_ok"].tap()
        XCTAssertTrue(dialog.waitForNonExistence(timeout: 10), "The failure dialog stayed after OK")
        let body = app.textViews["editor_body"]
        XCTAssertTrue(body.waitForExistence(timeout: 10), "The saved note left the editor after a failed action")
        XCTAssertTrue((body.value as? String)?.contains("Milk, eggs, bread") == true,
                "The saved note text was lost after a failed action")
        XCTAssertEqual(patchReceipts.count, 1, "A failed action sent a second request")
    }
}
