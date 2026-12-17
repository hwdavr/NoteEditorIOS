import XCTest

// MARK: Add sheet and name step (group 4): TC-US-2-15, TC-US-2-16

/// Add sheet naming and create rules of the Folders tree (folders-tab AC-026, AC-027) against the loopback fixture.
final class FoldersTreeAddSheetJourneyTests: FoldersTreeJourneyTestCase {
    // folders-tab#AC-026
    /// The Add sheet names the target folder from a folder row and My Notes from the heading; Cancel dismisses the name
    /// step and sends nothing.
    func testAddSheetNamesTargetFolderOrMyNotesAndCancelSendsNothing() throws {
        let tree = try SharedScenario.load("folders-tree-items.json")
        try openFolders(initial: try Self.sharedTree(tree))
        app.buttons["Add to Work"].tap()
        let heading = app.descendants(matching: .any)["folders_add_heading"]
        XCTAssertTrue(heading.waitForExistence(timeout: 5), "The add sheet did not open from the Work row")
        XCTAssertTrue(heading.label.contains("Work"), "The add sheet does not name Work: \(heading.label)")
        app.buttons["folders_add_new_folder"].tap()
        XCTAssertTrue(app.buttons["folders_add_cancel"].waitForExistence(timeout: 5), "The name step did not open")
        app.buttons["folders_add_cancel"].tap()
        XCTAssertTrue(waitForDisappearance(of: app.buttons["folders_add_cancel"]), "Cancel did not dismiss the name step")

        app.buttons["folders_tree_add_root"].tap()
        XCTAssertTrue(heading.waitForExistence(timeout: 5), "The add sheet did not open from My Notes")
        XCTAssertTrue(heading.label.contains("My Notes"), "The add sheet does not name My Notes: \(heading.label)")
        app.buttons["folders_add_new_note"].tap()
        XCTAssertTrue(app.buttons["folders_add_cancel"].waitForExistence(timeout: 5), "The note name step did not open")
        app.buttons["folders_add_cancel"].tap()
        XCTAssertTrue(waitForDisappearance(of: app.buttons["folders_add_cancel"]), "Cancel did not dismiss the note name step")
        XCTAssertFalse(fixture.receipts.contains { $0.method == "POST" }, "Dismissing the sheet sent a create")
        XCTAssertTrue(row("Work").exists, "The tree changed after dismissing the sheet")
    }

    // folders-tab#AC-027
    /// Create stays disabled while the name is blank; a nonblank folder name creates a folder at the end of its parent's
    /// children, and a note from My Notes goes to the top level with empty content after the last root.
    func testCreateIsDisabledWhileBlankAndAppendsToTheTarget() throws {
        let tree = try SharedScenario.load("folders-tree-items.json")
        try openFolders(initial: try Self.sharedTree(tree))
        app.buttons["Add to Work"].tap()
        app.buttons["folders_add_new_folder"].tap()
        let create = app.buttons["folders_add_create"]
        XCTAssertTrue(create.waitForExistence(timeout: 5), "The name step did not open")
        XCTAssertFalse(create.isEnabled, "Create is enabled while the name is blank")

        let field = app.textFields["folders_add_name_field"]
        XCTAssertTrue(field.waitForExistence(timeout: 5), "The name field did not open")
        field.typeText("Projects")
        XCTAssertTrue(create.isEnabled, "Create is disabled for a nonblank name")
        create.tap()
        XCTAssertTrue(row("Projects").waitForExistence(timeout: 10), "The new folder is not in the tree")
        let folderPost = try XCTUnwrap(fixture.receipts.first { $0.method == "POST" && $0.path == "/v1/folders" })
        let folderBody = try XCTUnwrap(folderPost.body.flatMap { try? JSONSerialization.jsonObject(with: Data($0.utf8)) }
            as? [String: Any])
        XCTAssertEqual(folderBody["parentId"] as? String, "work")
        XCTAssertEqual(folderBody["name"] as? String, "Projects")
        XCTAssertEqual(folderBody["sortKey"] as? String, "a00", "The folder is not appended after the last child of Work")

        app.buttons["folders_tree_add_root"].tap()
        app.buttons["folders_add_new_note"].tap()
        let noteField = app.textFields["folders_add_name_field"]
        XCTAssertTrue(noteField.waitForExistence(timeout: 5), "The note name field did not open")
        XCTAssertFalse(app.buttons["folders_add_create"].isEnabled, "Create is enabled for a blank note name")
        noteField.typeText("Plan")
        app.buttons["folders_add_create"].tap()

        let deadline = Date().addingTimeInterval(10)
        while !fixture.receipts.contains(where: { $0.method == "POST" && $0.path == "/v1/notes" }) && Date() < deadline {
            RunLoop.current.run(until: Date().addingTimeInterval(0.1))
        }
        let notePost = try XCTUnwrap(fixture.receipts.first { $0.method == "POST" && $0.path == "/v1/notes" })
        let noteBody = try XCTUnwrap(notePost.body.flatMap { try? JSONSerialization.jsonObject(with: Data($0.utf8)) }
            as? [String: Any])
        XCTAssertTrue(noteBody["parentId"] is NSNull, "A note from My Notes has a parent")
        XCTAssertEqual(noteBody["content"] as? String, "")
        XCTAssertEqual(noteBody["sortKey"] as? String, "a10", "The note is not appended after the last root")
    }
}
