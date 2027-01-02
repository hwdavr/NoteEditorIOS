import Foundation
import Testing
@testable import NotesTakingAppiOS

/// The one address rule, over the vectors both apps share.
struct BookmarkAddressTests {
    private func addresses(_ file: String) throws -> [String: Any] {
        try #require(try SharedScenario.load(file).json["addresses"] as? [String: Any])
    }

    /// TC-US-1-01. web-bookmarks#AC-001
    @Test func aValidAddressIsKeptAsEnteredApartFromTrimming() throws {
        let cases = try #require(try addresses("web-bookmarks.json")["accepted"] as? [[String: String]])
        #expect(!cases.isEmpty)
        for entry in cases {
            let input = try #require(entry["input"])
            #expect(BookmarkAddress.accepted(input) == entry["saved"], "\(input)")
        }
    }

    /// TC-US-1-01. web-bookmarks#AC-002 web-bookmarks#AC-028
    @Test func anAddressThatCouldMisleadIsRejected() throws {
        let cases = try #require(try addresses("web-bookmarks.json")["rejected"] as? [String])
        #expect(!cases.isEmpty)
        for input in cases {
            #expect(BookmarkAddress.accepted(input) == nil, "\(input)")
        }
        #expect(BookmarkAddress.accepted("https://example.com/" + String(repeating: "a", count: 2_048)) == nil)
    }

    /// web-bookmarks#AC-001
    @Test func theHostIsTakenAsWritten() {
        #expect(BookmarkAddress.host(of: "https://Example.com:8443/a?b#c") == "Example.com")
        #expect(BookmarkAddress.host(of: "http://[::1]:80/") == "[::1]")
    }
}
