import Foundation

/// Loads note titles for one session, mapping the wire items to domain titles and applying the
/// renew-and-replay-once rule to a rejected token.
struct DefaultNoteTitleRepository: NoteTitleRepository {
    /// Upper bound on titles kept from one response.
    static let maxTitles = 500

    let service: NotesService
    let credentials: SessionCredentialProviding

    func loadTitles(for identity: SessionIdentity) async throws -> [NoteTitle] {
        var grant = try await grant { try await credentials.accessGrant(for: identity) }
        var replayed = false
        while true {
            let response: NotesListResponse
            do {
                response = try await service.listNotes(accessToken: grant.accessToken)
            } catch {
                throw NoteTitleError.unavailable
            }
            switch response {
            case .items(let items):
                // A sign-out or newer sign-in during the request makes this result stale.
                _ = try await self.grant { try await credentials.accessGrant(for: identity) }
                return Self.map(items)
            case .unauthorized:
                if replayed {
                    await credentials.invalidate(grant)
                    throw NoteTitleError.sessionEnded
                }
                replayed = true
                grant = try await self.grant { try await credentials.renewAfterRejection(of: grant) }
            }
        }
    }

    private func grant(_ operation: () async throws -> AccessGrant) async throws -> AccessGrant {
        do {
            return try await operation()
        } catch CredentialError.sessionChanged {
            throw NoteTitleError.sessionChanged
        } catch CredentialError.sessionEnded {
            throw NoteTitleError.sessionEnded
        } catch {
            throw NoteTitleError.unavailable
        }
    }

    static func map(_ items: [NoteItemDTO]) -> [NoteTitle] {
        var seen = Set<String>()
        var titles: [NoteTitle] = []
        for item in items where item.deletedAt == nil && (item.type == nil || item.type == "note") {
            guard let title = NoteTitle(id: item.id, title: item.name), seen.insert(title.id).inserted else { continue }
            titles.append(title)
            if titles.count == maxTitles { break }
        }
        return titles
    }
}
