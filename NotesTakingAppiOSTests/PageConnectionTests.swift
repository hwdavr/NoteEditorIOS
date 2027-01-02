import Foundation
import Network
import Security
import Testing
@testable import NotesTakingAppiOS

/// The TLS boundary of a page lookup, in the app on the simulator: the socket goes to the address the app names,
/// while the certificate is verified against the host name.
struct PageConnectionTests {
    private let host = "guide.example"

    private func trusting(_ authority: TestCertificateAuthority) -> @Sendable (sec_protocol_options_t) -> Void {
        PageTestTrust.anchoring([authority.certificate])
    }

    /// Dials 127.0.0.1 for `host` and returns what the server answered, or throws when TLS refused it.
    private func fetch(
        from identity: SecIdentity, secure: (@Sendable (sec_protocol_options_t) -> Void)?
    ) async throws -> (answer: String, requests: Int) {
        let server = try LoopbackPageServer(identity: identity) { _ in .bytes(Data("HTTP/1.1 200 OK\r\n\r\nok".utf8)) }
        defer { server.stop() }
        let port = try #require(NWEndpoint.Port(rawValue: server.port))
        let connection = PageConnection(
            endpoint: .hostPort(host: .ipv4(.loopback), port: port), serverName: host, secure: secure
        )
        defer { connection.close() }
        do {
            try await connection.open()
        } catch {
            #expect(server.receipts.isEmpty)
            throw error
        }
        try await connection.send(Data("GET / HTTP/1.1\r\nHost: \(host)\r\n\r\n".utf8))
        var answer = Data()
        while let chunk = await connection.receive() { answer.append(chunk) }
        return (String(bytes: answer, encoding: .utf8) ?? "", server.receipts.count)
    }

    @Test func aCertificateForTheHostNameIsAcceptedAtAnotherAddress() async throws {
        let authority = try TestCertificateAuthority()
        let result = try await fetch(from: authority.identity(for: host), secure: trusting(authority))
        #expect(result.answer.hasSuffix("ok") && result.requests == 1)
    }

    @Test func aCertificateForAnotherHostIsRefused() async throws {
        let authority = try TestCertificateAuthority()
        let identity = try authority.identity(for: "other.example")
        await #expect(throws: PageConnectionFailure.self) {
            _ = try await fetch(from: identity, secure: trusting(authority))
        }
    }

    @Test func anExpiredCertificateIsRefused() async throws {
        let authority = try TestCertificateAuthority()
        let identity = try authority.identity(for: host, expired: true)
        await #expect(throws: PageConnectionFailure.self) {
            _ = try await fetch(from: identity, secure: trusting(authority))
        }
    }

    @Test func anUntrustedCertificateIsRefusedByTheShippedOptions() async throws {
        let identity = try TestCertificateAuthority().identity(for: host)
        await #expect(throws: PageConnectionFailure.self) { _ = try await fetch(from: identity, secure: nil) }
        let other = try TestCertificateAuthority(name: "Another authority")
        await #expect(throws: PageConnectionFailure.self) {
            _ = try await fetch(from: identity, secure: trusting(other))
        }
    }
}
