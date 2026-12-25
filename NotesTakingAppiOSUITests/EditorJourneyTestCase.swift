import XCTest

// Shared base for the editor journey classes (US-1 and US-2). Each split test file subclasses it under its own name,
// so every file is its own XCTestCase class. This base declares no test methods.

/// Fixture, launch, and wait helpers shared by the editor journey test classes.
class EditorJourneyTestCase: UITestHTTPTestCase {
    let scenarioName = "editor-draft"
    let draftTitle = "Journey draft title"
    let draftBody = "Journey draft body"

    static let saveScenario = "editor-save"

    /// US-2 drafts sync on edit, so the only mutation a draft may send is the creation of its own note.
    func assertOnlyDraftCreation(_ message: String, file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertTrue(
            fixture.receipts.allSatisfy { $0.method == "GET" || ($0.method == "POST" && $0.path == "/v1/notes") },
            message, file: file, line: line
        )
    }

    func launchNewDraftEditor(
        scenario: SharedScenario,
        writeFailure: String
    ) throws -> (XCUIElement, XCUIElement) {
        fixture.registerNotesSteps(try NotesFixture.homePreviewSteps(scenario: scenario), scenario: scenarioName)
        let createReplay = try SharedScenario.load("note-editor-create-replay.json")
        fixture.register([try NotesFixture.createRoute(from: createReplay, hold: true)], scenario: scenarioName)
        let scenarioArguments = [LoopbackFixtureServer.scenarioArgument, scenarioName]
        fixture.configure(for: scenarioArguments)
        app.launchArguments += try seededSession("authorizationCodeGrant")
            + scenarioArguments + ["-UITestDraftWriteFailure", writeFailure]
        app.launch()

        XCTAssertTrue(app.buttons["home_floating_add"].waitForExistence(timeout: 20), "Home did not open")
        app.buttons["home_floating_add"].tap()
        let title = app.textFields["editor_title"]
        let body = app.textViews["editor_body"]
        XCTAssertTrue(title.waitForExistence(timeout: 15), "New note did not open the production editor")
        XCTAssertTrue(body.waitForExistence(timeout: 15), "The production editor body did not appear")
        return (title, body)
    }

    /// Per-run suffix: the app keeps local drafts per account, so note IDs must not repeat across runs.
    var runTag: String { String(accountScope.prefix(8)).lowercased() }
    var noteSyncID: String { "note-sync-\(runTag)" }
    var noteOtherID: String { "note-other-\(runTag)" }

    /// The shared `saved` server copy, re-keyed to this run's note ID.
    func savedCopy(_ id: String) throws -> [String: Any] {
        var item = try NotesFixture.syncSavedItem()
        item["id"] = id
        return item
    }

    /// A version-1 document with the given paragraphs, serialized as the app stores it.
    func paragraphDocument(_ paragraphs: [(id: String, text: String)]) throws -> String {
        let blocks: [[String: Any]] = paragraphs.map {
            ["id": $0.id, "type": "paragraph", "children": [["text": $0.text, "marks": []]], "checked": false]
        }
        let data = try JSONSerialization.data(withJSONObject: ["version": 1, "blocks": blocks], options: [.sortedKeys])
        return String(data: data, encoding: .utf8) ?? ""
    }

    /// A Home note with the shared sync-save item's fields, overriding its identity and text.
    func noteItem(id: String, name: String, content: String, version: Int) throws -> [String: Any] {
        var item = try NotesFixture.syncSavedItem()
        item["id"] = id
        item["name"] = name
        item["content"] = content
        item["version"] = version
        item["lastSyncedVersion"] = version
        return item
    }

    /// Ordered Home-list answers: the first GET gets `items`, later GETs (Home refresh, reopening) get each refetch.
    func homeSteps(_ items: [[String: Any]]) throws -> [NotesStep] {
        let scenario = try SharedScenario.load("home-preview-items.json")
        try scenario.requireScenarioID("home-preview-items")
        return try NotesFixture.homePreviewSteps(scenario: scenario, items: items)
    }

    /// Launches (or relaunches) the app on Home. The first GET is the Home list; the next GET is the editor's own
    /// load of the opened note, which answers with `items` too; later GETs (Home refresh, reopening) get `refetches`.
    /// `patchOutcomes` answers the note's saves in order from `scenario` (the loaded `note-editor-sync-save.json`);
    /// `afterEditor` are GET steps taken after the editor's own load, such as the latest-version load of conflict
    /// recovery.
    func launchSaveHome(
        scenario: SharedScenario,
        items: [[String: Any]],
        refetches: [[[String: Any]]] = [],
        patchOutcomes: [String] = ["saved"],
        afterEditor: [NotesStep] = [],
        heldPatch: Int? = nil,
        extraArguments: [String] = []
    ) throws {
        try prepareSaveHome(scenario: scenario, items: items, refetches: refetches, patchOutcomes: patchOutcomes,
                            afterEditor: afterEditor, heldPatch: heldPatch, extraArguments: extraArguments)
        app.launch()
        XCTAssertTrue(app.buttons["home_floating_add"].waitForExistence(timeout: 20), "Home did not open")
    }

    /// Everything `launchSaveHome` does before the app starts.
    func prepareSaveHome(
        scenario: SharedScenario,
        items: [[String: Any]],
        refetches: [[[String: Any]]] = [],
        patchOutcomes: [String] = ["saved"],
        afterEditor: [NotesStep] = [],
        heldPatch: Int? = nil,
        extraArguments: [String] = []
    ) throws {
        var steps = try homeSteps(items) + homeSteps(items) + afterEditor
        for refetch in refetches { steps += try homeSteps(refetch) }
        fixture.registerNotesSteps(steps, scenario: Self.saveScenario)
        // `heldPatch` names the save (by its index in `patchOutcomes`) whose response is withheld until the test
        // releases it.
        fixture.register(try patchOutcomes.enumerated().map { index, outcome in
            let route = try NotesFixture.syncRoute(from: scenario, outcome: outcome, id: noteSyncID)
            return FixtureRoute(
                method: route.method, path: route.path, status: route.status, body: route.body,
                headers: route.headers, hold: index == heldPatch
            )
        }, scenario: Self.saveScenario)
        let arguments = [LoopbackFixtureServer.scenarioArgument, Self.saveScenario]
        fixture.configure(for: arguments)
        app.terminate()
        app.launchArguments = ["-UITesting", "-UITestAPIBaseURL", fixture.baseURL.absoluteString]
            + (try seededSession("authorizationCodeGrant")) + arguments + extraArguments
    }

    /// Opens the Home note whose card label contains `text` and returns once its card was tapped.
    func openHomeNote(containing text: String) {
        let card = app.buttons.matching(identifier: "home_note_open")
            .matching(NSPredicate(format: "label CONTAINS %@", text)).firstMatch
        XCTAssertTrue(card.appears(within: 15), "No Home note shows \(text)")
        card.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
    }

    /// Moves the caret to the end of the text and deletes `count` characters before typing `text`. A multi-line body
    /// is tapped at the end of its second line, above the keyboard.
    func retype(_ element: XCUIElement, deleting count: Int, typing text: String, multiline: Bool = false) {
        if multiline {
            // Right of the second line's text, above the keyboard: the caret lands at the end of that line.
            element.coordinate(withNormalizedOffset: CGVector(dx: 0.9, dy: 0.055)).tap()
        } else {
            element.coordinate(withNormalizedOffset: CGVector(dx: 0.95, dy: 0.95)).tap()
        }
        if count > 0 { element.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: count)) }
        if !text.isEmpty { element.typeText(text) }
    }

    /// Types at the caret that the previous edit left at the end of the text, without tapping the field again: a tap
    /// on a multi-line body can land on another line. The field keeps keyboard focus from the previous edit.
    func retypeAtCaret(_ element: XCUIElement, deleting count: Int, typing text: String) {
        element.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: count) + text)
    }

    /// Polls the fixture receipts until a request with `method` and `path` arrived or the timeout passed.
    func waitForReceipt(_ method: String, path: String, timeout: TimeInterval = 15) -> Bool {
        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline {
            if fixture.receipts.contains(where: { $0.method == method && $0.path == path }) { return true }
            Thread.sleep(forTimeInterval: 0.2)
        }
        return false
    }

    func jsonObject(_ text: String?) throws -> [String: Any] {
        let data = Data((text ?? "").utf8)
        return try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
    }

    /// `block-id=text` for each paragraph block of a stored document, in order.
    func paragraphs(of content: String?) throws -> [String] {
        let document = try jsonObject(content)
        let blocks = try XCTUnwrap(document["blocks"] as? [[String: Any]])
        return blocks.map { block in
            let children = block["children"] as? [[String: Any]] ?? []
            return "\(block["id"] as? String ?? "")=\(children.compactMap { $0["text"] as? String }.joined())"
        }
    }

    var patchReceipts: [FixtureReceipt] { fixture.receipts.filter { $0.method == "PATCH" } }

    /// The draft note as the first Home item: title "Draft", two paragraphs at version 1.
    func draftItem() throws -> [String: Any] {
        try noteItem(
            id: noteSyncID, name: "Draft", content: try paragraphDocument([("block-1", "First"), ("block-2", "Draft")]),
            version: 1
        )
    }

    /// Edits the open draft to "Plan" and "First / Second" and waits until its first save was sent. The title edit
    /// autosaves 800 ms after it, so a first save answered with a conflict would lock the body while it is still being
    /// typed; `answerAfterEdit` therefore needs the first save held (`heldPatch: 0`) and releases it only once both
    /// edits are typed.
    func editDraftAndWaitForFirstSave(answerAfterEdit: Bool = false) {
        let title = app.textFields["editor_title"]
        let body = app.textViews["editor_body"]
        XCTAssertTrue(title.waitForExistence(timeout: 15), "The production editor did not open")
        XCTAssertTrue(body.waitForExistence(timeout: 15), "The production editor body did not appear")
        retype(title, deleting: 5, typing: "Plan")
        retype(body, deleting: 5, typing: "Second", multiline: true)
        XCTAssertTrue(waitForReceipt("PATCH", path: "/v1/notes/\(noteSyncID)"), "The edited note was never sent")
        if answerAfterEdit { fixture.releaseHeldResponses() }
    }

    /// Polls the fixture receipts until `count` saves of this note arrived or the timeout passed.
    func waitForPatches(_ count: Int, timeout: TimeInterval = 15) -> Bool {
        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline {
            if patchReceipts.count >= count { return true }
            Thread.sleep(forTimeInterval: 0.2)
        }
        return patchReceipts.count >= count
    }

    /// Polls until the element exists and is enabled, or the timeout passed.
    func waitUntilEnabled(_ element: XCUIElement, timeout: TimeInterval = 10) -> Bool {
        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline {
            if element.exists && element.isEnabled { return true }
            Thread.sleep(forTimeInterval: 0.2)
        }
        return element.exists && element.isEnabled
    }

    /// The Folders tree items of `folders-tree-items.json`: Work (with Roadmap inside), and Ideas.
    func folderTreeItems() throws -> [[String: Any]] {
        let scenario = try SharedScenario.load("folders-tree-items.json")
        let mocks = scenario.json["apiMocks"] as? [[String: Any]] ?? []
        return try XCTUnwrap(mocks.first?["response"] as? [[String: Any]])
    }

    /// The `created` outcome of `note-editor-create-replay.json`, re-keyed to the Work folder. Held until the test
    /// has read the client ID the app sent and scripted the list steps that carry it.
    func createdRoute(from scenario: SharedScenario) throws -> FixtureRoute {
        let route = try NotesFixture.createRoute(from: scenario, outcome: "created", hold: true)
        var json = try jsonObject(String(data: route.body, encoding: .utf8) ?? "")
        json["parentId"] = "work"
        let data = try JSONSerialization.data(withJSONObject: json, options: [.sortedKeys])
        return FixtureRoute(method: route.method, path: route.path, status: route.status, body: data, hold: route.hold)
    }

    /// The newer server copy a 409 carries (`note-editor-sync-save.json` `conflict`), re-keyed to this run's note ID.
    func conflictCopy() throws -> [String: Any] {
        var item = try NotesFixture.syncConflictItem()
        item["id"] = noteSyncID
        return item
    }

    /// One GET step for the latest-version load: the server copy when `status` is 200, otherwise a failed load.
    func latestStep(_ status: Int = 200) throws -> NotesStep {
        let okStep = try XCTUnwrap(homeSteps([try conflictCopy()]).first)
        return NotesStep(
            authorization: okStep.authorization, status: status,
            body: status == 200 ? okStep.body : Data("{}".utf8), hold: false
        )
    }

    // MARK: Structure checks shared by the editor state tests

    static let disabledTools = ["editor_tool_undo", "editor_tool_redo"]
    static let topBarCentreBand: ClosedRange<CGFloat> = 40 ... 140
    static let bottomBarCentreBand: ClosedRange<CGFloat> = 740 ... 844

    /// The back control sits in the top bar, below the status bar.
    func assertTopBar(_ back: XCUIElement) {
        XCTAssertTrue(back.waitForExistence(timeout: 15), "editor_back is missing")
        XCTAssertTrue(back.isHittable, "editor_back is not hittable")
        XCTAssertTrue(
            Self.topBarCentreBand.contains(back.frame.midY),
            "editor_back centre y \(back.frame.midY) is outside the top bar"
        )
    }

    /// Behind a scrim or a sheet the back control may not be hittable, so only its presence and band are checked.
    func assertTopBarBehindScrim(_ back: XCUIElement) {
        XCTAssertTrue(back.waitForExistence(timeout: 15), "editor_back is missing behind the overlay")
        XCTAssertTrue(
            Self.topBarCentreBand.contains(back.frame.midY),
            "editor_back centre y \(back.frame.midY) is outside the top bar"
        )
    }

    /// Every toolbar tool is present and disabled, and the fixed history tools sit in the bottom bar.
    func assertToolbarDisabled() {
        for identifier in Self.disabledTools {
            let tool = app.buttons[identifier]
            XCTAssertTrue(tool.waitForExistence(timeout: 10), "\(identifier) is missing")
            XCTAssertFalse(tool.isEnabled, "\(identifier) is enabled")
            XCTAssertTrue(
                Self.bottomBarCentreBand.contains(tool.frame.midY),
                "\(identifier) centre y \(tool.frame.midY) is outside the bottom bar"
            )
        }
    }

    /// The toolbar or the format row sits directly above the keyboard: its bottom edge meets the keyboard top.
    func assertToolbarAboveKeyboard(
        _ keyboard: XCUIElement, identifier: String = "editor_tool_format", insetBelowControl: CGFloat = 0,
        file: StaticString = #filePath, line: UInt = #line
    ) {
        let tool = app.buttons[identifier]
        XCTAssertTrue(
            tool.waitForExistence(timeout: 10), "\(identifier) is missing over the keyboard", file: file, line: line
        )
        XCTAssertLessThanOrEqual(tool.frame.maxY, keyboard.frame.minY, "\(identifier) overlaps the keyboard",
                                 file: file, line: line)
        // The XCUI keyboard element starts below the 44 pt predictive (QuickType) bar, which belongs to the keyboard.
        // The toolbar sits 4 pt above the bar, or 4 pt above the keys when the bar is off: two exact bands.
        let gap = keyboard.frame.minY - tool.frame.maxY - insetBelowControl
        let bars: [CGFloat] = [0, Self.predictiveBarHeight]
        XCTAssertTrue(
            bars.contains { abs(gap - ($0 + Self.toolbarKeyboardPadding)) <= 1.5 },
            "\(identifier) \(tool.frame) is \(gap) pt above the keyboard \(keyboard.frame), not directly above it "
            + "(expected \(Self.toolbarKeyboardPadding) pt, or that plus the \(Self.predictiveBarHeight) pt predictive "
            + "bar); window \(app.windows.firstMatch.frame)", file: file, line: line
        )
    }

    /// The format row is 52 pt tall and centres its 48 pt controls, so a control ends 2 pt above the row's bottom.
    static let formatRowControlInset: CGFloat = 2
    static let predictiveBarHeight: CGFloat = 44
    static let toolbarKeyboardPadding: CGFloat = 4

    func assertWindowIs390x844() {
        let size = app.windows.firstMatch.frame.size
        XCTAssertEqual(size.width, 390, accuracy: 1, "The window width is not 390 pt")
        XCTAssertEqual(size.height, 844, accuracy: 1, "The window height is not 844 pt")
    }

    /// Both dialog actions have equal widths and a 16 pt gap, the first one on the leading side.
    func assertPairedDialogActions(_ first: XCUIElement, _ second: XCUIElement) {
        XCTAssertEqual(first.frame.width, second.frame.width, accuracy: 1, "The dialog actions have unequal widths")
        XCTAssertEqual(second.frame.minX - first.frame.maxX, 16, accuracy: 4, "The dialog actions are not 16 pt apart")
    }

    /// Any element with the identifier, whatever its type.
    func element(_ identifier: String) -> XCUIElement {
        app.descendants(matching: .any)[identifier]
    }

    /// The first element, of any type, whose label contains `fragment`.
    func textElement(containing fragment: String) -> XCUIElement {
        app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", fragment)).firstMatch
    }
}

extension XCUIElement {
    /// Whether the element exists before the timeout. `waitForExistence` first looks after a full second; this looks
    /// at once.
    func appears(within timeout: TimeInterval) -> Bool {
        let deadline = Date().addingTimeInterval(timeout)
        while !exists {
            guard Date() < deadline else { return false }
            Thread.sleep(forTimeInterval: 0.1)
        }
        return true
    }
}
