import XCTest

private struct ContractNote {
    let id: String
    let name: String
    let content: String
    let parentID: String
}

/// Structural tab geometry on the 390 × 844 review viewport. Runs behind a signed-in session (see
/// `UITestPreconditions.requireSignedInTabs`). The shell sits inside `MainTabView` (hidden navigation bar) with the
/// account-era theme: Home shows the notes heading at the 16 pt content inset, Folders its illustrative row at the
/// same inset, and Settings fills the area above the tab bar. Frames were measured on the signed-in shell on
/// iPhone 16e (iOS 26.5) and follow the shipped screens
/// (`HomeScreen` 16 pt leading inset, `FoldersScreen`, `SettingsScreen`).
final class AppTabsStructureTests: UITestHTTPTestCase {
    /// Home answers the shared `emptyList` case; the stable Recent Folders heading is measured against the approved
    /// Home layout and remains visible across its note states.
    override func setUpWithError() throws {
        try super.setUpWithError()
        // Home takes the first answer; the Folders tab takes the second, so its collections load.
        let emptyList = try NotesFixture.steps("emptyList")
        fixture.registerNotesSteps(emptyList + emptyList, scenario: "default")
    }

    private func check(tab: String, item: String, expected: CGRect, expectedContent: CGRect) throws {
        try requireSignedInTabs()
        let screen = app.frame
        XCTAssertEqual(screen.width, 390, accuracy: 0.1, "Review requires the exact 390×844 viewport")
        XCTAssertEqual(screen.height, 844, accuracy: 0.1, "Review requires the exact 390×844 viewport")
        app.buttons[tab].tap()
        let content = app.descendants(matching: .any)[item]
        XCTAssertTrue(content.waitForExistence(timeout: 5))
        let control = app.buttons[tab]
        XCTAssertTrue(control.isHittable)
        let bounds = control.frame
        XCTAssertEqual(bounds.minX, expected.minX, accuracy: 4)
        XCTAssertEqual(bounds.minY, expected.minY, accuracy: 4)
        XCTAssertEqual(bounds.width, expected.width, accuracy: expected.width * 0.05)
        XCTAssertEqual(bounds.height, expected.height, accuracy: expected.height * 0.05)
        XCTAssertLessThan(content.frame.maxY, bounds.minY)
        XCTAssertEqual(content.frame.minX, expectedContent.minX, accuracy: 4)
        XCTAssertEqual(content.frame.minY, expectedContent.minY, accuracy: 4)
        XCTAssertEqual(content.frame.width, expectedContent.width, accuracy: expectedContent.width * 0.05)
        XCTAssertEqual(content.frame.height, expectedContent.height, accuracy: expectedContent.height * 0.05)
    }

    private func assertNoteCardFrames() {
        let cards = app.descendants(matching: .any).matching(identifier: "notes_title_item").allElementsBoundByIndex
            .sorted { lhs, rhs in
                if abs(lhs.frame.minY - rhs.frame.minY) > 0.1 { return lhs.frame.minY < rhs.frame.minY }
                return lhs.frame.minX < rhs.frame.minX
            }
        let expected = [
            CGRect(x: 16, y: 329, width: 174, height: 187),
            CGRect(x: 200, y: 329, width: 174, height: 129),
            CGRect(x: 200, y: 468, width: 174, height: 165),
            CGRect(x: 16, y: 526, width: 174, height: 131)
        ]
        XCTAssertEqual(cards.count, expected.count, "The approved Home frames contain four note cards")
        for (index, pair) in zip(cards, expected).enumerated() {
            let actual = pair.0.frame
            let design = pair.1
            XCTAssertEqual(actual.minX, design.minX, accuracy: 4, "Card \(index) left")
            XCTAssertEqual(actual.minY, design.minY, accuracy: 4, "Card \(index) top")
            XCTAssertEqual(actual.width, design.width, accuracy: design.width * 0.05, "Card \(index) width")
            XCTAssertEqual(actual.height, design.height, accuracy: design.height * 0.05, "Card \(index) height")
        }
    }

    private func launchHome(items: [[String: Any]]? = nil, holdFirst: Bool = false) throws {
        let scenarioName = "ui-contract-home"
        fixture.registerNotesSteps(
            try NotesFixture.homePreviewSteps(items: items, holdFirst: holdFirst),
            scenario: scenarioName
        )
        let scenarioArguments = [LoopbackFixtureServer.scenarioArgument, scenarioName]
        fixture.configure(for: scenarioArguments)
        app.launchArguments += try seededSession("authorizationCodeGrant") + scenarioArguments
        app.launch()
        XCTAssertTrue(
            app.buttons["sample_tab_home"].waitForExistence(timeout: 20),
            "the production tab shell is absent"
        )
        XCTAssertEqual(app.frame.width, 390, accuracy: 0.1, "the UI contract requires a 390 pt viewport")
        XCTAssertEqual(app.frame.height, 844, accuracy: 0.1, "the UI contract requires an 844 pt viewport")
    }

    private func visible(_ identifier: String, file: StaticString = #filePath, line: UInt = #line) -> XCUIElement {
        let element = app.descendants(matching: .any).matching(identifier: identifier).firstMatch
        XCTAssertTrue(
            element.waitForExistence(timeout: 15),
            "missing production element \(identifier)",
            file: file,
            line: line
        )
        XCTAssertTrue(
            element.isHittable || element.frame.intersects(app.frame),
            "element is not visible: \(identifier)",
            file: file,
            line: line
        )
        XCTAssertGreaterThan(element.frame.width, 0, file: file, line: line)
        XCTAssertGreaterThan(element.frame.height, 0, file: file, line: line)
        XCTAssertGreaterThanOrEqual(element.frame.minX, 0, file: file, line: line)
        XCTAssertLessThanOrEqual(element.frame.maxX, 390, file: file, line: line)
        return element
    }

    func testHome() throws {
        try check(tab: "sample_tab_home", item: "home_recent_folders_heading",
                  expected: CGRect(x: 21, y: 767, width: 112.7, height: 54),
                  expectedContent: CGRect(x: 16, y: 134, width: 129, height: 22))
    }

    func testFolders() throws {
        try check(tab: "sample_tab_folders", item: "folders_tree_add_root",
                  expected: CGRect(x: 138.7, y: 771, width: 112.7, height: 50),
                  expectedContent: CGRect(x: 335.5, y: 263.3, width: 29.5, height: 29.5))
    }

    func testSettings() throws {
        try check(tab: "sample_tab_settings", item: "sample_settings_content",
                  expected: CGRect(x: 256.3, y: 767, width: 112.7, height: 54),
                  expectedContent: CGRect(x: 0, y: 0, width: 390, height: 762))
    }

    func loading() throws {
        try launchHome(holdFirst: true)
        _ = visible("home_recent_folders_heading")
        _ = visible("notes_load_progress")
        XCTAssertTrue(app.buttons["sample_tab_folders"].isHittable)
        XCTAssertEqual(fixture.receipts.count, 1)
    }

    func populated() throws {
        try launchHome(items: contractItems())
        _ = visible("home_recent_folders_heading")
        _ = visible("home_notes_heading")
        _ = visible("notes_title_list")
        assertNoteCardFrames()
        XCTAssertTrue(
            app.staticTexts["Review the project plan and identify the next steps."].waitForExistence(timeout: 15)
        )
        XCTAssertTrue(app.staticTexts["Form follows function, but thoughtful details make it useful."].exists)
        XCTAssertTrue(app.staticTexts["Notes"].exists, "the approved section label must be exactly Notes")
        XCTAssertTrue(app.textFields["home_search_field"].exists, "the approved Home search field is missing")
        XCTAssertTrue(
            app.descendants(matching: .any).matching(identifier: "home_floating_add").firstMatch.exists,
            "the approved static Home floating plus is missing"
        )
        XCTAssertFalse(app.staticTexts["2026-03-01"].exists)
        XCTAssertEqual(fixture.receipts.count, 1)
    }

    func testFolderPreviewCardsHaveConsistentHeight() throws {
        // Compare the three fully visible cards; the fourth card is intentionally clipped by the horizontal strip.
        let names = ["Business", "Report", "My Family"]
        let templates = Array(try homeItems().filter { ($0["type"] as? String) == "folder" }.prefix(names.count))
        let folders = templates.enumerated().map { index, template -> [String: Any] in
            var folder = template
            folder["id"] = "long-name-folder-\(index)"
            folder["name"] = names[index]
            folder["parentId"] = NSNull()
            return folder
        }
        let noteTemplate = try XCTUnwrap(homeItems().first { ($0["type"] as? String) == "note" })
        let folderID = try XCTUnwrap(folders.first?["id"] as? String)
        let largeCountNotes = (0..<1_234).map { index -> [String: Any] in
            var note = noteTemplate
            note["id"] = "large-count-note-\(index)"
            note["parentId"] = folderID
            note["name"] = "Counted note \(index)"
            return note
        }
        try launchHome(items: folders + largeCountNotes)
        _ = visible("home_recent_folders_heading")

        let folderElements = app.descendants(matching: .any)
            .matching(identifier: "home_folder_card")
            .allElementsBoundByIndex
        XCTAssertEqual(
            folderElements.count,
            names.count,
            "Every visible preview card should expose its own accessibility container"
        )
        let cardFrames = folderElements.prefix(names.count).map(\.frame)
        let heights = cardFrames.map { $0.height }
        XCTAssertTrue(
            heights.max()! - heights.min()! <= 1,
            "Folder titles should fit one line so their fixed-layout cards stay the same height: \(heights)"
        )
        for frame in cardFrames {
            XCTAssertEqual(frame.width, 96, accuracy: 1)
            XCTAssertEqual(frame.height, 103, accuracy: 1)
        }
        let countLabels = app.staticTexts.matching(identifier: "home_folder_note_count").allElementsBoundByIndex
        let compactCount = try XCTUnwrap(countLabels.first { $0.label == "1.2K notes" })
        XCTAssertEqual(compactCount.value as? String, "1,234 notes")
        XCTAssertEqual(fixture.receipts.count, 1)
    }

    func emptyFolders() throws {
        let notesOnly = try homeItems().filter { ($0["type"] as? String) != "folder" }
        try launchHome(items: notesOnly)
        _ = visible("home_empty_folders")
        _ = visible("notes_title_list")
        XCTAssertTrue(app.staticTexts["Direct body"].exists)
    }

    func emptyNotes() throws {
        let foldersOnly = try homeItems().filter { ($0["type"] as? String) == "folder" }
        try launchHome(items: foldersOnly)
        _ = visible("home_notes_heading")
        _ = visible("notes_empty_message")
        XCTAssertFalse(app.descendants(matching: .any)["notes_title_list"].exists)
    }

    func loadError() throws {
        let scenarioName = "loadError"
        fixture.registerNotesSteps(try NotesFixture.steps(scenarioName), scenario: scenarioName)
        let arguments = [LoopbackFixtureServer.scenarioArgument, scenarioName]
        fixture.configure(for: arguments)
        app.launchArguments += try seededSession("authorizationCodeGrant") + arguments
        app.launch()
        _ = visible("notes_load_error")
        XCTAssertTrue(app.buttons["home_retry"].isHittable)
        XCTAssertEqual(fixture.receipts.count, 1)
    }

    func emptyBody() throws {
        try launchHome(items: contractItems(emptyBody: true))
        _ = visible("notes_title_list")
        assertNoteCardFrames()
        let emptyBodyTitle = app.buttons.matching(identifier: "home_note_open")
            .matching(NSPredicate(format: "label == %@", "Empty body")).firstMatch
        XCTAssertTrue(emptyBodyTitle.waitForExistence(timeout: 15))
        XCTAssertTrue(app.staticTexts["Notes"].exists, "the approved section label must be exactly Notes")
        XCTAssertTrue(app.textFields["home_search_field"].exists, "the approved Home search field is missing")
        XCTAssertTrue(
            app.descendants(matching: .any).matching(identifier: "home_floating_add").firstMatch.exists,
            "the approved static Home floating plus is missing"
        )
        XCTAssertEqual(app.descendants(matching: .any).matching(identifier: "notes_body_excerpt").count, 3)
    }

    // XCTest auto-discovers methods with the `test` prefix; the contract's short names are kept above.
    func testLoading() throws { try loading() }
    func testPopulated() throws { try populated() }
    func testEmptyFolders() throws { try emptyFolders() }
    func testEmptyNotes() throws { try emptyNotes() }
    func testLoadError() throws { try loadError() }
    func testEmptyBody() throws { try emptyBody() }
}

// MARK: Contract fixtures

private extension AppTabsStructureTests {
    func homeItems() throws -> [[String: Any]] {
        let scenario = try SharedScenario.load("home-preview-items.json")
        try scenario.requireScenarioID("home-preview-items")
        guard let mock = (scenario.json["apiMocks"] as? [[String: Any]])?.first,
              let items = mock["response"] as? [[String: Any]] else {
            throw SharedScenarioError.malformed("home-preview-items.json#apiMocks[0].response")
        }
        return items
    }

    func contractNotes(emptyBody: Bool) -> [ContractNote] {
        [
            ContractNote(
                id: "project-synthesis",
                name: emptyBody ? "Empty body" : "Project synthesis",
                content: emptyBody ? "" : "Review the project plan and identify the next steps.",
                parentID: "ideas"
            ),
            ContractNote(
                id: "reading-list",
                name: "Reading list",
                content: "Form follows function, but thoughtful details make it useful.",
                parentID: "ideas"
            ),
            ContractNote(
                id: "shopping-list",
                name: "Shopping list",
                content: "Milk, bread and fresh fruit.",
                parentID: "ideas"
            ),
            ContractNote(
                id: "untitled-note",
                name: "Untitled note",
                content: "Kyoto architecture and museums to visit.",
                parentID: "work"
            )
        ]
    }

    func contractItems(emptyBody: Bool = false) throws -> [[String: Any]] {
        let base = try homeItems()
        guard let folderTemplate = base.first(where: { ($0["type"] as? String) == "folder" }),
              let noteTemplate = base.first(where: { ($0["type"] as? String) == "note" }) else {
            throw SharedScenarioError.malformed("home-preview-items.json#folder-and-note-templates")
        }
        let folders: [[String: Any]] = [
            ("ideas", "Ideas", "2026-03-04T00:00:00Z"),
            ("work", "Work", "2026-03-03T00:00:00Z"),
            ("travel", "Travel", "2026-03-02T00:00:00Z"),
            ("personal", "Personal", "2026-03-01T00:00:00Z")
        ].map { id, name, updatedAt in
            var item = folderTemplate
            item["id"] = id
            item["name"] = name
            item["parentId"] = NSNull()
            item["updatedAt"] = updatedAt
            return item
        }
        let notes: [[String: Any]] = contractNotes(emptyBody: emptyBody).enumerated().map { index, note in
            var item = noteTemplate
            item["id"] = note.id
            item["name"] = note.name
            item["content"] = note.content
            item["parentId"] = note.parentID
            item["updatedAt"] = "2026-03-0\(4 - index)T00:00:00Z"
            item["deletedAt"] = NSNull()
            return item
        }
        return folders + notes
    }
}
