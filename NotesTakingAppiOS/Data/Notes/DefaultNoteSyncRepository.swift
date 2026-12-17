/// Sends the editor's create and versioned save requests with the session's token.
struct DefaultNoteSyncRepository: NoteSyncRepository {
    let service: NotesService
    let credentials: any SessionCredentialProviding
    var deviceIDs = DeviceIdentifierStore()

    func create(id: String, _ snapshot: NoteSnapshot, for identity: SessionIdentity) async throws -> NoteSaveOutcome {
        let body = CreateNoteRequestDTO(
            id: id, parentId: nil, name: snapshot.title, content: snapshot.content,
            sortKey: SortKeys.first, deviceId: deviceIDs.deviceID()
        )
        return try await send(for: identity) { token in
            try await service.createNote(accessToken: token, request: body)
        }
    }

    func save(
        id: String, _ snapshot: NoteSnapshot, expectedVersion: Int64, for identity: SessionIdentity
    ) async throws -> NoteSaveOutcome {
        let body = SaveNoteRequestDTO(
            name: snapshot.title, content: snapshot.content,
            deviceId: deviceIDs.deviceID(), expectedVersion: expectedVersion
        )
        return try await send(for: identity) { token in
            try await service.saveNote(accessToken: token, itemID: id, request: body)
        }
    }

    private func send(
        for identity: SessionIdentity,
        _ call: (String) async throws -> NoteWriteResponse
    ) async throws -> NoteSaveOutcome {
        do {
            return try await credentials.authorized(for: identity) { (token: String) async throws -> NoteSaveOutcome? in
                switch try await call(token) {
                case .item(let item):
                    guard let version = item.version else { throw NotesServiceError.malformedBody }
                    return .saved(SavedNote(version: version))
                case .conflict: return .conflict
                case .unauthorized: return nil
                }
            }
        } catch NoteTitleError.sessionEnded {
            throw EditorNoteError.sessionEnded
        } catch NoteTitleError.sessionChanged {
            throw EditorNoteError.sessionChanged
        } catch {
            throw EditorNoteError.unavailable
        }
    }
}
