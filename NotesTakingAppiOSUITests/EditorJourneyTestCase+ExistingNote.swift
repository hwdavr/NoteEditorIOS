import XCTest

// Opens an existing Home note in the production editor. Shared by the existing-note journey and state tests.

extension EditorJourneyTestCase {
    func editorItems(
        from scenario: SharedScenario,
        id: String,
        title: String,
        body: String,
        accessRole: String = "full_access"
    ) throws -> [[String: Any]] {
        guard let mock = (scenario.json["apiMocks"] as? [[String: Any]])?.first,
              let sourceItems = mock["response"] as? [[String: Any]],
              let source = sourceItems.first(where: { $0["id"] as? String == "note-1" }) else {
            throw SharedScenarioError.malformed("home-preview-items.json#apiMocks[0].response.note-1")
        }
        var selected = source
        selected["id"] = id
        selected["name"] = title
        selected["content"] = body
        selected["accessRole"] = accessRole
        let items = sourceItems.map { ($0["id"] as? String) == "note-1" ? selected : $0 }
        return items
    }

    @discardableResult
    func launchExistingEditor(
        scenario: SharedScenario,
        id: String,
        title: String,
        body: String,
        accessRole: String = "full_access",
        detailStatuses: [Int] = [200],
        detailContents: [String]? = nil,
        waitForEditor: Bool = true
    ) throws -> (XCUIElement, XCUIElement) {
        let items = try editorItems(from: scenario, id: id, title: title, body: body, accessRole: accessRole)
        let scenarioName = "editor-acceptance"
        let home = try NotesFixture.homePreviewSteps(scenario: scenario, items: items)[0]
        let encodedItems = try JSONSerialization.data(withJSONObject: items)
        let details = detailStatuses.enumerated().map { index, status in
            let content = detailContents?[index] ?? (status == 200 ? String(data: encodedItems,
                    encoding: .utf8)! : "{}")
            return NotesStep(
                authorization: home.authorization,
                status: status,
                body: Data(content.utf8),
                hold: false
            )
        }
        fixture.registerNotesSteps([home] + details, scenario: scenarioName)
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

    func assertPendingSync() {
        let status = app.staticTexts["editor_sync_status"]
        let pending = XCTNSPredicateExpectation(
            predicate: NSPredicate(format: "label CONTAINS[c] %@", "pending sync"), object: status
        )
        XCTAssertEqual(XCTWaiter.wait(for: [pending], timeout: 15), .completed)
    }
}
