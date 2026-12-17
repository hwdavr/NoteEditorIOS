import CryptoKit
import Foundation
import Security
import Testing
@testable import NotesTakingAppiOS

/// Encrypted local draft store: exact-generation cleanup, conflict history, account checks and corruption handling
/// (note-editor AC-021 to AC-024, AC-042). Each test uses its own root directory and keychain service.
struct NoteEditorDraftStoreCoverageTests {
    private struct Fixture {
        let store: EditorDraftStore
        let root: URL
        let service: String
        let identity: SessionIdentity
    }

    private func makeFixture(credentials: NECovCredentials = NECovCredentials()) -> Fixture {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        let service = "com.example.notesapp.test-editor-drafts-coverage.\(UUID().uuidString)"
        let identity = SessionIdentity(subject: "fixture|draft-coverage-\(UUID().uuidString)", generation: UUID())
        let store = EditorDraftStore(credentials: credentials, root: root, keychainService: service)
        return Fixture(store: store, root: root, service: service, identity: identity)
    }

    /// The hex digest the store uses for the account directory and keychain account name.
    private func digest(_ subject: String) -> String {
        SHA256.hash(data: Data(subject.utf8)).map { String(format: "%02x", $0) }.joined()
    }

    private func cleanUp(_ fixture: Fixture) {
        try? FileManager.default.removeItem(at: fixture.root)
        SecItemDelete([kSecClass as String: kSecClassGenericPassword,
                       kSecAttrService as String: fixture.service,
                       kSecAttrAccount as String: digest(fixture.identity.subject)] as CFDictionary)
    }

    private func persist(_ fixture: Fixture, _ draft: EditorDraft, id: String = "note-1") async throws {
        try await fixture.store.persist(draft, id: id, for: fixture.identity)
    }

    private func load(_ fixture: Fixture, id: String = "note-1") async throws -> EditorDraft? {
        try await fixture.store.load(id: id, for: fixture.identity)
    }

    /// note-editor#AC-024
    @Test func discardRemovesOnlyTheExactGenerationThatWasSaved() async throws {
        let fixture = makeFixture()
        defer { cleanUp(fixture) }
        try await persist(fixture, EditorDraft(title: "One", body: "One", generation: 1))
        try await persist(fixture, EditorDraft(title: "Two", body: "Two", generation: 2))

        #expect(try await fixture.store.discard(id: "note-1", generation: 1, for: fixture.identity) == false)
        #expect(try await load(fixture)?.generation == 2)

        #expect(try await fixture.store.discard(id: "note-1", generation: 2, for: fixture.identity) == true)
        #expect(try await load(fixture) == nil)
        #expect(try await fixture.store.list(for: fixture.identity).isEmpty)
    }

    /// note-editor#AC-022
    @Test func persistRejectsAGenerationThatIsNotNewer() async throws {
        let fixture = makeFixture()
        defer { cleanUp(fixture) }
        try await persist(fixture, EditorDraft(title: "Newer", body: "Newer", generation: 2))

        let same = await necovThrown {
            try await persist(fixture, EditorDraft(title: "Same", body: "Same", generation: 2))
        }
        #expect(same as? EditorDraftError == .staleGeneration)

        let older = await necovThrown {
            try await persist(fixture, EditorDraft(title: "Older", body: "Older", generation: 1))
        }
        #expect(older as? EditorDraftError == .staleGeneration)
        #expect(try await load(fixture)?.title == "Newer")
    }

    /// note-editor#AC-042
    @Test func archivingConflictTextMovesItToHistoryAndKeepsTheDraft() async throws {
        let fixture = makeFixture()
        defer { cleanUp(fixture) }
        let kept = DraftText(title: "Local", body: "Losing text")
        let sync = DraftSync(version: 1, title: "Plan", content: necovDocument(["First"]), kept: kept)
        try await persist(fixture, EditorDraft(title: "Plan", body: "Merged", generation: 3, sync: sync))

        try await fixture.store.archiveConflictDraft(id: "note-1", for: fixture.identity)

        let archived = try #require(try await load(fixture))
        #expect(archived.sync?.kept == nil)
        #expect(archived.sync?.version == 1)
        #expect(archived.title == "Plan")
        #expect(archived.body == "Merged")
        #expect(archived.generation == 3)

        try await fixture.store.archiveConflictDraft(id: "note-1", for: fixture.identity)
        #expect(try await load(fixture) == archived)
    }

    /// note-editor#AC-023
    @Test func listReturnsEveryDraftOfTheAccountSortedByIdentifier() async throws {
        let fixture = makeFixture()
        defer { cleanUp(fixture) }
        let first = EditorDraft(title: "A", body: "A", generation: 1)
        let second = EditorDraft(title: "B", body: "B", generation: 1)
        try await persist(fixture, second, id: "note-b")
        try await persist(fixture, first, id: "note-a")

        let entries = try await fixture.store.list(for: fixture.identity)

        #expect(entries == [
            EditorDraftEntry(id: "note-a", draft: first),
            EditorDraftEntry(id: "note-b", draft: second)
        ])
    }

    /// note-editor#AC-023
    @Test func corruptedContainerIsReportedInsteadOfReturningDrafts() async throws {
        let fixture = makeFixture()
        defer { cleanUp(fixture) }
        try await persist(fixture, EditorDraft(title: "Kept", body: "Kept", generation: 1))
        let container = fixture.root.appendingPathComponent(digest(fixture.identity.subject), isDirectory: true)
            .appendingPathComponent("drafts.container", isDirectory: false)
        try Data(repeating: 0x41, count: 64).write(to: container)

        let loadError = await necovThrown { try await load(fixture) }
        #expect(loadError as? EditorDraftError == .corrupted)
        let listError = await necovThrown { try await fixture.store.list(for: fixture.identity) }
        #expect(listError as? EditorDraftError == .corrupted)
    }

    /// note-editor#AC-023
    @Test func accountWithoutDraftsHasNoDraftsAndNothingToDiscard() async throws {
        let fixture = makeFixture()
        defer { cleanUp(fixture) }

        #expect(try await load(fixture) == nil)
        #expect(try await fixture.store.list(for: fixture.identity).isEmpty)
        #expect(try await fixture.store.discard(id: "note-1", generation: 1, for: fixture.identity) == false)
    }

    /// note-editor#AC-021
    @Test func unusableIdentityIsRefusedBeforeAnyStorageIsTouched() async throws {
        let fixture = makeFixture()
        defer { cleanUp(fixture) }
        let blank = SessionIdentity(subject: " ", generation: UUID())

        let blankError = await necovThrown {
            try await fixture.store.persist(EditorDraft(title: "T", body: "B", generation: 1), id: "note-1", for: blank)
        }

        #expect(blankError as? EditorDraftError == .invalidIdentity)
    }

    /// note-editor#AC-021
    @Test func endedSessionIsRefusedAndCreatesNoAccountDirectory() async throws {
        let ended = makeFixture(credentials: NECovCredentials(grantError: CredentialError.sessionEnded))
        defer { cleanUp(ended) }

        let endedError = await necovThrown { try await ended.store.list(for: ended.identity) }

        #expect(endedError as? EditorDraftError == .sessionChanged)
        let directory = ended.root.appendingPathComponent(digest(ended.identity.subject), isDirectory: true)
        #expect(!FileManager.default.fileExists(atPath: directory.path))
    }
}
