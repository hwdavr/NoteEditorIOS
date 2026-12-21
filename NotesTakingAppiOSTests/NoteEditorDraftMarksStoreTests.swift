import CryptoKit
import Foundation
import Security
import Testing
@testable import NotesTakingAppiOS

/// Stored formatting in the encrypted local draft: the additive `bodyMarks` keys, drafts written before the change,
/// invalid marks that must never cost the text, and the container cap with formatting.
struct NoteEditorDraftMarksStoreTests {
    /// Collects what the store reports, to prove it is one report and carries no content.
    private final class Reports: @unchecked Sendable {
        private let lock = NSLock()
        private var items: [EditorDraftDiagnostic] = []
        func add(_ item: EditorDraftDiagnostic) { lock.withLock { items.append(item) } }
        var count: Int { lock.withLock { items.count } }
        var messages: [String] { lock.withLock { items.map(\.message) } }
    }

    private struct Fixture {
        let store: EditorDraftStore
        let root: URL
        let service: String
        let identity: SessionIdentity
        let reports: Reports
    }

    private func makeFixture() -> Fixture {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        let service = "com.example.notesapp.test-draft-marks.\(UUID().uuidString)"
        let identity = SessionIdentity(subject: "fixture|draft-marks-\(UUID().uuidString)", generation: UUID())
        let reports = Reports()
        let store = EditorDraftStore(
            credentials: NECovCredentials(), root: root, keychainService: service, report: { reports.add($0) }
        )
        return Fixture(store: store, root: root, service: service, identity: identity, reports: reports)
    }

    private func digest(_ value: String) -> String {
        SHA256.hash(data: Data(value.utf8)).map { String(format: "%02x", $0) }.joined()
    }

    private func cleanUp(_ fixture: Fixture) {
        try? FileManager.default.removeItem(at: fixture.root)
        SecItemDelete([kSecClass as String: kSecClassGenericPassword,
                       kSecAttrService as String: fixture.service,
                       kSecAttrAccount as String: digest(fixture.identity.subject)] as CFDictionary)
    }

    // MARK: Direct access to the sealed container, to write and read exact record shapes

    private func key(_ fixture: Fixture) throws -> SymmetricKey {
        var result: CFTypeRef?
        let status = SecItemCopyMatching([kSecClass as String: kSecClassGenericPassword,
                                          kSecAttrService as String: fixture.service,
                                          kSecAttrAccount as String: digest(fixture.identity.subject),
                                          kSecReturnData as String: true] as CFDictionary, &result)
        #expect(status == errSecSuccess)
        return SymmetricKey(data: try #require(result as? Data))
    }

    private func aad(_ fixture: Fixture, _ id: String) -> Data {
        let subject = fixture.identity.subject
        return Data("\(subject.utf8.count):\(subject)\(id.utf8.count):\(id)".utf8)
    }

    private func containerURL(_ fixture: Fixture) -> URL {
        fixture.root.appendingPathComponent(digest(fixture.identity.subject)).appendingPathComponent("drafts.container")
    }

    private func readContainer(_ fixture: Fixture) throws -> [String: Any] {
        let box = try AES.GCM.SealedBox(combined: try Data(contentsOf: containerURL(fixture)))
        let plain = try AES.GCM.open(box, using: try key(fixture), authenticating: aad(fixture, "container-v1"))
        return try #require(JSONSerialization.jsonObject(with: plain) as? [String: Any])
    }

    private func writeContainer(_ fixture: Fixture, _ container: [String: Any]) throws {
        let plain = try JSONSerialization.data(withJSONObject: container)
        let sealed = try AES.GCM.seal(plain, using: try key(fixture), authenticating: aad(fixture, "container-v1"))
        try #require(sealed.combined).write(to: containerURL(fixture))
    }

    private func plaintext(_ fixture: Fixture, record: [String: Any], id: String) throws -> Data {
        let encoded = try #require(record["sealed"] as? String)
        let sealed = try #require(Data(base64Encoded: encoded))
        return try AES.GCM.open(
            try AES.GCM.SealedBox(combined: sealed), using: try key(fixture), authenticating: aad(fixture, id)
        )
    }

    /// Stores `json` as the record of `id`, exactly as given, after one ordinary persist created the container.
    private func writeRecord(_ fixture: Fixture, id: String = "note-1", json: String) async throws {
        let seed = EditorDraft(title: "x", body: "x", generation: 1)
        try await fixture.store.persist(seed, id: id, for: fixture.identity)
        var container = try readContainer(fixture)
        let sealed = try AES.GCM.seal(Data(json.utf8), using: try key(fixture), authenticating: aad(fixture, id))
        let record: [String: Any] = ["id": id, "sealed": try #require(sealed.combined).base64EncodedString()]
        container["records"] = [record]
        try writeContainer(fixture, container)
    }

    private func storedRecord(_ fixture: Fixture, id: String = "note-1") throws -> String {
        let records = try #require(readContainer(fixture)["records"] as? [[String: Any]])
        let record = try #require(records.first { $0["id"] as? String == id })
        let data = try plaintext(fixture, record: record, id: id)
        return try #require(String(bytes: data, encoding: .utf8))
    }

    private let bold = MarkSpan(start: 0, end: 5, marks: .bold)

    // MARK: Tests

    /// note-editor#AC-074 note-editor#AC-079 TC-US-2-AC-074
    @Test func formattingSurvivesTheEncryptedDraftRoundTrip() async throws {
        let fixture = makeFixture()
        defer { cleanUp(fixture) }
        let sync = DraftSync(
            version: 2, title: "T", content: "c",
            kept: DraftText(
                title: "K", body: "kept text", bodyMarks: [MarkSpan(start: 0, end: 4, marks: [.italic, .code])]
            )
        )
        let draft = EditorDraft(title: "T", body: "Hello world", generation: 4, sync: sync, bodyMarks: [bold])
        try await fixture.store.persist(draft, id: "note-1", for: fixture.identity)

        let loaded = try #require(try await fixture.store.load(id: "note-1", for: fixture.identity))
        #expect(loaded == draft)
        #expect(loaded.styledBody.spans == [bold])
        #expect(fixture.reports.count == 0)
        let raw = try storedRecord(fixture)
        #expect(raw.contains(#""bodyMarks":[{"#))
        #expect(raw.contains(#""marks":["bold"]"#))
    }

    /// note-editor#AC-075 note-editor#AC-070 TC-US-2-AC-075
    @Test func anUnformattedDraftKeepsItsEarlierShapeOnDisk() async throws {
        let fixture = makeFixture()
        defer { cleanUp(fixture) }
        let sync = DraftSync(version: 2, title: "T", content: "c", kept: DraftText(title: "K", body: "kept"))
        try await fixture.store.persist(
            EditorDraft(title: "T", body: "plain", generation: 1, sync: sync), id: "note-1", for: fixture.identity
        )

        let raw = try storedRecord(fixture)
        #expect(!raw.contains("bodyMarks"))
        let object = try #require(JSONSerialization.jsonObject(with: Data(raw.utf8)) as? [String: Any])
        #expect(Set(object.keys) == ["title", "body", "generation", "sync"])
    }

    /// note-editor#AC-075 TC-US-2-AC-075
    @Test func aDraftWrittenBeforeFormattingStillOpensAsPlainTextAndIsWrittenBackWithoutMarkKeys() async throws {
        let fixture = makeFixture()
        defer { cleanUp(fixture) }
        // The exact record shape of the build before this change.
        let golden = #"{"title":"Old title","body":"Old body\nline","generation":7,"sync":{"version":3,"#
            + #""title":"Old title","content":"{\"version\":1,\"blocks\":[]}","conflict":true,"#
            + #""kept":{"title":"Kept","body":"Kept body"}}}"#
        try await writeRecord(fixture, json: golden)

        let loaded = try #require(try await fixture.store.load(id: "note-1", for: fixture.identity))
        #expect(loaded.title == "Old title")
        #expect(loaded.body == "Old body\nline")
        #expect(loaded.generation == 7)
        #expect(loaded.bodyMarks.isEmpty)
        #expect(loaded.sync?.kept == DraftText(title: "Kept", body: "Kept body"))
        #expect(loaded.sync?.conflict == true)
        #expect(fixture.reports.count == 0)

        var next = loaded
        next = EditorDraft(title: next.title, body: next.body + "!", generation: 8, sync: next.sync)
        try await fixture.store.persist(next, id: "note-1", for: fixture.identity)
        #expect(!(try storedRecord(fixture)).contains("bodyMarks"))
    }

    /// note-editor#AC-076 TC-US-2-AC-076
    @Test func invalidMarksCostNoTextAndAreReportedOnceWithoutContent() async throws {
        let invalid = [
            #"[{"start":0,"end":3,"marks":["bold"]},{"start":2,"end":4,"marks":["italic"]}]"#,
            #"[{"start":0,"end":99,"marks":["bold"]}]"#,
            #"[{"start":0,"end":3,"marks":["highlight"]}]"#,
            #"[{"start":0,"end":3,"marks":["bold","bold"]}]"#,
            #"[{"start":0,"end":3,"marks":[]}]"#,
            #"[{"start":3,"end":4,"marks":["bold"]},{"start":0,"end":1,"marks":["bold"]}]"#,
            #"[{"start":0,"end":1,"marks":["bold"]},{"start":1,"end":2,"marks":["italic"]},"#
                + #"{"start":2,"end":3,"marks":["bold"]},{"start":3,"end":4,"marks":["italic"]},"#
                + #"{"start":4,"end":5,"marks":["bold"]}]"#,
            #""bold""#,
            "null",
            #"[{"start":"0","end":1,"marks":["bold"]}]"#
        ]
        for marks in invalid {
            let fixture = makeFixture()
            defer { cleanUp(fixture) }
            try await writeRecord(fixture, json: #"{"title":"T","body":"abcd","bodyMarks":\#(marks),"generation":2}"#)

            let loaded = try #require(try await fixture.store.load(id: "note-1", for: fixture.identity))

            #expect(loaded.body == "abcd", "text kept for \(marks)")
            #expect(loaded.bodyMarks.isEmpty, "marks dropped for \(marks)")
            #expect(fixture.reports.count == 1, "one report for \(marks)")
            #expect(fixture.reports.messages.allSatisfy { !$0.contains("abcd") })
        }
    }

    /// note-editor#AC-076 TC-US-2-AC-076
    @Test func invalidMarksInTheBodyAndTheKeptTextAreStillOneReportAndKeepBothTexts() async throws {
        let fixture = makeFixture()
        defer { cleanUp(fixture) }
        let json = #"{"title":"T","body":"abcd","bodyMarks":[{"start":0,"end":50,"marks":["bold"]}],"#
            + #""generation":2,"sync":{"title":"T","content":"c","conflict":false,"#
            + #""kept":{"title":"K","body":"kept","bodyMarks":[{"start":2,"end":1,"marks":["bold"]}]}}}"#
        try await writeRecord(fixture, json: json)

        let loaded = try #require(try await fixture.store.load(id: "note-1", for: fixture.identity))

        #expect(loaded.body == "abcd")
        #expect(loaded.sync?.kept == DraftText(title: "K", body: "kept"))
        #expect(fixture.reports.count == 1)
    }

    /// note-editor#AC-076 TC-US-2-AC-076
    @Test func aMalformedFieldOtherThanTheMarksIsStillCorrupt() async throws {
        let fixture = makeFixture()
        defer { cleanUp(fixture) }
        try await writeRecord(fixture, json: #"{"title":"T","body":5,"generation":2}"#)

        let failure = await necovThrown { try await fixture.store.load(id: "note-1", for: fixture.identity) }

        #expect(failure as? EditorDraftError == .corrupted)
        #expect(fixture.reports.count == 0)
    }

    /// note-editor#AC-079 TC-US-2-AC-079
    @Test func aConflictDraftMovedToHistoryKeepsItsFormatting() async throws {
        let fixture = makeFixture()
        defer { cleanUp(fixture) }
        let struck = MarkSpan(start: 5, end: 9, marks: .strikethrough)
        let kept = DraftText(title: "K", body: "kept text", bodyMarks: [struck])
        let draft = EditorDraft(
            title: "T", body: "body", generation: 1, sync: DraftSync(version: 2, title: "T", content: "c", kept: kept)
        )
        try await fixture.store.persist(draft, id: "note-1", for: fixture.identity)

        try await fixture.store.archiveConflictDraft(id: "note-1", for: fixture.identity)

        let history = try #require(readContainer(fixture)["history"] as? [[String: Any]])
        let archived = try JSONDecoder().decode(
            DraftText.self, from: try plaintext(fixture, record: try #require(history.first), id: "note-1")
        )
        #expect(archived == kept)
        let remaining = try #require(try await fixture.store.load(id: "note-1", for: fixture.identity))
        #expect(remaining.sync?.kept == nil)
    }

    /// note-editor#AC-076 TC-US-2-AC-076
    @Test func aFormattedRecordLargerThanFourMebibytesPersistsBecauseTheStoreHasNoRecordCap() async throws {
        let fixture = makeFixture()
        defer { cleanUp(fixture) }
        let body = String(repeating: "ab", count: 2_600_000)
        let spans = (0..<2_000).map { MarkSpan(start: $0 * 2, end: $0 * 2 + 1, marks: .bold) }
        let draft = EditorDraft(title: "Big", body: body, generation: 1, bodyMarks: spans)
        try await fixture.store.persist(draft, id: "note-1", for: fixture.identity)

        let loaded = try #require(try await fixture.store.load(id: "note-1", for: fixture.identity))
        #expect(loaded.body.utf8.count > 4 * 1024 * 1024)
        #expect(loaded.bodyMarks == spans)
    }

    /// note-editor#AC-076 TC-US-2-AC-076
    @Test func aContainerPastTheCapFailsAsAStorageFailureAndKeepsEarlierDrafts() async throws {
        let fixture = makeFixture()
        defer { cleanUp(fixture) }
        let small = EditorDraft(
            title: "Small", body: "kept", generation: 1, bodyMarks: [MarkSpan(start: 0, end: 4, marks: .bold)]
        )
        try await fixture.store.persist(small, id: "small", for: fixture.identity)

        let huge = EditorDraft(title: "Huge", body: String(repeating: "a", count: 25 * 1024 * 1024), generation: 1)
        let failure = await necovThrown { try await fixture.store.persist(huge, id: "huge", for: fixture.identity) }

        #expect(failure as? EditorDraftError == .storageFailure)
        #expect(try await fixture.store.load(id: "small", for: fixture.identity) == small)
        #expect(try await fixture.store.load(id: "huge", for: fixture.identity) == nil)
    }

    /// note-editor#AC-076 TC-US-2-AC-076
    @Test func formattingThatPushesTheContainerPastTheCapFailsTruthfullyWhileThePlainTextFits() async throws {
        let fixture = makeFixture()
        defer { cleanUp(fixture) }
        let body = String(repeating: "ab", count: 11 * 1024 * 1024)
        let plain = EditorDraft(title: "T", body: body, generation: 1)
        try await fixture.store.persist(plain, id: "note-1", for: fixture.identity)

        let spans = (0..<250_000).map { MarkSpan(start: $0 * 2, end: $0 * 2 + 1, marks: .bold) }
        let formatted = EditorDraft(title: "T", body: body, generation: 2, bodyMarks: spans)
        let failure = await necovThrown {
            try await fixture.store.persist(formatted, id: "note-1", for: fixture.identity)
        }

        #expect(failure as? EditorDraftError == .storageFailure)
        let stillStored = try #require(try await fixture.store.load(id: "note-1", for: fixture.identity))
        #expect(stillStored.generation == 1)
        #expect(stillStored.body == body)
    }
}

extension NoteEditorDraftMarksStoreTests {
    @Test func formulasSurviveEncryptedDraftAndConflictRoundTrip() async throws {
        let fixture = makeFixture()
        defer { cleanUp(fixture) }
        let formula = FormulaElement(offset: 1, source: "x^2", originalPayload: "original payload")
        let text = StyledText(text: "a\u{FFFC}b", formulas: [formula])
        let kept = DraftText(title: "Kept", styledBody: text)
        let draft = EditorDraft(title: "Title", styledBody: text, generation: 1, sync: DraftSync(kept: kept))
        try await fixture.store.persist(draft, id: "note-1", for: fixture.identity)
        let loaded = try #require(try await fixture.store.load(id: "note-1", for: fixture.identity))
        #expect(loaded.styledBody == text)
        #expect(loaded.sync?.kept == kept)
    }

    @Test func malformedFormulaMetadataIsRejected() throws {
        let json = #"{"title":"T","body":"abc","bodyFormulas":[{"offset":1,"source":"x","originalPayload":"p"}]}"#
        #expect(throws: (any Error).self) { try JSONDecoder().decode(DraftText.self, from: Data(json.utf8)) }
    }

}
