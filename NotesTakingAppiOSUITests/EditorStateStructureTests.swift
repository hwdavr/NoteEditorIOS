import XCTest

// MARK: Structure — note-editor UI_contract.md states UI-01, UI-02, UI-03, UI-04, UI-06, UI-29 and UI-30

/// The editor states that open from a plain Home note or a New note. Frames are checked on the 390 x 844 pt screen.
/// Positions follow the state's layout file: the top bar holds back at y 62 to 118 and the bottom bar spans y 784 to
/// 844 in design/mockup_editor-ready.layout.json. The device safe areas move both bars, so the checks use bands.
final class EditorStateStructureTests: EditorJourneyTestCase {
    static let noteTitle = "Meeting notes"
    static let noteBody = "Discuss roadmap for the next release. Confirm priorities and share the updated timeline."
    static let noteID = "ui-structure-note"

    // state:editor-loading
    func testStructureOfEditorLoading() throws {
        _ = try openNote(hold: true, waitForEditor: false)
        let loading = app.descendants(matching: .any)
            .matching(NSPredicate(format: "label CONTAINS %@", "Loading note")).firstMatch
        XCTAssertTrue(loading.waitForExistence(timeout: 15), "The loading announcement label is missing")
        XCTAssertTrue(
            app.descendants(matching: .any)["editor_loading_skeleton"].exists, "The loading skeleton is missing"
        )
        XCTAssertFalse(app.buttons["editor_more"].isEnabled, "More is active while the note loads")
        XCTAssertFalse(app.textFields["editor_title"].exists, "The title field shows before the note loads")
        XCTAssertFalse(app.textViews["editor_body"].exists, "The body shows before the note loads")
        XCTAssertFalse(app.buttons["editor_tool_undo"].exists, "The toolbar shows before the note loads")
        assertTopBar(app.buttons["editor_back"])
        XCTAssertTrue(app.buttons["editor_more"].exists, "More is missing from the top bar")
        assertWindowIs390x844()
        fixture.releaseHeldResponses()
    }

    // state:editor-ready
    func testStructureOfEditorReady() throws {
        let (title, body) = try openNote()
        XCTAssertEqual(title.value as? String, Self.noteTitle, "The title is not the stored title")
        XCTAssertEqual(body.value as? String, Self.noteBody, "The body is not the stored body")
        XCTAssertTrue(title.isHittable, "The title is not hittable")
        XCTAssertTrue(body.isHittable, "The body is not hittable")
        XCTAssertLessThan(title.frame.minY, body.frame.minY, "The body is not below the title")
        XCTAssertFalse(app.staticTexts["editor_sync_status"].exists, "A sync status shows before any edit")
        XCTAssertTrue(app.buttons["editor_more"].isEnabled, "More is disabled on an editable note")
        let more = app.buttons["editor_more"].frame
        XCTAssertEqual(more.width, 48, accuracy: 1, "More is not a 48 pt target")
        XCTAssertEqual(more.height, 48, accuracy: 1, "More is not a 48 pt target")
        assertTopBar(app.buttons["editor_back"])
        assertToolbarDisabled()
        assertWindowIs390x844()
    }

    // state:editor-new
    func testStructureOfEditorNew() throws {
        let scenario = try SharedScenario.load("home-preview-items.json")
        let (title, body) = try launchNewDraftEditor(scenario: scenario, writeFailure: "none")
        XCTAssertTrue(title.isHittable, "The empty title is not hittable")
        XCTAssertTrue(body.isHittable, "The empty body is not hittable")
        XCTAssertLessThan(title.frame.minY, body.frame.minY, "The body is not below the title")
        XCTAssertFalse(app.staticTexts["editor_sync_status"].exists, "A sync status shows before the first edit")
        assertTopBar(app.buttons["editor_back"])
        assertToolbarDisabled()
        assertWindowIs390x844()
    }

    // state:editor-load-error
    func testStructureOfEditorLoadError() throws {
        _ = try openNote(detailStatus: 500, waitForEditor: false)
        let retry = app.buttons["editor_load_retry"]
        XCTAssertTrue(retry.waitForExistence(timeout: 15), "Retry is missing")
        XCTAssertTrue(retry.isHittable, "Retry is not hittable")
        XCTAssertGreaterThanOrEqual(retry.frame.height, 43, "Retry is below the 48 pt target")
        XCTAssertEqual(retry.frame.midX, 195, accuracy: 8, "Retry is not centred")
        let message = app.descendants(matching: .any)
            .matching(NSPredicate(format: "label CONTAINS %@", "Could not load note")).firstMatch
        XCTAssertTrue(message.exists, "The load error message is missing")
        XCTAssertFalse(app.textFields["editor_title"].exists, "The title shows in the load error state")
        XCTAssertFalse(app.buttons["editor_tool_undo"].exists, "The toolbar shows in the load error state")
        assertTopBar(app.buttons["editor_back"])
        assertWindowIs390x844()
    }

    // state:editor-readonly
    func testStructureOfEditorReadOnly() throws {
        let (title, body) = try openNote(accessRole: "read_only")
        XCTAssertFalse(title.isEnabled, "A read-only title is editable")
        XCTAssertFalse(body.isEnabled, "A read-only body is editable")
        XCTAssertTrue(
            app.staticTexts["editor_sync_status"].label.contains("Read-only"),
            "The read-only status is missing"
        )
        XCTAssertEqual(title.value as? String, Self.noteTitle, "The read-only title is not the stored title")
        XCTAssertEqual(body.value as? String, Self.noteBody, "The read-only body is not the stored body")
        assertTopBar(app.buttons["editor_back"])
        assertToolbarDisabled()
        assertWindowIs390x844()
    }

    // state:editor-pending-sync
    func testStructureOfEditorPendingSync() throws {
        let held = FixtureRoute(method: "PATCH", path: "/v1/notes/\(Self.noteID)", status: 500, hold: true)
        let (title, body) = try openNote(routes: [held])
        retype(body, deleting: 0, typing: " Pending")
        assertPendingSyncStatus()
        dismissKeyboard(body)
        XCTAssertEqual(title.value as? String, Self.noteTitle, "The title changed in the pending-sync state")
        XCTAssertTrue(app.buttons["editor_more"].exists, "More is missing in the pending-sync state")
        assertTopBar(app.buttons["editor_back"])
        assertToolbarDisabled()
        assertWindowIs390x844()
        fixture.releaseHeldResponses()
    }

    // state:editor-new-pending-sync
    func testStructureOfEditorNewPendingSync() throws {
        let scenario = try SharedScenario.load("home-preview-items.json")
        let (title, body) = try launchNewDraftEditor(scenario: scenario, writeFailure: "none")
        retype(body, deleting: 0, typing: "Discuss roadmap for the next release.")
        assertPendingSyncStatus()
        dismissKeyboard(body)
        XCTAssertTrue(title.exists, "The title is missing in the new pending-sync state")
        XCTAssertTrue(app.buttons["editor_more"].exists, "More is missing in the new pending-sync state")
        assertTopBar(app.buttons["editor_back"])
        assertToolbarDisabled()
        assertWindowIs390x844()
    }

    // MARK: Helpers

    /// Opens a Home note through the production route. `detailStatus` answers the editor's own load; `hold` withholds
    /// that answer so the editor stays in its loading state. `routes` answer later requests in the same scenario.
    private func openNote(
        title: String = EditorStateStructureTests.noteTitle,
        body: String = EditorStateStructureTests.noteBody,
        accessRole: String = "full_access",
        detailStatus: Int = 200,
        hold: Bool = false,
        routes: [FixtureRoute] = [],
        waitForEditor: Bool = true
    ) throws -> (XCUIElement, XCUIElement) {
        let scenario = try SharedScenario.load("home-preview-items.json")
        let items = try structureItems(from: scenario, title: title, body: body, accessRole: accessRole)
        let scenarioName = "editor-structure"
        let home = try NotesFixture.homePreviewSteps(scenario: scenario, items: items)[0]
        let encoded = try JSONSerialization.data(withJSONObject: items)
        let detail = NotesStep(
            authorization: home.authorization,
            status: detailStatus,
            body: detailStatus == 200 ? encoded : Data("{}".utf8),
            hold: hold
        )
        fixture.registerNotesSteps([home, detail], scenario: scenarioName)
        fixture.register(routes, scenario: scenarioName)
        let arguments = [LoopbackFixtureServer.scenarioArgument, scenarioName]
        fixture.configure(for: arguments)
        app.launchArguments += try seededSession("authorizationCodeGrant") + arguments
        app.launch()

        XCTAssertTrue(app.buttons["home_floating_add"].waitForExistence(timeout: 20), "Home did not open")
        let card = app.buttons.matching(identifier: "home_note_open")
            .matching(NSPredicate(format: "label CONTAINS %@", title)).firstMatch
        XCTAssertTrue(card.waitForExistence(timeout: 15), "The fixture note was not visible on Home")
        card.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        let editorTitle = app.textFields["editor_title"]
        let editorBody = app.textViews["editor_body"]
        if waitForEditor {
            XCTAssertTrue(editorTitle.waitForExistence(timeout: 15), "The production editor did not open")
            XCTAssertTrue(editorBody.waitForExistence(timeout: 15), "The production editor body did not appear")
        }
        return (editorTitle, editorBody)
    }

    /// The shared Home list with its first note replaced by the structure fixture note.
    private func structureItems(
        from scenario: SharedScenario, title: String, body: String, accessRole: String
    ) throws -> [[String: Any]] {
        guard let mock = (scenario.json["apiMocks"] as? [[String: Any]])?.first,
              let sourceItems = mock["response"] as? [[String: Any]],
              let source = sourceItems.first(where: { $0["id"] as? String == "note-1" }) else {
            throw SharedScenarioError.malformed("home-preview-items.json#apiMocks[0].response.note-1")
        }
        var selected = source
        selected["id"] = Self.noteID
        selected["name"] = title
        selected["content"] = body
        selected["accessRole"] = accessRole
        return sourceItems.map { ($0["id"] as? String) == "note-1" ? selected : $0 }
    }

    /// Waits for the locally saved status. The remote save is held, so the status cannot move on to a synced state.
    private func assertPendingSyncStatus() {
        let status = app.staticTexts["editor_sync_status"]
        let pending = XCTNSPredicateExpectation(
            predicate: NSPredicate(format: "label CONTAINS[c] %@", "pending sync"), object: status
        )
        XCTAssertEqual(
            XCTWaiter.wait(for: [pending], timeout: 15), .completed, "The sync status never showed Pending sync"
        )
    }

    /// Drags from the body down across the keyboard, as the body keyboard-dismiss test does.
    private func dismissKeyboard(_ body: XCUIElement) {
        guard app.keyboards.firstMatch.exists else { return }
        body.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.3)).press(
            forDuration: 0.1,
            thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.97))
        )
        XCTAssertTrue(app.keyboards.firstMatch.waitForNonExistence(timeout: 10), "The keyboard stayed open")
    }
}
