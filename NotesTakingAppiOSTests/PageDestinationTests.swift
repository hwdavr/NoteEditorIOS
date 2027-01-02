import Foundation
import Network
import Testing
@testable import NotesTakingAppiOS

/// What the shipped transport was asked to do. Nothing is ever dialed: the endpoint leads nowhere.
private final class TransportRecorder: @unchecked Sendable {
    private let lock = NSLock()
    private var resolvedNames: [String] = []
    private var dialedAddresses: [PageAddress] = []

    var resolved: [String] { lock.withLock { resolvedNames } }
    var dialed: [PageAddress] { lock.withLock { dialedAddresses } }

    func transport(answering addresses: [PageAddress]) -> PageTransport {
        PageTransport(
            resolve: { name in
                self.lock.withLock { self.resolvedNames.append(name) }
                return addresses
            },
            endpoint: { address, _ in
                self.lock.withLock { self.dialedAddresses.append(address) }
                return .hostPort(host: .ipv4(.loopback), port: 1)
            }
        )
    }
}

/// Which destinations a lookup may connect to (`web-bookmarks-destinations.json`).
struct PageDestinationTests {
    private func items(_ key: String) throws -> [[String: Any]] {
        let scenario = try SharedScenario.load("web-bookmarks-destinations.json")
        return try #require(scenario.json[key] as? [[String: Any]])
    }

    /// TC-US-2-07. web-bookmarks#AC-014
    @Test func noRequestGoesToAnHTTPNonPublicOrUnverifiedDestination() async throws {
        let scenario = try SharedScenario.load("web-bookmarks-destinations.json")
        let addresses = try #require(scenario.json["addresses"] as? [[String: Any]])
        let hosts = try #require(scenario.json["hosts"] as? [[String: Any]])
        let resolutions = try #require(scenario.json["resolutions"] as? [[String: Any]])
        let publicAddress = try #require(PageAddress(literal: "8.8.8.8"))

        for item in addresses {
            let text = try #require(item["address"] as? String)
            let expected = try #require(item["public"] as? Bool)
            #expect((PageAddress(literal: text)?.isPublic ?? false) == expected, "\(text)")
        }
        for text in try #require(scenario.json["unrecognized"] as? [String]) {
            #expect(PageAddress(literal: text) == nil, "\(text)")
        }
        for item in hosts {
            let host = try #require(item["host"] as? String)
            let result: String
            switch PageHost(host) {
            case .resolve: result = "resolve"
            case .literal: result = "literal"
            case .never: result = "never"
            }
            #expect(result == item["result"] as? String, "\(host)")

            let recorder = TransportRecorder()
            let lookup = DefaultPageDetailsLookup(transport: recorder.transport(answering: [publicAddress]))
            let isPublicLiteral = if case .literal(let address) = PageHost(host) { address.isPublic } else { false }
            let eligible = result == "resolve" || isPublicLiteral
            #expect(await lookup.details(for: "https://\(host)/a") == nil, "\(host)")
            #expect(recorder.dialed.isEmpty != eligible, "\(host)")
            #expect(recorder.resolved.isEmpty != (result == "resolve"), "\(host)")

            let plain = TransportRecorder()
            let insecure = DefaultPageDetailsLookup(transport: plain.transport(answering: [publicAddress]))
            #expect(await insecure.details(for: "http://\(host)/a") == nil)
            #expect(plain.resolved.isEmpty && plain.dialed.isEmpty, "\(host)")
        }
        for item in resolutions {
            let name = try #require(item["name"] as? String)
            let found = try #require(item["resolved"] as? [String]).map { try #require(PageAddress(literal: $0)) }
            let eligible = try #require(item["eligible"] as? Bool)
            let recorder = TransportRecorder()
            let lookup = DefaultPageDetailsLookup(transport: recorder.transport(answering: found))
            #expect(await lookup.details(for: "https://guide.example/a") == nil)
            #expect(recorder.dialed == (eligible ? found : []), "\(name)")
        }
    }

    /// A name in another script is resolved in its ASCII form, and the checked address is the one dialed.
    @Test func anInternationalNameIsResolvedInItsASCIIForm() async throws {
        _ = try items("hosts")
        let recorder = TransportRecorder()
        let address = try #require(PageAddress(literal: "2606:4700:4700::1111"))
        let lookup = DefaultPageDetailsLookup(transport: recorder.transport(answering: [address]))

        _ = await lookup.details(for: "https://bücher.example/a")

        #expect(recorder.resolved == ["xn--bcher-kva.example"])
        #expect(recorder.dialed == [address])
    }

    /// The system's name lookup answers with address bytes, and only public ones are eligible.
    @Test func theSystemResolverReturnsTheAddressesOfAName() async throws {
        _ = try items("addresses")
        let found = await SystemResolver.addresses("localhost")
        #expect(!found.isEmpty && found.allSatisfy { !$0.isPublic })
        #expect(await SystemResolver.addresses("name.invalid").isEmpty)
    }
}
