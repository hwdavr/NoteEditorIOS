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
    private var bodies: [Data?] = []

    init(steps: [Step]) {
        self.steps = steps
    }

    /// Matched step index per request, in arrival order; `nil` for a request no step answered.
    var receiptSteps: [Int?] { lock.withLock { matched } }

    var requestReceipts: [RequestReceipt] { lock.withLock { requests } }

    /// The JSON body of each request in arrival order, read from `httpBodyStream` (URLSession streams every body).
    var requestBodies: [Data?] { lock.withLock { bodies } }

    var unmatchedCount: Int { lock.withLock { matched.filter { $0 == nil }.count } }

    private static func bodyData(of request: URLRequest) -> Data? {
        if let body = request.httpBody { return body }
        guard let stream = request.httpBodyStream else { return nil }
        stream.open()
        defer { stream.close() }
        var data = Data()
        var buffer = [UInt8](repeating: 0, count: 4_096)
        while stream.hasBytesAvailable {
            let count = stream.read(&buffer, maxLength: buffer.count)
            if count <= 0 { break }
            data.append(buffer, count: count)
        }
        return data
    }

    func answer(request: URLRequest, token: String, proto: NotesStubURLProtocol) -> Answer {
        lock.lock()
        requests.append(RequestReceipt(
            method: request.httpMethod ?? "",
            path: request.url?.path ?? "",
            query: request.url?.query,
            hasBearerAuthorization: (request.value(forHTTPHeaderField: "Authorization") ?? "").hasPrefix("Bearer ")
        ))
        bodies.append(Self.bodyData(of: request))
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

    override static func canInit(with request: URLRequest) -> Bool {
        request.url?.host?.hasSuffix(NotesStubURLProtocol.hostSuffix) == true
    }

    override static func canonicalRequest(for request: URLRequest) -> URLRequest { request }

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
func makeNotesService(_ steps: [NotesStubScript.Step]) throws -> (NotesService, NotesStubScript) {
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
func notesSteps(_ entry: [String: Any]) throws -> [NotesStubScript.Step] {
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
func renewalOutcome(_ key: String, in scenario: SharedScenario) throws -> TokenRenewalDouble.Outcome {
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
func accountResult(_ seed: String, in grants: SharedScenario) throws -> AuthorizationResult {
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
func signedIn(
    _ result: AuthorizationResult,
    renewer: TokenRenewing?,
    store: InMemorySessionStore = InMemorySessionStore()
) async throws -> (DefaultSessionRepository, SessionIdentity) {
    let repository = DefaultSessionRepository(
        gateway: FakeBrowserAuthGateway(result: result),
        store: store,
        renewer: renewer
    )
    let account = try #require(try await repository.signIn())
    return (repository, account.identity)
}
