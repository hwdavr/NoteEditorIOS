import Foundation
import Testing
@testable import NotesTakingAppiOS

/// Ordered Notes answers for one test. Each request is matched to the first unused step whose authorization equals its
/// bearer token; a held step is withheld until the test releases it. Receipts keep the matched step index only.
final class NotesStubScript: @unchecked Sendable {
    struct RequestReceipt: Equatable {
        let method: String
        let path: String
        let query: String?
        let hasBearerAuthorization: Bool
    }

    struct Step {
        let authorization: String
        let status: Int
        let body: Data
        let hold: Bool
    }

    enum Answer {
        case deliver(Step)
        case held
        case unmatched
    }

    private struct Withheld {
        let step: Step
        let proto: NotesStubURLProtocol
    }

    private let lock = NSLock()
    private let steps: [Step]
    private var used = Set<Int>()
    private var withheld: [Withheld] = []
    private var waiters: [CheckedContinuation<Void, Never>] = []
    private var matched: [Int?] = []
    private var requests: [RequestReceipt] = []

    init(steps: [Step]) {
        self.steps = steps
    }

    /// Matched step index per request, in arrival order; `nil` for a request no step answered.
    var receiptSteps: [Int?] { lock.withLock { matched } }

    var requestReceipts: [RequestReceipt] { lock.withLock { requests } }

    var unmatchedCount: Int { lock.withLock { matched.filter { $0 == nil }.count } }

    func answer(request: URLRequest, token: String, proto: NotesStubURLProtocol) -> Answer {
        lock.lock()
        requests.append(RequestReceipt(
            method: request.httpMethod ?? "",
            path: request.url?.path ?? "",
            query: request.url?.query,
            hasBearerAuthorization: (request.value(forHTTPHeaderField: "Authorization") ?? "").hasPrefix("Bearer ")
        ))
        guard let index = steps.indices.first(where: { !used.contains($0) && steps[$0].authorization == token }) else {
            matched.append(nil)
            lock.unlock()
            return .unmatched
        }
        used.insert(index)
        matched.append(index)
        let step = steps[index]
        guard step.hold else {
            lock.unlock()
            return .deliver(step)
        }
        withheld.append(Withheld(step: step, proto: proto))
        let resumable = waiters
        waiters = []
        lock.unlock()
        resumable.forEach { $0.resume() }
        return .held
    }

    /// Returns once a request has been withheld by a held step.
    func waitUntilHeld() async {
        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            lock.lock()
            if !withheld.isEmpty {
                lock.unlock()
                continuation.resume()
                return
            }
            waiters.append(continuation)
            lock.unlock()
        }
    }

    /// Delivers every withheld response in arrival order.
    func releaseWithheld() {
        lock.lock()
        let pending = withheld
        withheld = []
        lock.unlock()
        for item in pending { item.proto.deliver(item.step) }
    }
}

/// Maps each test's host to its script, so parallel tests never share answers.
final class NotesStubRegistry: @unchecked Sendable {
    static let shared = NotesStubRegistry()

    private let lock = NSLock()
    private var scripts: [String: NotesStubScript] = [:]

    func register(_ script: NotesStubScript, host: String) {
        lock.withLock { scripts[host] = script }
    }

    func script(for host: String) -> NotesStubScript? {
        lock.withLock { scripts[host] }
    }
}

/// URL protocol that answers the production `NotesService` from a registered script. Only `*.notes.example.test` hosts
/// are intercepted; no request reaches the network.
final class NotesStubURLProtocol: URLProtocol {
    static let hostSuffix = ".notes.example.test"

    override class func canInit(with request: URLRequest) -> Bool {
        request.url?.host?.hasSuffix(NotesStubURLProtocol.hostSuffix) == true
    }

    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        guard let host = request.url?.host, let script = NotesStubRegistry.shared.script(for: host) else {
            client?.urlProtocol(self, didFailWithError: URLError(.cannotConnectToHost))
            return
        }
        let header = request.value(forHTTPHeaderField: "Authorization") ?? ""
        let token = header.hasPrefix("Bearer ") ? String(header.dropFirst("Bearer ".count)) : ""
        switch script.answer(request: request, token: token, proto: self) {
        case .deliver(let step):
            deliver(step)
        case .held:
            break
        case .unmatched:
            client?.urlProtocol(self, didFailWithError: URLError(.badServerResponse))
        }
    }

    override func stopLoading() {}

    func deliver(_ step: NotesStubScript.Step) {
        guard let url = request.url,
              let response = HTTPURLResponse(
                  url: url,
                  statusCode: step.status,
                  httpVersion: "HTTP/1.1",
                  headerFields: ["Content-Type": "application/json"]
              ) else {
            client?.urlProtocol(self, didFailWithError: URLError(.badServerResponse))
            return
        }
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: step.body)
        client?.urlProtocolDidFinishLoading(self)
    }
}

/// Builds the production `NotesService` against a fresh per-test host served by `NotesStubURLProtocol`.
private func makeNotesService(_ steps: [NotesStubScript.Step]) throws -> (NotesService, NotesStubScript) {
    let host = "\(UUID().uuidString.lowercased()).notes.example.test"
    let script = NotesStubScript(steps: steps)
    NotesStubRegistry.shared.register(script, host: host)
    let configuration = URLSessionConfiguration.ephemeral
    configuration.protocolClasses = [NotesStubURLProtocol.self]
    let base = try #require(URL(string: "https://\(host)"))
    let service = NotesService(
        configuration: NotesAPIConfiguration(baseURL: base),
        session: URLSession(configuration: configuration)
    )
    return (service, script)
}

/// Converts the `notes` steps of one `notes-authenticated-titles.json` case into stub steps.
private func notesSteps(_ entry: [String: Any]) throws -> [NotesStubScript.Step] {
    let notes = try #require(entry["notes"] as? [[String: Any]])
    return try notes.map { step in
        let authorization = try #require(step["authorization"] as? String)
        let status = try #require(step["status"] as? Int)
        let body: Data
        if let text = step["body"] as? String {
            body = Data(text.utf8)
        } else if let json = step["body"] {
            body = try JSONSerialization.data(withJSONObject: json, options: [.fragmentsAllowed])
        } else {
            body = Data()
        }
        return NotesStubScript.Step(
            authorization: authorization,
            status: status,
            body: body,
            hold: (step["hold"] as? Bool) ?? false
        )
    }
}

/// Test double for the Auth0 refresh-token grant. `calls` counts every renewal request the repository makes.
final class TokenRenewalDouble: TokenRenewing, @unchecked Sendable {
    enum Outcome {
        case renewed(RenewedCredentials)
        case rejected
        case temporary
    }

    private let lock = NSLock()
    private let outcome: Outcome
    private var count = 0

    init(outcome: Outcome) {
        self.outcome = outcome
    }

    var calls: Int { lock.withLock { count } }

    func renew(refreshToken: String) async throws -> RenewedCredentials {
        lock.withLock { count += 1 }
        switch outcome {
        case .renewed(let credentials): return credentials
        case .rejected: throw TokenRenewalError.rejected
        case .temporary: throw TokenRenewalError.temporary
        }
    }
}

/// Maps a renewal response of `notes-authenticated-titles.json` to the renewal outcome the provider would produce.
private func renewalOutcome(_ key: String, in scenario: SharedScenario) throws -> TokenRenewalDouble.Outcome {
    let responses = try #require(scenario.json["renewalResponses"] as? [String: Any])
    let response = try #require(responses[key] as? [String: Any])
    let status = try #require(response["status"] as? Int)
    switch status {
    case 200:
        let body = response["body"] as? [String: Any] ?? [:]
        let refresh = body["refresh_token"] as? String
        let identity = body["id_token"] as? String
        return .renewed(RenewedCredentials(
            accessToken: try #require(body["access_token"] as? String),
            refreshToken: refresh?.isEmpty == false ? refresh : nil,
            idToken: identity?.isEmpty == false ? identity : nil,
            expiresAt: Date(timeIntervalSinceNow: 3_600)
        ))
    case 503:
        return .temporary
    default:
        return .rejected
    }
}

/// Authorization result of one `auth0-token-grants.json` seed.
private func accountResult(_ seed: String, in grants: SharedScenario) throws -> AuthorizationResult {
    let grant = try grants.caseNamed(seed)
    let tokens = try #require(grant["tokens"] as? [String: Any])
    let profile = grant["profile"] as? [String: Any] ?? [:]
    return AuthorizationResult(
        subject: try #require(grant["subject"] as? String),
        credentials: SessionCredentials(
            accessToken: try #require(tokens["accessToken"] as? String),
            refreshToken: tokens["refreshToken"] as? String,
            idToken: tokens["idToken"] as? String,
            expiresAt: Date(timeIntervalSinceNow: 3_600)
        ),
        profile: AccountProfile(name: profile["name"] as? String, email: profile["email"] as? String)
    )
}

/// Browser gateway that returns its results in order, one per sign-in.
final class SequencedBrowserGateway: BrowserAuthGateway, @unchecked Sendable {
    private let lock = NSLock()
    private var results: [AuthorizationResult]

    init(results: [AuthorizationResult]) {
        self.results = results
    }

    func authorize() async throws -> AuthorizationResult {
        try lock.withLock {
            guard !results.isEmpty else { throw BrowserAuthError.failed }
            return results.removeFirst()
        }
    }

    func clearBrowserSession() async throws {}
}

/// Signs `result` in through the production repository and returns the repository, its store and the session identity.
private func signedIn(
    _ result: AuthorizationResult,
    renewer: TokenRenewing?
) async throws -> (DefaultSessionRepository, InMemorySessionStore, SessionIdentity) {
    let store = InMemorySessionStore()
    let repository = DefaultSessionRepository(
        gateway: FakeBrowserAuthGateway(result: result),
        store: store,
        renewer: renewer
    )
    let account = try #require(try await repository.signIn())
    return (repository, store, account.identity)
}

/// Integration rows TC-US-2-04 to TC-US-2-07. They run the production `NotesService`, `DefaultNoteTitleRepository` and
/// `DefaultSessionRepository` together; only the HTTP answers (`notes-authenticated-titles.json`), the renewal provider
/// (fixture renewal responses) and the hosted browser (fixture grants) are doubles.
struct NotesSessionIntegrationTests {
    @Test func testHomePreviewExtractsReadableBody() async throws {
        let scenario = try SharedScenario.load("home-preview-rich-content.json")
        try scenario.requireScenarioID("home-preview-rich-content")
        let mock = try #require((scenario.json["apiMocks"] as? [[String: Any]])?.first)
        let responseItems = try #require(mock["response"] as? [[String: Any]])
        let body = try JSONSerialization.data(withJSONObject: responseItems)
        let expectedRoot = try #require(scenario.json["expected"] as? [String: Any])
        let expectedDomain = try #require(expectedRoot["domain"] as? [String: Any])
        let expectedNotes = try #require(expectedDomain["notes"] as? [[String: Any]])
        let expectedIDs = expectedNotes.compactMap { $0["id"] as? String }
        let expectedTitles = expectedNotes.compactMap { $0["title"] as? String }
        let expectedBodies = expectedNotes.map { $0["body"] as? String }
        let grants = try SharedScenario.load("auth0-token-grants.json")
        let account = try accountResult("authorizationCodeGrant", in: grants)
        let (sessionRepository, _, identity) = try await signedIn(account, renewer: nil)
        let (service, script) = try makeNotesService([
            NotesStubScript.Step(authorization: account.credentials.accessToken, status: 200, body: body, hold: false)
        ])

        let home = try await DefaultNoteTitleRepository(service: service, credentials: sessionRepository).loadHome(for: identity)

        #expect(home.titles.map(\.id) == expectedIDs)
        #expect(home.titles.map(\.title) == expectedTitles)
        #expect(home.titles.map(\.body) == expectedBodies)
        #expect(script.requestReceipts == [NotesStubScript.RequestReceipt(
            method: "GET", path: "/v1/items", query: nil, hasBearerAuthorization: true
        )])
        #expect(script.receiptSteps == [0])
        #expect(script.unmatchedCount == 0)
    }

    @Test func loadsMixedItems() async throws {
        let scenario = try SharedScenario.load("home-preview-items.json")
        try scenario.requireScenarioID("home-preview-items")
        let mock = try #require((scenario.json["apiMocks"] as? [[String: Any]])?.first)
        let responseItems = try #require(mock["response"] as? [[String: Any]])
        let body = try JSONSerialization.data(withJSONObject: responseItems)
        let grants = try SharedScenario.load("auth0-token-grants.json")
        let account = try accountResult("authorizationCodeGrant", in: grants)
        let (sessionRepository, _, identity) = try await signedIn(account, renewer: nil)
        let (service, script) = try makeNotesService([
            NotesStubScript.Step(authorization: account.credentials.accessToken, status: 200, body: body, hold: false)
        ])

        let home = try await DefaultNoteTitleRepository(service: service, credentials: sessionRepository).loadHome(for: identity)

        #expect(script.requestReceipts == [NotesStubScript.RequestReceipt(
            method: "GET", path: "/v1/items", query: nil, hasBearerAuthorization: true
        )])
        #expect(script.receiptSteps == [0])
        #expect(script.unmatchedCount == 0)
        #expect(home.folders.map(\.id) == ["empty", "root", "nested"])
        #expect(home.folders.map(\.noteCount) == [0, 2, 1])
        #expect(home.titles.map(\.id) == ["note-1", "note-2"])
        #expect(home.titles.map(\.title) == ["Direct", "Nested"])
        #expect(home.titles.map(\.body) == ["Direct body", "Nested body"])
    }

    @Test func countsDeepDescendantsOnceAndTerminatesFolderCycles() async throws {
        let scenario = try SharedScenario.load("home-preview-items.json")
        try scenario.requireScenarioID("home-preview-items")
        let mock = try #require((scenario.json["apiMocks"] as? [[String: Any]])?.first)
        var items = try #require(mock["response"] as? [[String: Any]])
        let folderTemplate = try #require(items.first { $0["type"] as? String == "folder" })
        let noteTemplate = try #require(items.first { $0["type"] as? String == "note" })
        var deep = folderTemplate
        deep["id"] = "deep"
        deep["parentId"] = "nested"
        deep["name"] = "Deep"
        var deepNote = noteTemplate
        deepNote["id"] = "note-deep"
        deepNote["parentId"] = "deep"
        deepNote["name"] = "Deep note"
        var cycleA = folderTemplate
        cycleA["id"] = "cycle-a"
        cycleA["parentId"] = "cycle-b"
        cycleA["name"] = "Cycle A"
        var cycleB = folderTemplate
        cycleB["id"] = "cycle-b"
        cycleB["parentId"] = "cycle-a"
        cycleB["name"] = "Cycle B"
        var cycleNote = noteTemplate
        cycleNote["id"] = "cycle-note"
        cycleNote["parentId"] = "cycle-a"
        cycleNote["name"] = "Cycle note"
        items.append(contentsOf: [deep, deepNote, cycleA, cycleB, cycleNote])
        let body = try JSONSerialization.data(withJSONObject: items)
        let grants = try SharedScenario.load("auth0-token-grants.json")
        let account = try accountResult("authorizationCodeGrant", in: grants)
        let (sessionRepository, _, identity) = try await signedIn(account, renewer: nil)
        let (service, script) = try makeNotesService([
            NotesStubScript.Step(authorization: account.credentials.accessToken, status: 200, body: body, hold: false)
        ])

        let home = try await DefaultNoteTitleRepository(service: service, credentials: sessionRepository).loadHome(for: identity)

        #expect(Dictionary(uniqueKeysWithValues: home.folders.map { ($0.id, $0.noteCount) }) == [
            "root": 3, "nested": 2, "deep": 1, "cycle-a": 1, "cycle-b": 1, "empty": 0
        ])
        #expect(home.titles.map(\.id) == ["note-1", "note-2", "note-deep", "cycle-note"])
        #expect(script.requestReceipts.count == 1)
        #expect(script.requestReceipts.first?.path == "/v1/items")
        #expect(script.unmatchedCount == 0)
    }

    /// fix-home-folder-filter TC-06 (ARCH; home-tab FR-002 / AC-002): each note keeps its folder ancestors, so a folder
    /// filter lists exactly the notes its count reports.
    @Test func testHomePreviewAssignsNotesToTheirFolderAncestors() async throws {
        let scenario = try SharedScenario.load("home-preview-items.json")
        try scenario.requireScenarioID("home-preview-items")
        let mock = try #require((scenario.json["apiMocks"] as? [[String: Any]])?.first)
        let responseItems = try #require(mock["response"] as? [[String: Any]])
        let body = try JSONSerialization.data(withJSONObject: responseItems)
        let grants = try SharedScenario.load("auth0-token-grants.json")
        let account = try accountResult("authorizationCodeGrant", in: grants)
        let (sessionRepository, _, identity) = try await signedIn(account, renewer: nil)
        let (service, _) = try makeNotesService([
            NotesStubScript.Step(authorization: account.credentials.accessToken, status: 200, body: body, hold: false)
        ])

        let home = try await DefaultNoteTitleRepository(service: service, credentials: sessionRepository)
            .loadHome(for: identity)

        let folderIDs = Dictionary(uniqueKeysWithValues: home.folders.map { ($0.name, $0.id) })
        let projects = try #require(folderIDs["Projects"])
        let plans = try #require(folderIDs["Plans"])
        let membership = Dictionary(uniqueKeysWithValues: home.titles.map { ($0.title ?? "", $0.folderIds) })
        #expect(membership["Direct"] == Set([projects]))
        #expect(membership["Nested"] == Set([plans, projects]))
        #expect(home.folders.first { $0.id == projects }?.noteCount == 2)
    }

    @Test func testAuthenticationPreserveRenewalCredentials() async throws {
        let scenario = try SharedScenario.load("notes-authenticated-titles.json")
        let grants = try SharedScenario.load("auth0-token-grants.json")
        let entry = try scenario.caseNamed("unauthorizedRecovered")
        let expected = try #require(entry["expected"] as? [String: Any])
        let original = try accountResult(try #require(entry["session"] as? String), in: grants)

        // Rotated credentials are saved before the replayed request is sent.
        let rotated = TokenRenewalDouble(outcome: try renewalOutcome(try #require(entry["renewal"] as? String), in: scenario))
        let (repository, store, identity) = try await signedIn(original, renewer: rotated)
        let (service, script) = try makeNotesService(try notesSteps(entry))
        let titles = try await DefaultNoteTitleRepository(service: service, credentials: repository).loadTitles(for: identity)

        #expect(titles.map(\.title) == ["Groceries"])
        #expect(rotated.calls == 1)
        #expect(script.receiptSteps == [0, 1])
        #expect(script.unmatchedCount == 0)
        let saved = try #require(store.savedSession)
        #expect(saved.credentials.accessToken == "fixture-access-renewed-account-one")
        #expect(saved.credentials.refreshToken == expected["persistedRefreshTokenAfterRenewal"] as? String)
        #expect(saved.credentials.idToken == expected["persistedIdTokenAfterRenewal"] as? String)

        // An omitted refresh and ID token keep their earlier values.
        let omitted = TokenRenewalDouble(outcome: try renewalOutcome("omittedOptional", in: scenario))
        let (keptRepository, keptStore, keptIdentity) = try await signedIn(original, renewer: omitted)
        let grant = try await keptRepository.accessGrant(for: keptIdentity)
        _ = try await keptRepository.renewAfterRejection(of: grant)

        let kept = try #require(keptStore.savedSession)
        #expect(kept.credentials.accessToken == "fixture-access-renewed-account-one")
        #expect(kept.credentials.refreshToken == original.credentials.refreshToken)
        #expect(kept.credentials.idToken == original.credentials.idToken)
    }

    @Test func testAuthenticationShareRenewalAcrossConcurrentRequests() async throws {
        let scenario = try SharedScenario.load("notes-authenticated-titles.json")
        let grants = try SharedScenario.load("auth0-token-grants.json")
        let entry = try scenario.caseNamed("concurrentUnauthorizedShareRenewal")
        let expected = try #require(entry["expected"] as? [String: Any])
        let notesRequests = try #require(expected["notesRequests"] as? Int)
        let original = try accountResult(try #require(entry["session"] as? String), in: grants)

        let renewer = TokenRenewalDouble(outcome: try renewalOutcome(try #require(entry["renewal"] as? String), in: scenario))
        let (repository, _, identity) = try await signedIn(original, renewer: renewer)
        let (service, script) = try makeNotesService(try notesSteps(entry))
        let loader = DefaultNoteTitleRepository(service: service, credentials: repository)

        async let first = loader.loadTitles(for: identity)
        async let second = loader.loadTitles(for: identity)
        let (firstTitles, secondTitles) = try await (first, second)

        #expect(firstTitles.map(\.title) == ["Groceries"])
        #expect(secondTitles.map(\.title) == ["Groceries"])
        #expect(renewer.calls == 1)
        #expect(script.receiptSteps.count == notesRequests)
        // Each of the two rejected requests is replayed exactly once with the shared renewed token.
        #expect(Set(script.receiptSteps.compactMap { $0 }) == Set(0..<notesRequests))
        #expect(script.unmatchedCount == 0)
    }

    @Test func testAuthenticationIgnoreStaleSessionResults() async throws {
        let scenario = try SharedScenario.load("notes-authenticated-titles.json")
        let grants = try SharedScenario.load("auth0-token-grants.json")
        let entry = try scenario.caseNamed("staleAccountChangeDiscardsPendingLoad")
        let change = try #require(entry["change"] as? [String: Any])
        let firstAccount = try accountResult(try #require(entry["session"] as? String), in: grants)
        let secondAccount = try accountResult(try #require(change["signInAs"] as? String), in: grants)

        let store = InMemorySessionStore()
        let repository = DefaultSessionRepository(
            gateway: SequencedBrowserGateway(results: [firstAccount, secondAccount]),
            store: store
        )
        let firstIdentity = try #require(try await repository.signIn()).identity
        let (service, script) = try makeNotesService(try notesSteps(entry))
        let loader = DefaultNoteTitleRepository(service: service, credentials: repository)

        // The first account's load is held at the network while the account is signed out and another one signs in.
        let pending = Task { try await loader.loadTitles(for: firstIdentity) }
        await script.waitUntilHeld()
        try await repository.signOut(firstIdentity)
        let secondIdentity = try #require(try await repository.signIn()).identity
        let secondTitles = try await loader.loadTitles(for: secondIdentity)
        #expect(secondTitles.map(\.title) == ["Second account note"])

        // The earlier result is dropped: it neither applies nor retries under the newer account.
        script.releaseWithheld()
        await #expect(throws: NoteTitleError.sessionChanged) {
            _ = try await pending.value
        }
        #expect(script.receiptSteps == [0, 1])
        #expect(script.unmatchedCount == 0)
        #expect(store.savedSession?.identity == secondIdentity)
        #expect(try await repository.accessGrant(for: secondIdentity).accessToken == "fixture-access-account-six")
    }

    @Test func testAuthenticationPreserveASessionDuringTemporaryFailure() async throws {
        let scenario = try SharedScenario.load("notes-authenticated-titles.json")
        let grants = try SharedScenario.load("auth0-token-grants.json")
        let entry = try scenario.caseNamed("renewalTemporaryFailure")
        let expected = try #require(entry["expected"] as? [String: Any])
        let original = try accountResult(try #require(entry["session"] as? String), in: grants)

        let renewer = TokenRenewalDouble(outcome: try renewalOutcome(try #require(entry["renewal"] as? String), in: scenario))
        let (repository, store, identity) = try await signedIn(original, renewer: renewer)
        let (service, script) = try makeNotesService(try notesSteps(entry))
        let loader = DefaultNoteTitleRepository(service: service, credentials: repository)

        await #expect(throws: NoteTitleError.unavailable) {
            _ = try await loader.loadTitles(for: identity)
        }

        // No second attempt in the same operation, and the current credentials stay available for recovery.
        #expect(script.receiptSteps == [0])
        #expect(renewer.calls == 1)
        let grant = try await repository.accessGrant(for: identity)
        #expect(grant.accessToken == "fixture-access-account-one")
        #expect(store.savedSession?.credentials.refreshToken == expected["persistedRefreshTokenAfterRenewal"] as? String)
    }
}
