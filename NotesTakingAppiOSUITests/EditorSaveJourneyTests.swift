import XCTest

// MARK: US-2 save path (group 1): TC-US-2-02, TC-US-2-10, TC-US-2-11

final class EditorSaveJourneyTests: EditorJourneyTestCase {
    // note-editor#AC-018 intent#SC-001
    /// A saved edit reaches the server with its base revision, and the reopened note shows the saved title and body.
    func testSavedEditPersistsAcrossBackAndReopen() throws {
        let syncSave = try SharedScenario.load("note-editor-sync-save.json")
        let draft = try noteItem(
            id: noteSyncID, name: "Draft", content: try paragraphDocument([("block-1", "First"), ("block-2", "Draft")]),
            version: 1
        )
        try launchSaveHome(scenario: syncSave, items: [draft], refetches: Array(repeating: [try savedCopy(noteSyncID)], count: 6))

        openHomeNote(containing: "Draft")
        let title = app.textFields["editor_title"]
        let body = app.textViews["editor_body"]
        XCTAssertTrue(title.waitForExistence(timeout: 15), "The production editor did not open")
        XCTAssertTrue(body.waitForExistence(timeout: 15), "The production editor body did not appear")
        XCTAssertEqual(title.value as? String, "Draft")
        XCTAssertEqual(body.value as? String, "First\nDraft")

        retype(title, deleting: 5, typing: "Plan")
        retype(body, deleting: 5, typing: "Second", multiline: true)
        XCTAssertTrue(waitForReceipt("PATCH", path: "/v1/notes/\(noteSyncID)"), "The edited note was never saved")
        app.buttons["editor_back"].tap()
        XCTAssertTrue(app.buttons["home_floating_add"].waitForExistence(timeout: 15), "Back did not return to Home")
        openHomeNote(containing: "Plan")
        XCTAssertTrue(title.waitForExistence(timeout: 15), "The saved note did not reopen in the editor")
        XCTAssertEqual(title.value as? String, "Plan", "The reopened editor lost the saved title")
        XCTAssertEqual(body.value as? String, "First\nSecond", "The reopened editor lost the saved body")

        // Autosave sends what it holds after a pause in typing, so the edits may arrive as one save or as several.
        let saves = try patchReceipts.map { try jsonObject($0.body) }
        let sent = try XCTUnwrap(saves.last, "No save was sent")
        XCTAssertEqual(sent["name"] as? String, "Plan", "The save request lost the title")
        XCTAssertEqual(
            try paragraphs(of: sent["content"] as? String), ["block-1=First", "block-2=Second"],
            "The save request content does not match the edited note"
        )
        // The fixture answers every save with version 2.
        XCTAssertEqual(
            saves.compactMap { $0["expectedVersion"] as? Int }, [1] + Array(repeating: 2, count: saves.count - 1),
            "A save did not carry the revision it was based on"
        )
        let edits = try saves.map { "\($0["name"] ?? "") \(try paragraphs(of: $0["content"] as? String))" }
        XCTAssertEqual(Set(edits).count, edits.count, "The same edit was sent twice")
    }

    // note-editor#AC-040 note-editor#AC-110 intent#SC-001
    /// A formula created in the shipped editor is present in the saved request and reopens rendered and editable.
    func testFormulaSavedByProductionEditorReopensRenderedAndEditable() throws {
        let syncSave = try SharedScenario.load("note-editor-sync-save.json")
        let initial = try noteItem(
            id: noteSyncID, name: "Formula", content: try paragraphDocument([("block-1", "Energy is ")]), version: 1
        )
        let expectedBlock: [String: Any] = [
            "id": "block-1", "type": "paragraph", "checked": false,
            "children": [
                ["text": "Energy is ", "marks": []],
                ["type": "formula", "source": "x^2"]
            ]
        ]
        let expectedDocument = try JSONSerialization.data(
            withJSONObject: ["version": 1, "blocks": [expectedBlock]], options: [.sortedKeys]
        )
        let savedContent = try XCTUnwrap(String(data: expectedDocument, encoding: .utf8))
        var saved = initial
        saved["content"] = savedContent
        saved["version"] = 2
        saved["lastSyncedVersion"] = 1
        try launchSaveHome(
            scenario: syncSave,
            items: [initial],
            refetches: Array(repeating: [saved], count: 6)
        )

        openHomeNote(containing: "Formula")
        let body = app.textViews["editor_body"]
        XCTAssertTrue(body.waitForExistence(timeout: 15), "The production editor body did not appear")
        insertFormula("x^2", into: body)
        let source = app.textFields["formula_source"]

        let rendered = app.descendants(matching: .any)["editor_formula_rendered"].firstMatch
        XCTAssertTrue(rendered.waitForExistence(timeout: 10), "The inserted formula did not render")
        XCTAssertEqual(rendered.value as? String, "x^2")
        XCTAssertTrue(waitForReceipt("PATCH", path: "/v1/notes/\(noteSyncID)"), "The formula was not saved")
        XCTAssertEqual(patchReceipts.count, 1, "Formula insertion sent more than one save")
        let sent = try jsonObject(patchReceipts[0].body)
        let sentContent = try XCTUnwrap(sent["content"] as? String)
        let sentData = try JSONSerialization.data(withJSONObject: try jsonObject(sentContent), options: [.sortedKeys])
        let expectedData = try JSONSerialization.data(
            withJSONObject: try jsonObject(savedContent), options: [.sortedKeys]
        )
        XCTAssertEqual(sentData, expectedData, "The saved server content does not match the production request")

        app.buttons["editor_back"].tap()
        XCTAssertTrue(app.buttons["home_floating_add"].waitForExistence(timeout: 15), "Back did not return to Home")
        openHomeNote(containing: "Formula")
        XCTAssertTrue(rendered.waitForExistence(timeout: 15), "The saved formula did not reopen rendered")
        XCTAssertEqual(rendered.value as? String, "x^2", "The reopened formula source changed")
        rendered.tap()
        XCTAssertTrue(source.waitForExistence(timeout: 5), "The saved formula did not reopen for editing")
        XCTAssertEqual(source.value as? String, "x^2", "The saved formula is not editable")
        app.buttons["formula_cancel"].tap()
    }

    private func insertFormula(_ value: String, into body: XCUIElement) {
        body.coordinate(withNormalizedOffset: CGVector(dx: 0.95, dy: 0.5)).tap()
        XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 10), "The editor keyboard did not appear")
        app.buttons["editor_tool_format"].tap()
        let formulaControl = app.buttons["editor_format_formula"]
        XCTAssertTrue(formulaControl.waitForExistence(timeout: 5), "The formula tool did not appear")
        formulaControl.tap()
        let source = app.textFields["formula_source"]
        XCTAssertTrue(source.waitForExistence(timeout: 5), "The formula source editor did not appear")
        source.tap()
        source.typeText(value)
        let confirm = app.buttons["formula_confirm"]
        expectation(for: NSPredicate(format: "isEnabled == true"), evaluatedWith: confirm)
        waitForExpectations(timeout: 10)
        confirm.tap()
    }

    // note-editor#AC-018 intent#SC-001
    /// A blank-title draft stays a local pending draft: the status shows it and no save request is sent.
    func testBlankTitleDraftStaysPendingAndSendsNothing() throws {
        let syncSave = try SharedScenario.load("note-editor-sync-save.json")
        let draft = try noteItem(
            id: noteSyncID, name: "Draft", content: try paragraphDocument([("block-1", "First"), ("block-2", "Draft")]),
            version: 1
        )
        try launchSaveHome(scenario: syncSave, items: [draft])

        openHomeNote(containing: "Draft")
        let title = app.textFields["editor_title"]
        XCTAssertTrue(title.waitForExistence(timeout: 15), "The production editor did not open")
        retype(title, deleting: 5, typing: "")

        let pending = app.staticTexts["editor_sync_status"]
        let expectation = XCTNSPredicateExpectation(
            predicate: NSPredicate(format: "label CONTAINS[c] %@", "pending sync"), object: pending
        )
        XCTAssertEqual(
            XCTWaiter.wait(for: [expectation], timeout: 15), .completed,
            "A blank-title draft did not show as saved on this device and pending sync"
        )
        Thread.sleep(forTimeInterval: 2)
        XCTAssertTrue(patchReceipts.isEmpty, "A blank-title draft sent a save request")
        app.buttons["editor_back"].tap()
        XCTAssertTrue(app.buttons["home_floating_add"].waitForExistence(timeout: 15), "Back did not return to Home")
        XCTAssertTrue(patchReceipts.isEmpty, "Leaving a blank-title draft sent a save request")
    }

    // note-editor#AC-040 note-editor#AC-110
    /// One stored note of each kind opens through the app: formula, marks the editor reorders, and unsupported content.
    /// `EditorStateLayoutTests` draws every stored content of the shared scenario.
    func testStoredContentClassesOpenEditableOrReadOnly() throws {
        let syncSave = try SharedScenario.load("note-editor-sync-save.json")
        let contract = try SharedScenario.load("note-editor-content-classification.json")
        let cases = try XCTUnwrap(contract.json["cases"] as? [[String: Any]])
        let samples = try ["formula child", "marks in another order are normalised", "unknown block type"].map { name in
            try XCTUnwrap(cases.first { $0["name"] as? String == name }, "The scenario has no case \(name)")
        }
        let items = try samples.enumerated().map { index, entry in
            try noteItem(id: "class-\(index)-\(runTag)", name: try XCTUnwrap(entry["name"] as? String),
                         content: try XCTUnwrap(entry["content"] as? String), version: 1)
        }
        try launchSaveHome(scenario: syncSave, items: items, refetches: Array(repeating: items, count: 6))

        for entry in samples {
            let name = try XCTUnwrap(entry["name"] as? String)
            openHomeNote(containing: name)
            try assertStoredContent(entry, named: name)
            app.buttons["editor_back"].tap()
            XCTAssertTrue(app.buttons["home_floating_add"].appears(within: 15), "\(name): Back did not return")
        }
        XCTAssertTrue(fixture.receipts.allSatisfy { $0.method == "GET" }, "Opening a note sent a mutation")
    }

    private func assertStoredContent(_ entry: [String: Any], named name: String) throws {
        let title = app.textFields["editor_title"]
        let body = app.textViews["editor_body"]
        XCTAssertTrue(title.appears(within: 15), "\(name): the production editor did not open")
        XCTAssertTrue(body.appears(within: 15), "\(name): the editor body did not appear")
        XCTAssertEqual(title.value as? String, name, "\(name): the editor title differs from the note")

        let status = app.staticTexts["editor_sync_status"]
        guard try XCTUnwrap(entry["editable"] as? Bool) else {
            XCTAssertFalse(body.isEnabled, "\(name): a non-plain-text note opened editable")
            XCTAssertEqual(body.value as? String, entry["content"] as? String, "\(name): the raw content was modified")
            XCTAssertTrue(
                status.appears(within: 5) && status.label.contains("Editing unavailable"),
                "\(name): the read-only note does not say editing is unavailable"
            )
            return
        }
        let lines = try XCTUnwrap(entry["lines"] as? [String]).joined(separator: "\n")
        XCTAssertTrue(body.isEnabled, "\(name): an editable note opened read-only")
        XCTAssertEqual(body.value as? String, lines, "\(name): the editable text differs from its lines")
        for source in entry["formulaSources"] as? [String] ?? [] {
            let formula = app.descendants(matching: .any)["editor_formula_rendered"].firstMatch
            XCTAssertTrue(formula.appears(within: 5), "\(name): the rendered formula is missing")
            XCTAssertEqual(formula.value as? String, source, "\(name): the formula's complete source is not accessible")
        }
        XCTAssertFalse(status.exists && status.label.contains("Editing unavailable"), "\(name): unexpectedly locked")
    }

    // note-editor#AC-041
    /// A version-1 note saves as unformatted paragraphs with their IDs kept; opening another note without an edit
    /// sends nothing.
    func testVersionOneParagraphsSaveWithIDsAndOpeningWithoutEditSendsNothing() throws {
        let syncSave = try SharedScenario.load("note-editor-sync-save.json")
        let edited = try noteItem(
            id: noteSyncID, name: "Draft", content: try paragraphDocument([("block-1", "First"), ("block-2", "Draft")]),
            version: 1
        )
        let other = try noteItem(
            id: noteOtherID, name: "Other note", content: try paragraphDocument([("block-1", "Alpha"), ("block-2",
                    "Beta")]),
            version: 1
        )
        let saved = try savedCopy(noteSyncID)
        try launchSaveHome(scenario: syncSave, items: [edited, other], refetches: Array(repeating: [saved, other], count: 6))

        openHomeNote(containing: "Draft")
        let title = app.textFields["editor_title"]
        let body = app.textViews["editor_body"]
        XCTAssertTrue(body.waitForExistence(timeout: 15), "The production editor body did not appear")
        retype(body, deleting: 5, typing: "Second", multiline: true)
        XCTAssertTrue(waitForReceipt("PATCH", path: "/v1/notes/\(noteSyncID)"), "The edited paragraph was never saved")
        app.buttons["editor_back"].tap()
        openHomeNote(containing: "Other note")
        expectElement("editor_title", "The unedited note did not open")
        XCTAssertEqual(title.value as? String, "Other note")
        XCTAssertEqual(body.value as? String, "Alpha\nBeta", "Opening the unedited note changed its text")
        app.buttons["editor_back"].tap()
        XCTAssertTrue(app.buttons["home_floating_add"].waitForExistence(timeout: 15), "Back did not return to Home")

        // Opening a note writes nothing and no edit is pending, so a save caused by the open would be in the receipts.
        XCTAssertEqual(patchReceipts.count, 1, "Opening a note without an edit sent a save")
        XCTAssertEqual(patchReceipts.first?.path, "/v1/notes/\(noteSyncID)", "The save targeted another note")
        let sent = try jsonObject(patchReceipts.first?.body)
        XCTAssertEqual(sent["name"] as? String, "Draft")
        XCTAssertEqual(sent["expectedVersion"] as? Int, 1)
        let document = try jsonObject(sent["content"] as? String)
        XCTAssertEqual(document["version"] as? Int, 1, "The save is not a version-1 document")
        let blocks = try XCTUnwrap(document["blocks"] as? [[String: Any]])
        XCTAssertEqual(blocks.compactMap { $0["id"] as? String }, ["block-1", "block-2"], "Paragraph IDs changed")
        XCTAssertTrue(blocks.allSatisfy { ($0["type"] as? String) == "paragraph" && ($0["checked"] as? Bool) == false })
        XCTAssertEqual(try paragraphs(of: sent["content"] as? String), ["block-1=First", "block-2=Second"])
    }

    // note-editor#AC-018 intent#SC-001
    /// Production Journey TC-US-2-02: edit the title and body on Home, wait for the save, Back (Home shows the saved
    /// title), then reopen: the saved body shows and no pending-sync status is left.
    func testProductionJourneyEditedNoteReturnsToHomeAndReopensWithoutPendingSync() throws {
        let syncSave = try SharedScenario.load("note-editor-sync-save.json")
        try launchSaveHome(scenario: syncSave, items: [try draftItem()], refetches: Array(repeating: [try savedCopy(noteSyncID)], count: 6))
        openHomeNote(containing: "Draft")
        editDraftAndWaitForFirstSave()
        app.buttons["editor_back"].tap()

        XCTAssertTrue(app.buttons["home_floating_add"].waitForExistence(timeout: 15), "Back did not return to Home")
        let card = app.buttons.matching(identifier: "home_note_open")
            .matching(NSPredicate(format: "label CONTAINS %@", "Plan")).firstMatch
        XCTAssertTrue(card.waitForExistence(timeout: 15), "Home does not show the saved title")
        openHomeNote(containing: "Plan")

        let title = app.textFields["editor_title"]
        let body = app.textViews["editor_body"]
        XCTAssertTrue(body.waitForExistence(timeout: 15), "The reopened note did not open")
        XCTAssertEqual(title.value as? String, "Plan", "The reopened editor lost the saved title")
        XCTAssertEqual(body.value as? String, "First\nSecond", "The reopened editor lost the saved body")
        XCTAssertFalse(
            app.descendants(matching: .any)["editor_pending_sync"].waitForExistence(timeout: 2),
            "A pending-sync draft is still shown after the save"
        )
    }
}
