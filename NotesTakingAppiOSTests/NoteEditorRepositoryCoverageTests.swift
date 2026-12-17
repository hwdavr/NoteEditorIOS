import Foundation
import Testing
@testable import NotesTakingAppiOS

/// Editor load, create and save through the production `NotesService` (answers from the shared scenarios), plus the
/// create reconciliation of `SyncEditorNote` (note-editor AC-012 to AC-014, AC-015, AC-018, AC-020, AC-025, AC-041).
struct NoteEditorRepositoryCoverageTests {
    private let identity = SessionIdentity(subject: "fixture|editor-repository", generation: UUID())

    private func scenarioMock(_ file: String, _ name: String) throws -> (status: Int, body: Any) {
        let scenario = try SharedScenario.load(file)
        let mocks = try #require(scenario.json["apiMocks"] as? [[String: Any]])
        let mock = try #require(mocks.first(where: { $0["name"] as? String == name }))
        return (try #require(mock["status"] as? Int), try #require(mock["response"]))
    }

    private func syncRepository(
        _ service: NotesService, _ credentials: NECovCredentials = NECovCredentials()
    ) -> DefaultNoteSyncRepository {
        DefaultNoteSyncRepository(
            service: service, credentials: credentials, deviceIDs: DeviceIdentifierStore(defaults: freshDefaults())
        )
    }

    private func savedNoteItem() -> [String: Any] {
        necovNoteItem(id: "note-sync", name: "Plan", content: necovDocument(["First"]), version: 2)
    }

    // MARK: Load

    /// note-editor#AC-012
    @Test func openingAnAvailableNoteReturnsItsTitleContentAndRevision() async throws {
        let content = necovDocument(["First"])
        let (service, _) = try makeNotesService([necovStep(200, [
            necovNoteItem(content: content, version: 3, isFavorite: true, parentId: "folder-1")
        ])])
        let repository = DefaultEditorNoteRepository(service: service, credentials: NECovCredentials())

        let note = try await repository.load(id: "note-1", for: identity)

        #expect(note == EditorNote(
            id: "note-1", title: "Plan", rawContent: content, access: .full,
            version: 3, isFavorite: true, parentId: "folder-1"
        ))
    }

    /// note-editor#AC-014
    @Test func noteWithoutFullAccessLoadsReadOnly() async throws {
        let (service, _) = try makeNotesService([necovStep(200, [necovNoteItem(accessRole: "read_only")])])
        let repository = DefaultEditorNoteRepository(service: service, credentials: NECovCredentials())

        let note = try await repository.load(id: "note-1", for: identity)

        #expect(note.access == .readOnly)
    }

    /// note-editor#AC-013
    @Test func blankIdentifierIsNotFoundWithoutAskingTheService() async throws {
        let (service, script) = try makeNotesService([])
        let repository = DefaultEditorNoteRepository(service: service, credentials: NECovCredentials())

        let error = await necovThrown { try await repository.load(id: "  ", for: identity) }

        #expect(error as? EditorNoteError == .notFound)
        #expect(script.requestReceipts.isEmpty)
    }

    /// note-editor#AC-013
    @Test func missingFolderOrAmbiguousNoteIsNotFound() async throws {
        let cases: [[[String: Any]]] = [
            [necovNoteItem(id: "other")],
            [necovNoteItem(type: "folder")],
            [necovNoteItem(), necovNoteItem()]
        ]
        for items in cases {
            let (service, _) = try makeNotesService([necovStep(200, items)])
            let repository = DefaultEditorNoteRepository(service: service, credentials: NECovCredentials())
            let error = await necovThrown { try await repository.load(id: "note-1", for: identity) }
            #expect(error as? EditorNoteError == .notFound)
        }
    }

    /// note-editor#AC-013
    @Test func serviceFailureOrMalformedBodyIsUnavailable() async throws {
        let failing = try makeNotesService([necovStep(500, "server error")])
        let failingRepository = DefaultEditorNoteRepository(service: failing.0, credentials: NECovCredentials())
        let serverError = await necovThrown { try await failingRepository.load(id: "note-1", for: identity) }
        #expect(serverError as? EditorNoteError == .unavailable)

        let malformed = try makeNotesService([NotesStubScript.Step(
            authorization: "tok-a", status: 200, body: Data("not json".utf8), hold: false
        )])
        let malformedRepository = DefaultEditorNoteRepository(service: malformed.0, credentials: NECovCredentials())
        let badBody = await necovThrown { try await malformedRepository.load(id: "note-1", for: identity) }
        #expect(badBody as? EditorNoteError == .unavailable)
    }

    /// note-editor#AC-021
    @Test func rejectedTokenIsRenewedAndTheLoadReplayedOnce() async throws {
        let (service, _) = try makeNotesService([
            necovStep(401, "unauthorized", token: "tok-a"),
            necovStep(200, [necovNoteItem()], token: "tok-b")
        ])
        let credentials = NECovCredentials(token: "tok-a", renewedToken: "tok-b")
        let repository = DefaultEditorNoteRepository(service: service, credentials: credentials)

        let note = try await repository.load(id: "note-1", for: identity)

        #expect(note.id == "note-1")
        #expect(await credentials.renewals == 1)
    }

    /// note-editor#AC-021
    @Test func secondRejectionEndsTheSession() async throws {
        let (service, _) = try makeNotesService([
            necovStep(401, "unauthorized", token: "tok-a"),
            necovStep(401, "unauthorized", token: "tok-b")
        ])
        let credentials = NECovCredentials(token: "tok-a", renewedToken: "tok-b")
        let repository = DefaultEditorNoteRepository(service: service, credentials: credentials)

        let error = await necovThrown { try await repository.load(id: "note-1", for: identity) }

        #expect(error as? EditorNoteError == .sessionEnded)
        #expect(await credentials.invalidatedTokens == ["tok-b"])
    }

    /// note-editor#AC-021
    @Test func credentialFailuresMapToSessionOutcomes() async throws {
        let (service, _) = try makeNotesService([necovStep(401, "unauthorized", token: "tok-a")])
        let ended = DefaultEditorNoteRepository(
            service: service, credentials: NECovCredentials(renewError: CredentialError.sessionEnded)
        )
        let endedError = await necovThrown { try await ended.load(id: "note-1", for: identity) }
        #expect(endedError as? EditorNoteError == .sessionEnded)

        let grantEnded = DefaultEditorNoteRepository(
            service: service, credentials: NECovCredentials(grantError: CredentialError.sessionEnded)
        )
        let grantError = await necovThrown { try await grantEnded.load(id: "note-1", for: identity) }
        #expect(grantError as? EditorNoteError == .sessionEnded)

        let temporary = DefaultEditorNoteRepository(
            service: service, credentials: NECovCredentials(renewError: CredentialError.temporarilyUnavailable)
        )
        let temporaryError = await necovThrown { try await temporary.load(id: "note-1", for: identity) }
        #expect(temporaryError as? EditorNoteError == .unavailable)

        let other = SessionIdentity(subject: "fixture|someone-else", generation: UUID())
        let changed = DefaultEditorNoteRepository(
            service: service, credentials: NECovCredentials(foreignIdentity: other)
        )
        let changedError = await necovThrown { try await changed.load(id: "note-1", for: identity) }
        #expect(changedError as? EditorNoteError == .sessionChanged)
    }

    // MARK: Create and save

    /// note-editor#AC-015 note-editor#AC-020
    @Test func createReplaysTheSameRequestAndReportsEachOutcome() async throws {
        let created = try scenarioMock("note-editor-create-replay.json", "created")
        let alreadyCreated = try scenarioMock("note-editor-create-replay.json", "already-created")
        let idInUse = try scenarioMock("note-editor-create-replay.json", "id-in-use")
        let snapshot = NoteSnapshot(title: "Plan", content: necovDocument(["First"]))

        let (createdService, createdScript) = try makeNotesService([necovStep(created.status, created.body)])
        let createdRepository = syncRepository(createdService, NECovCredentials())
        #expect(try await createdRepository.create(id: "note-sync", snapshot, for: identity)
            == .saved(SavedNote(version: 1)))
        #expect(createdScript.requestReceipts.first?.method == "POST")
        #expect(createdScript.requestReceipts.first?.path == "/v1/notes")
        let sent = try JSONSerialization.jsonObject(with: try #require(createdScript.requestBodies.first ?? nil))
        let body = try #require(sent as? [String: Any])
        #expect(body["id"] as? String == "note-sync")
        #expect(body["name"] as? String == "Plan")
        #expect(body["sortKey"] as? String == "a0")
        #expect(body["parentId"] is NSNull)

        let (repeatService, _) = try makeNotesService([necovStep(alreadyCreated.status, alreadyCreated.body)])
        let repeatRepository = syncRepository(repeatService, NECovCredentials())
        #expect(try await repeatRepository.create(id: "note-sync", snapshot, for: identity)
            == .saved(SavedNote(version: 1)))

        let (conflictService, _) = try makeNotesService([necovStep(idInUse.status, idInUse.body)])
        let conflictRepository = syncRepository(conflictService, NECovCredentials())
        #expect(try await conflictRepository.create(id: "note-sync", snapshot, for: identity) == .conflict)
    }

    /// note-editor#AC-018 note-editor#AC-041
    @Test func saveSendsTheExpectedVersionAndReportsTheMergedRevision() async throws {
        let saved = try scenarioMock("note-editor-sync-save.json", "saved")
        let (service, script) = try makeNotesService([necovStep(saved.status, saved.body)])
        let repository = syncRepository(service, NECovCredentials())
        let snapshot = NoteSnapshot(title: "Plan", content: necovDocument(["First", "Second"]))

        let outcome = try await repository.save(id: "note-sync", snapshot, expectedVersion: 1, for: identity)

        #expect(outcome == .saved(SavedNote(version: 2)))
        #expect(script.requestReceipts.first?.method == "PATCH")
        #expect(script.requestReceipts.first?.path == "/v1/notes/note-sync")
        let sent = try JSONSerialization.jsonObject(with: try #require(script.requestBodies.first ?? nil))
        let body = try #require(sent as? [String: Any])
        #expect(body["expectedVersion"] as? Int == 1)
        #expect(body["content"] as? String == snapshot.content)
    }

    /// note-editor#AC-025 note-editor#AC-020
    @Test func saveOutcomesAreConflictOrUnavailable() async throws {
        let conflict = try scenarioMock("note-editor-sync-save.json", "conflict")
        let readOnly = try scenarioMock("note-editor-sync-save.json", "read-only")
        let missing = try scenarioMock("note-editor-sync-save.json", "missing")
        let snapshot = NoteSnapshot(title: "Plan", content: "{}")

        let (conflictService, _) = try makeNotesService([necovStep(conflict.status, conflict.body)])
        let conflictRepository = syncRepository(conflictService, NECovCredentials())
        #expect(try await conflictRepository.save(id: "note-sync", snapshot, expectedVersion: 2, for: identity)
            == .conflict)

        for mock in [readOnly, missing] {
            let (service, _) = try makeNotesService([necovStep(mock.status, mock.body)])
            let repository = syncRepository(service, NECovCredentials())
            let error = await necovThrown {
                try await repository.save(id: "note-sync", snapshot, expectedVersion: 1, for: identity)
            }
            #expect(error as? EditorNoteError == .unavailable)
        }
    }

    /// note-editor#AC-020
    @Test func unmergedSaveAnswerIsRejectedAsMalformed() async throws {
        let notMerged = necovNoteItem()
        let (service, _) = try makeNotesService([necovStep(200, ["status": "conflict", "item": notMerged])])
        let repository = syncRepository(service, NECovCredentials())

        let error = await necovThrown {
            try await repository.save(id: "note-sync", NoteSnapshot(title: "Plan", content: "{}"),
                                      expectedVersion: 1, for: identity)
        }

        #expect(error as? EditorNoteError == .unavailable)
    }

    /// note-editor#AC-021
    @Test func rejectedSaveIsRenewedOnceAndEndsWhenRejectedAgain() async throws {
        let saved = try scenarioMock("note-editor-sync-save.json", "saved")
        let snapshot = NoteSnapshot(title: "Plan", content: "{}")

        let (renewed, _) = try makeNotesService([
            necovStep(401, "unauthorized", token: "tok-a"),
            necovStep(saved.status, saved.body, token: "tok-b")
        ])
        let renewedRepository = syncRepository(renewed, NECovCredentials(token: "tok-a", renewedToken: "tok-b"))
        #expect(try await renewedRepository.save(id: "note-sync", snapshot, expectedVersion: 1, for: identity)
            == .saved(SavedNote(version: 2)))

        let (ended, _) = try makeNotesService([
            necovStep(401, "unauthorized", token: "tok-a"),
            necovStep(401, "unauthorized", token: "tok-b")
        ])
        let endedRepository = syncRepository(ended, NECovCredentials(token: "tok-a", renewedToken: "tok-b"))
        let error = await necovThrown {
            try await endedRepository.save(id: "note-sync", snapshot, expectedVersion: 1, for: identity)
        }
        #expect(error as? EditorNoteError == .sessionEnded)
    }

    /// note-editor#AC-020
    @Test func createWithoutAVersionIsRejectedAsMalformed() async throws {
        var noVersion = savedNoteItem()
        noVersion["version"] = nil
        let (service, _) = try makeNotesService([necovStep(201, noVersion)])
        let repository = syncRepository(service, NECovCredentials())

        let error = await necovThrown {
            try await repository.create(id: "note-sync", NoteSnapshot(title: "Plan", content: "{}"), for: identity)
        }

        #expect(error as? EditorNoteError == .unavailable)
    }

    // MARK: SyncEditorNote

    /// note-editor#AC-015 note-editor#AC-016
    @Test func onlyNonblankTitlesMayBeSent() {
        #expect(SyncEditorNote.canSend(title: "Plan"))
        #expect(!SyncEditorNote.canSend(title: ""))
        #expect(!SyncEditorNote.canSend(title: " \n\t "))
    }

    /// note-editor#AC-018
    @Test func versionedSaveGoesStraightToTheRepository() async throws {
        let repository = NECovSyncRepository(replies: [.saved(5)])
        let load = LoadEditorNote(repository: NECovEditorNoteRepository(.failure(.notFound)), identity: identity)
        let sync = SyncEditorNote(repository: repository, load: load, identity: identity)

        let outcome = try await sync(id: "note-1", NoteSnapshot(title: "Plan", content: "{}"), expectedVersion: 4)

        #expect(outcome == .saved(SavedNote(version: 5)))
        #expect((await repository.calls).map(\.isCreate) == [false])
        #expect((await repository.calls).map(\.expectedVersion) == [4])
    }

    /// note-editor#AC-020
    @Test func createReconcilesAConflictWhenTheStoredNoteAlreadyHoldsTheSnapshot() async throws {
        let snapshot = NoteSnapshot(title: "Plan", content: necovDocument(["First"]))
        let stored = EditorNote(id: "note-1", title: "Plan", rawContent: snapshot.content, access: .full, version: 7)
        let repository = NECovSyncRepository(replies: [.conflict])
        let load = LoadEditorNote(repository: NECovEditorNoteRepository(.success(stored)), identity: identity)
        let sync = SyncEditorNote(repository: repository, load: load, identity: identity)

        let outcome = try await sync(id: "note-1", snapshot, expectedVersion: nil)

        #expect(outcome == .saved(SavedNote(version: 7)))
        #expect((await repository.calls).map(\.isCreate) == [true])
    }

    /// note-editor#AC-025 note-editor#AC-020
    @Test func createStaysAConflictWhenTheStoredNoteDiffers() async throws {
        let snapshot = NoteSnapshot(title: "Plan", content: "{}")
        let differentTitle = EditorNote(id: "note-1", title: "Other", rawContent: "{}", access: .full, version: 7)
        let noVersion = EditorNote(id: "note-1", title: "Plan", rawContent: "{}", access: .full, version: nil)

        for stored in [differentTitle, noVersion] {
            let repository = NECovSyncRepository(replies: [.conflict])
            let load = LoadEditorNote(repository: NECovEditorNoteRepository(.success(stored)), identity: identity)
            let sync = SyncEditorNote(repository: repository, load: load, identity: identity)
            #expect(try await sync(id: "note-1", snapshot, expectedVersion: nil) == .conflict)
        }

        let repository = NECovSyncRepository(replies: [.conflict])
        let failing = LoadEditorNote(repository: NECovEditorNoteRepository(.failure(.unavailable)), identity: identity)
        let sync = SyncEditorNote(repository: repository, load: failing, identity: identity)
        let error = await necovThrown { try await sync(id: "note-1", snapshot, expectedVersion: nil) }
        #expect(error as? EditorNoteError == .unavailable)
    }
}

/// A fresh defaults suite per call, so the device identifier of one test never reaches another.
private func freshDefaults() -> UserDefaults {
    let suite = "note-editor-coverage.\(UUID().uuidString)"
    guard let defaults = UserDefaults(suiteName: suite) else { preconditionFailure("defaults suite opens") }
    return defaults
}
