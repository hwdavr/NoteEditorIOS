import XCTest

/// Reads the ordered Notes steps, renewal responses and session seeds of `notes-authenticated-titles.json` and
/// `auth0-token-grants.json`. The app target holds no fixture data; every value below comes from the shared files.
enum NotesFixture {
    static let titlesFile = "notes-authenticated-titles.json"
    static let grantsFile = "auth0-token-grants.json"

    /// Ordered `GET /v1/items` steps of one case. `holdFirst` withholds the first response until the test releases it.
    static func steps(_ caseName: String, holdFirst: Bool = false) throws -> [NotesStep] {
        let notes = try SharedScenario.load(titlesFile).caseNamed(caseName)["notes"] as? [[String: Any]] ?? []
        return try notes.enumerated().map { index, step in
            guard let authorization = step["authorization"] as? String, let status = step["status"] as? Int else {
                throw SharedScenarioError.malformed("\(titlesFile)#\(caseName)")
            }
            let body: Data
            if let text = step["body"] as? String {
                body = Data(text.utf8)
            } else if let json = step["body"] {
                body = try JSONSerialization.data(withJSONObject: json, options: [.fragmentsAllowed])
            } else {
                body = Data()
            }
            let hold = ((step["hold"] as? Bool) ?? false) || (holdFirst && index == 0)
            return NotesStep(authorization: authorization, status: status, body: body, hold: hold)
        }
    }

    /// A loopback answer sourced from the approved mixed account fixture, with the access token from its shared grant.
    static func homePreviewSteps(
        scenario suppliedScenario: SharedScenario? = nil,
        items overrideItems: [[String: Any]]? = nil,
        holdFirst: Bool = false
    ) throws -> [NotesStep] {
        let scenario = try suppliedScenario ?? SharedScenario.load("home-preview-items.json")
        try scenario.requireScenarioID("home-preview-items")
        guard let mock = (scenario.json["apiMocks"] as? [[String: Any]])?.first,
              let status = mock["status"] as? Int,
              let response = mock["response"] else {
            throw SharedScenarioError.malformed("home-preview-items.json#apiMocks[0]")
        }
        let grants = try SharedScenario.load(grantsFile)
        let grant = try grants.caseNamed("authorizationCodeGrant")
        guard let tokens = grant["tokens"] as? [String: Any],
              let authorization = tokens["accessToken"] as? String else {
            throw SharedScenarioError.malformed("\(grantsFile)#authorizationCodeGrant.tokens.accessToken")
        }
        let items = overrideItems ?? response as? [[String: Any]]
        guard let items else { throw SharedScenarioError.malformed("home-preview-items.json#apiMocks[0].response") }
        let body = try JSONSerialization.data(withJSONObject: items)
        return [NotesStep(authorization: authorization, status: status, body: body, hold: holdFirst)]
    }

    /// Arguments for the `-UITestRenewal` composition that answer the case's refresh grant with the fixture response
    /// named by `key`. Optional values the fixture omits stay omitted, so the app keeps its earlier values.
    static func renewalArguments(key: String?, subject: String) throws -> [String] {
        guard let key else { return [] }
        let responses = try SharedScenario.load(titlesFile).json["renewalResponses"] as? [String: Any] ?? [:]
        guard let response = responses[key] as? [String: Any], let status = response["status"] as? Int else {
            throw SharedScenarioError.malformed("\(titlesFile)#renewalResponses.\(key)")
        }
        guard status == 200 else {
            return ["-UITestRenewal", status == 503 ? "temporary" : "rejected"]
        }
        let body = response["body"] as? [String: Any] ?? [:]
        var grant: [String: Any] = ["subject": subject]
        grant["accessToken"] = body["access_token"]
        if let refresh = body["refresh_token"] as? String, !refresh.isEmpty { grant["refreshToken"] = refresh }
        if let identity = body["id_token"] as? String, !identity.isEmpty { grant["idToken"] = identity }
        let data = try JSONSerialization.data(withJSONObject: grant)
        let grantJSON = try XCTUnwrap(String(bytes: data, encoding: .utf8))
        return ["-UITestRenewal", "succeed", "-UITestRenewalGrant", grantJSON]
    }

    /// The `POST /v1/notes` outcome named `outcome` in `note-editor-create-replay.json`. `hold` keeps the request in
    /// flight so the draft stays pending sync while the test inspects the screen.
    static func createRoute(from scenario: SharedScenario, outcome: String = "created", hold: Bool = false) throws
        -> FixtureRoute {
        let file = "note-editor-create-replay.json"
        let mocks = scenario.json["apiMocks"] as? [[String: Any]] ?? []
        guard let mock = mocks.first(where: { $0["name"] as? String == outcome }),
              let status = mock["status"] as? Int,
              let response = mock["response"] else {
            throw SharedScenarioError.malformed("\(file)#apiMocks.\(outcome)")
        }
        let body: Data
        if let text = response as? String {
            body = Data(text.utf8)
        } else {
            body = try JSONSerialization.data(withJSONObject: response, options: [.fragmentsAllowed])
        }
        return FixtureRoute(method: "POST", path: "/v1/notes", status: status, body: body, hold: hold)
    }

    static let syncFile = "note-editor-sync-save.json"

    /// The `saved` outcome of `note-editor-sync-save.json`: the server copy a merged save returns.
    static func syncSavedItem() throws -> [String: Any] {
        guard let response = try syncMock(SharedScenario.load(syncFile), "saved")["response"] as? [String: Any],
              let item = response["item"] as? [String: Any] else {
            throw SharedScenarioError.malformed("note-editor-sync-save.json#apiMocks.saved.response.item")
        }
        return item
    }

    /// The `conflict` outcome of `note-editor-sync-save.json`: the newer server copy a 409 carries.
    static func syncConflictItem() throws -> [String: Any] {
        guard let response = try syncMock(SharedScenario.load(syncFile), "conflict")["response"] as? [String: Any],
              let item = response["item"] as? [String: Any] else {
            throw SharedScenarioError.malformed("note-editor-sync-save.json#apiMocks.conflict.response.item")
        }
        return item
    }

    /// The `PATCH /v1/notes/{id}` outcome named `outcome` in `scenario` (`note-editor-sync-save.json`), for the note `id`.
    static func syncRoute(from scenario: SharedScenario, outcome: String, id: String) throws -> FixtureRoute {
        let mock = try syncMock(scenario, outcome)
        guard let status = mock["status"] as? Int, let response = mock["response"] else {
            throw SharedScenarioError.malformed("note-editor-sync-save.json#apiMocks.\(outcome)")
        }
        let body: Data
        if let text = response as? String {
            body = Data(text.utf8)
        } else {
            body = try JSONSerialization.data(withJSONObject: response, options: [.fragmentsAllowed])
        }
        return FixtureRoute(method: mock["method"] as? String ?? "PATCH", path: "/v1/notes/\(id)", status: status, body: body)
    }

    private static func syncMock(_ scenario: SharedScenario, _ outcome: String) throws -> [String: Any] {
        let mocks = scenario.json["apiMocks"] as? [[String: Any]] ?? []
        guard let mock = mocks.first(where: { $0["name"] as? String == outcome }) else {
            throw SharedScenarioError.malformed("\(syncFile)#apiMocks.\(outcome)")
        }
        return mock
    }

    /// Subject of the session seed `session` from `auth0-token-grants.json`.
    static func subject(ofSession session: String) throws -> String {
        guard let subject = try SharedScenario.load(grantsFile).caseNamed(session)["subject"] as? String else {
            throw SharedScenarioError.malformed("\(grantsFile)#\(session)")
        }
        return subject
    }
}
