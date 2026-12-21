import Foundation
@testable import NotesTakingAppiOS

// Doubles and fixtures for the note-editor unit-coverage tests. Each double records what production code asked of it;
// none of them reaches the network, the keychain or the file system except `EditorDraftStore` in its own tests.

/// Access tokens for the authenticated repositories: `token` is served until a renewal moves it to `renewedToken`.
actor NECovCredentials: SessionCredentialProviding {
    private var token: String
    private let renewedToken: String?
    private let grantError: (any Error)?
    private let renewError: (any Error)?
    private let foreignIdentity: SessionIdentity?
    private(set) var renewals = 0
    private(set) var invalidatedTokens: [String] = []

    init(
        token: String = "tok-a",
        renewedToken: String? = nil,
        grantError: (any Error)? = nil,
        renewError: (any Error)? = nil,
        foreignIdentity: SessionIdentity? = nil
    ) {
        self.token = token
        self.renewedToken = renewedToken
        self.grantError = grantError
        self.renewError = renewError
        self.foreignIdentity = foreignIdentity
    }

    func accessGrant(for identity: SessionIdentity) async throws -> AccessGrant {
        if let grantError { throw grantError }
        return AccessGrant(identity: foreignIdentity ?? identity, accessToken: token)
    }

    func renewAfterRejection(of grant: AccessGrant) async throws -> AccessGrant {
        renewals += 1
        if let renewError { throw renewError }
        guard let renewedToken else { throw CredentialError.sessionEnded }
        token = renewedToken
        return AccessGrant(identity: grant.identity, accessToken: token)
    }

    func invalidate(_ grant: AccessGrant) async {
        invalidatedTokens.append(grant.accessToken)
    }
}

/// In-memory encrypted-draft stand-in for the view model tests; `archiveConflictDraft` moves the kept text out of the
/// draft as the real store does.
actor NECovDraftRepository: EditorDraftRepository {
    private(set) var entries: [String: EditorDraft]
    private(set) var archivedIDs: [String] = []
    private(set) var persistCount = 0
    private var persistFailures: Int
    private let loadFails: Bool

    init(entries: [String: EditorDraft] = [:], persistFailures: Int = 0, loadFails: Bool = false) {
        self.entries = entries
        self.persistFailures = persistFailures
        self.loadFails = loadFails
    }

    func list(for identity: SessionIdentity) async throws -> [EditorDraftEntry] {
        entries.map { EditorDraftEntry(id: $0.key, draft: $0.value) }.sorted { $0.id < $1.id }
    }

    func load(id: String, for identity: SessionIdentity) async throws -> EditorDraft? {
        if loadFails { throw EditorDraftError.storageFailure }
        return entries[id]
    }

    func persist(_ draft: EditorDraft, id: String, for identity: SessionIdentity) async throws {
        if persistFailures > 0 {
            persistFailures -= 1
            throw EditorDraftError.storageFailure
        }
        persistCount += 1
        entries[id] = draft
    }

    func discard(id: String, generation: UInt64, for identity: SessionIdentity) async throws -> Bool {
        guard entries[id]?.generation == generation else { return false }
        entries[id] = nil
        return true
    }

    func archiveConflictDraft(id: String, for identity: SessionIdentity) async throws {
        archivedIDs.append(id)
        guard let draft = entries[id], var sync = draft.sync, sync.kept != nil else { return }
        sync.kept = nil
        entries[id] = EditorDraft(
            title: draft.title, body: draft.body, generation: draft.generation, sync: sync,
            bodyMarks: draft.bodyMarks, bodyFormulas: draft.bodyFormulas
        )
    }
}

/// Scripted create and save outcomes. Each call takes the next reply, or saves as version `n + 1` once the script ends.
/// `holdNextSave` suspends the next save until `release` so a test can edit while a request is in flight.
actor NECovSyncRepository: NoteSyncRepository {
    enum Reply: Sendable {
        case saved(Int64)
        case conflict
        case failure(EditorNoteError)
    }

    struct Call: Equatable, Sendable {
        let isCreate: Bool
        let id: String
        let snapshot: NoteSnapshot
        let expectedVersion: Int64?
    }

    private(set) var calls: [Call] = []
    private var replies: [Reply]
    private var nextVersion: Int64 = 2
    private var holdNext = false
    private var held: CheckedContinuation<Void, Never>?

    init(replies: [Reply] = []) {
        self.replies = replies
    }

    var isHeld: Bool { held != nil }

    func holdNextSave() { holdNext = true }

    func release() {
        held?.resume()
        held = nil
    }

    func create(id: String, _ snapshot: NoteSnapshot, for identity: SessionIdentity) async throws -> NoteSaveOutcome {
        calls.append(Call(isCreate: true, id: id, snapshot: snapshot, expectedVersion: nil))
        return try answer()
    }

    func save(
        id: String, _ snapshot: NoteSnapshot, expectedVersion: Int64, for identity: SessionIdentity
    ) async throws -> NoteSaveOutcome {
        calls.append(Call(isCreate: false, id: id, snapshot: snapshot, expectedVersion: expectedVersion))
        if holdNext {
            holdNext = false
            await withCheckedContinuation { held = $0 }
        }
        return try answer()
    }

    private func answer() throws -> NoteSaveOutcome {
        let reply = replies.isEmpty ? Reply.saved(nextVersion) : replies.removeFirst()
        switch reply {
        case .saved(let version):
            nextVersion = version + 1
            return .saved(SavedNote(version: version))
        case .conflict:
            return .conflict
        case .failure(let error):
            throw error
        }
    }
}

/// The stored note the editor loads for a conflict or a reload. `setResult` changes what the next load returns.
actor NECovEditorNoteRepository: EditorNoteRepository {
    private var result: Result<EditorNote, EditorNoteError>

    init(_ result: Result<EditorNote, EditorNoteError>) {
        self.result = result
    }

    func setResult(_ result: Result<EditorNote, EditorNoteError>) {
        self.result = result
    }

    func load(id: String, for identity: SessionIdentity) async throws -> EditorNote {
        try result.get()
    }
}

/// Folder tree with one folder destination, so the Move picker has a target besides the note itself.
struct NECovCollections: CollectionsRepository {
    func loadCollections(for identity: SessionIdentity) async throws -> NoteCollections {
        NoteCollections(tree: [
            TreeItem(id: "work", isFolder: true, name: "Work", parentId: nil, sortKey: "a0", version: 1),
            TreeItem(id: "note-1", isFolder: false, name: "Plan", parentId: nil, sortKey: "a1", version: 1)
        ])
    }

    func createItem(
        isFolder: Bool,
        parentId: String?,
        name: String,
        sortKey: String,
        for identity: SessionIdentity
    ) async throws {}
}

/// Counts callbacks made by the view model; the closures that report it are not `Sendable`.
final class NECovCounter {
    var value = 0
}

/// A version-1 stored document with one unchecked, unmarked paragraph per line; block ids are `block-1`, `block-2`, ...
func necovDocument(_ lines: [String]) -> String {
    let blocks: [[String: Any]] = lines.enumerated().map { index, line in
        [
            "id": "block-\(index + 1)",
            "type": "paragraph",
            "children": [["text": line, "marks": [String]()]],
            "checked": false
        ]
    }
    guard let data = try? JSONSerialization.data(
        withJSONObject: ["version": 1, "blocks": blocks], options: [.sortedKeys]
    ) else { preconditionFailure("fixture document encodes") }
    guard let text = String(data: data, encoding: .utf8) else { preconditionFailure("fixture is UTF-8") }
    return text
}

/// JSON bytes for a response body; strings encode as JSON string fragments, matching the shared scenario files.
func necovJSON(_ value: Any) -> Data {
    guard let data = try? JSONSerialization.data(withJSONObject: value, options: [.fragmentsAllowed]) else {
        preconditionFailure("fixture response encodes")
    }
    return data
}

/// One `Item` as `GET /v1/items` returns it.
func necovNoteItem(
    id: String = "note-1",
    type: String = "note",
    name: String? = "Plan",
    content: String? = "",
    accessRole: String = "full_access",
    version: Int64? = 3,
    isFavorite: Bool = false,
    parentId: String? = nil
) -> [String: Any] {
    var item: [String: Any] = [
        "id": id, "type": type, "accessRole": accessRole, "isFavorite": isFavorite, "deletedAt": NSNull()
    ]
    if let name { item["name"] = name }
    if let content { item["content"] = content }
    if let version { item["version"] = version }
    if let parentId { item["parentId"] = parentId }
    return item
}

/// One scripted Notes answer for the stub service, matched to `token`.
func necovStep(_ status: Int, _ body: Any, token: String = "tok-a") -> NotesStubScript.Step {
    NotesStubScript.Step(authorization: token, status: status, body: necovJSON(body), hold: false)
}

/// Runs `operation` and returns the error it throws, or `nil` when it succeeds.
func necovThrown<T>(_ operation: () async throws -> T) async -> Error? {
    do {
        _ = try await operation()
        return nil
    } catch {
        return error
    }
}
