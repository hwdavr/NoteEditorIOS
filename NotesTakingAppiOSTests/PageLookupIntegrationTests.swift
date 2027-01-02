import Foundation
import Network
import OSLog
import Security
import Testing
@testable import NotesTakingAppiOS

/// One lookup of the shared responses: what the resolver knows, what the server serves and what is expected.
private struct PageCase {
    let name: String
    let address: String
    let resolves: [String: [PageAddress]]
    let responses: [String: (data: Data, delay: TimeInterval)]
    let requested: [String]
    let title: String
    let description: String

    init(_ json: [String: Any]) throws {
        name = try #require(json["name"] as? String)
        address = try #require(json["address"] as? String)
        let names = try #require(json["resolves"] as? [String: [String]])
        resolves = names.mapValues { $0.compactMap(PageAddress.init(literal:)) }
        let expected = try #require(json["expected"] as? [String: Any])
        requested = try #require(expected["requested"] as? [String])
        title = try #require(expected["title"] as? String)
        description = try #require(expected["description"] as? String)
        var responses: [String: (data: Data, delay: TimeInterval)] = [:]
        for exchange in try #require(json["exchanges"] as? [[String: Any]]) {
            let url = try #require(exchange["url"] as? String)
            let delay = (exchange["delayMs"] as? Double ?? 0) / 1_000
            responses[url] = (Self.response(exchange), delay)
        }
        self.responses = responses
    }

    private static func response(_ exchange: [String: Any]) -> Data {
        var body = exchange["body"] as? String ?? ""
        if let padding = exchange["padding"] as? Int {
            body = body.replacingOccurrences(of: "<head>", with: "<head><!--\(String(repeating: "x", count: padding))-->")
        }
        if let padding = exchange["bodyPadding"] as? Int {
            body = body.replacingOccurrences(of: "<body>", with: "<body>\(String(repeating: "x", count: padding))")
        }
        var head = "HTTP/1.1 \(exchange["status"] as? Int ?? 200) Answer\r\n"
        for (name, value) in exchange["headers"] as? [String: String] ?? [:] { head += "\(name): \(value)\r\n" }
        head += "Content-Length: \(body.utf8.count)\r\nConnection: close\r\n\r\n"
        return Data((head + body).utf8)
    }
}

/// The shipped page client over real TLS sockets on the loopback interface, from Save to the saved card
/// (`web-bookmarks-responses.json`). The test's transport sends every checked address to the local server.
@MainActor
@Suite(.serialized)
struct PageLookupIntegrationTests {
    private static let noteText = "Private field journal"
    private static let line = #"{"id":"block-7731","type":"paragraph","children":[{"text":"Private field journal","#
        + #""marks":[]}],"checked":false}"#

    private struct Site: @unchecked Sendable {
        let identity: SecIdentity
        let authority: SecCertificate
    }

    /// One server certificate for every reserved host the cases name, made once.
    private static let site = Result<Site, Error> {
        let authority = try TestCertificateAuthority()
        let identity = try authority.identity(for: "guide.example", "other.example", "inside.example")
        return Site(identity: identity, authority: authority.certificate)
    }

    private struct Outcome {
        let receipts: [PageServerReceipt]
        let card: String
    }

    /// Saves `address` in an editor whose lookup reaches `answer` through the shipped client.
    private func save(
        _ address: String, resolving: [String: [PageAddress]],
        answer: @escaping @Sendable (PageServerReceipt) -> PageServerAnswer
    ) async throws -> Outcome {
        let site = try Self.site.get()
        let server = try LoopbackPageServer(identity: site.identity, answer: answer)
        defer { server.stop() }
        let port = try #require(NWEndpoint.Port(rawValue: server.port))
        let transport = PageTransport(
            resolve: { resolving[$0] ?? [] },
            endpoint: { _, _ in .hostPort(host: .ipv4(.loopback), port: port) },
            secure: PageTestTrust.anchoring([site.authority])
        )
        let model = try await makeBookmarkEditor(
            [Self.line], pageDetails: LookUpPageDetails(lookup: DefaultPageDetailsLookup(transport: transport))
        )
        model.addBookmark()
        model.setBookmarkDraft(address)
        model.saveBookmark()
        try await eventually { model.state.bookmarkSession == nil }
        let range = try #require(model.state.body.codes.first)
        let details = try #require(range.bookmark)
        #expect(model.state.body.codeText(range) == address)
        return Outcome(receipts: server.receipts,
                       card: "\(details.title)|\(details.description ?? "-")")
    }

    /// TC-US-2-08. web-bookmarks#AC-016 web-bookmarks#AC-013
    @Test func everySharedResponseSavesItsDetailsAndRequestsOnlyWhatItMay() async throws {
        let scenario = try SharedScenario.load("web-bookmarks-responses.json")
        let cases = try #require(scenario.json["cases"] as? [[String: Any]]).map(PageCase.init)
        #expect(cases.count > 35)

        for item in cases {
            let responses = item.responses
            let outcome = try await save(item.address, resolving: item.resolves) { receipt in
                responses[receipt.url].map { .bytes($0.data, delay: $0.delay) } ?? .silence
            }
            #expect(outcome.receipts.map(\.url) == item.requested, "\(item.name)")
            #expect(outcome.card == "\(item.title)|\(item.description)", "\(item.name)")
        }
    }

    /// The framing of a body and everything that is not a response, byte for byte. web-bookmarks#AC-013
    @Test func everySharedWireResponseIsReadOrRefused() async throws {
        let scenario = try SharedScenario.load("web-bookmarks-responses.json")
        let public8 = try #require(PageAddress(literal: "8.8.8.8"))
        for item in try #require(scenario.json["wire"] as? [[String: Any]]) {
            let encoded = try #require(item["responseBase64"] as? String)
            let bytes = try #require(Data(base64Encoded: encoded))
            let expected = try #require(item["expected"] as? [String: String])
            let outcome = try await save("https://guide.example/a", resolving: ["guide.example": [public8]]) { _ in
                .bytes(bytes)
            }
            let card = "\(expected["title"] ?? "")|\(expected["description"] ?? "")"
            #expect(outcome.card == card, "\(item["name"] as? String ?? "")")
            #expect(outcome.receipts.count == 1)
        }
    }

    /// TC-US-2-09. web-bookmarks#AC-030
    @Test func requestsCarryNothingPrivateAndDiagnosticsHoldNoAddressOrPageText() async throws {
        let scenario = try SharedScenario.load("web-bookmarks-responses.json")
        let request = try #require(scenario.json["request"] as? [String: Any])
        let forbidden = try #require(request["forbiddenHeaders"] as? [String]).map { $0.lowercased() }
        let cookie = try #require(scenario.json["cases"] as? [[String: Any]]).map(PageCase.init)
            .first { $0.name == "a cookie set by a redirect is not sent back" }
        let item = try #require(cookie)
        let started = Date()
        let responses = item.responses

        let outcome = try await save(item.address, resolving: item.resolves) { receipt in
            responses[receipt.url].map { .bytes($0.data) } ?? .silence
        }
        _ = try await save("https://guide.example/secret-path?token=9", resolving: [:]) { _ in .silence }

        #expect(outcome.receipts.count == 2)
        for receipt in outcome.receipts {
            #expect(receipt.method == "GET")
            #expect(forbidden.allSatisfy { receipt.headers[$0] == nil })
            #expect(receipt.headers.keys.sorted()
                    == ["accept", "accept-encoding", "connection", "host", "user-agent"])
            #expect(!receipt.raw.contains(Self.noteText) && !receipt.raw.contains("block-7731"))
            #expect(!receipt.raw.contains("note-1"))
        }
        let store = try OSLogStore(scope: .currentProcessIdentifier)
        let entries = try store.getEntries(at: store.position(date: started)).compactMap { $0 as? OSLogEntryLog }
        let everything = entries.map(\.composedMessage)
        let appOwn = entries.filter { $0.subsystem == Bundle.main.bundleIdentifier }.map(\.composedMessage)
        #expect(appOwn.contains { $0.contains("not a public destination") }, "The log capture saw nothing")
        // The system's TLS library names the server it verifies in its own entries; the app cannot change that, so
        // the host is checked in what the app writes, and the path, query and page text in every entry.
        #expect(!appOwn.contains { $0.contains("guide.example") }, "The app logged a host")
        for secret in ["secret-path", "token=9", "Field notes", "A short guide", Self.noteText] {
            #expect(!everything.contains { $0.contains(secret) }, "\(secret) reached the log")
        }
    }
}
