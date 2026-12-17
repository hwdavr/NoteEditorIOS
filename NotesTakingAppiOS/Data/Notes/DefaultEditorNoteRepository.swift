import Foundation

/// Loads the original item rather than the lossy Home or Folders preview.
struct DefaultEditorNoteRepository: EditorNoteRepository {
    let service: NotesService
    let credentials: any SessionCredentialProviding

    func load(id: String, for identity: SessionIdentity) async throws -> EditorNote {
        guard !id.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw EditorNoteError.notFound
        }
        var grant = try await checkedGrant(for: identity)
        var replayed = false
        while true {
            let response: NotesListResponse
            do {
                response = try await service.listAllItems(accessToken: grant.accessToken)
            } catch {
                throw EditorNoteError.unavailable
            }
            switch response {
            case .items(let items):
                _ = try await checkedGrant(for: identity)
                let matches = items.filter { $0.id == id }
                guard matches.count == 1, let item = matches.first, item.type == "note" else {
                    throw EditorNoteError.notFound
                }
                return EditorNote(
                    id: id,
                    title: item.name,
                    rawContent: item.content,
                    access: item.accessRole == NoteItemDTO.fullAccessRole ? .full : .readOnly,
                    version: item.version,
                    isFavorite: item.isFavorite == true,
                    parentId: item.parentId
                )
            case .unauthorized:
                if replayed {
                    await credentials.invalidate(grant)
                    throw EditorNoteError.sessionEnded
                }
                replayed = true
                do {
                    grant = try await credentials.renewAfterRejection(of: grant)
                    guard grant.identity == identity else { throw EditorNoteError.sessionChanged }
                } catch {
                    throw mapCredentialError(error)
                }
            }
        }
    }

    private func checkedGrant(for identity: SessionIdentity) async throws -> AccessGrant {
        do {
            let grant = try await credentials.accessGrant(for: identity)
            guard grant.identity == identity else { throw EditorNoteError.sessionChanged }
            return grant
        } catch {
            throw mapCredentialError(error)
        }
    }

    private func mapCredentialError(_ error: any Error) -> EditorNoteError {
        switch error {
        case CredentialError.sessionChanged, EditorNoteError.sessionChanged: .sessionChanged
        case CredentialError.sessionEnded: .sessionEnded
        default: .unavailable
        }
    }
}
