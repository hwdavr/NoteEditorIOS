import Foundation

/// Loads note titles for one session, mapping the wire items to domain titles and applying the
/// renew-and-replay-once rule to a rejected token.
struct DefaultNoteTitleRepository: NoteTitleRepository {
    /// Upper bound on titles kept from one response.
    static let maxTitles = 500

    let service: NotesService
    let credentials: SessionCredentialProviding

    func loadTitles(for identity: SessionIdentity) async throws -> [NoteTitle] {
        try await loadHome(for: identity).titles
    }

    func loadHome(for identity: SessionIdentity) async throws -> HomePreview {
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
                return Self.mapHome(items)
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
        mapHome(items).titles
    }

    static func mapHome(_ items: [NoteItemDTO]) -> HomePreview {
        var unique: [String: NoteItemDTO] = [:]
        for item in items where item.deletedAt == nil {
            guard let rawID = item.id, !rawID.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                  item.type == "folder" || item.type == "note", unique[rawID] == nil else { continue }
            unique[rawID] = item
        }
        let formatter = ISO8601DateFormatter(), fractionalFormatter = ISO8601DateFormatter()
        fractionalFormatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        var folders: [String: (name: String, date: Date)] = [:]
        for (id, item) in unique where item.type == "folder" {
            guard let name = item.name?.trimmingCharacters(in: .whitespacesAndNewlines), !name.isEmpty,
                  let timestamp = item.updatedAt,
                  let date = fractionalFormatter.date(from: timestamp)
                      ?? formatter.date(from: timestamp) else { continue }
            folders[id] = (name, date)
        }
        var counts: [String: Int] = [:]
        var titles: [NoteTitle] = []
        var seenNotes = Set<String>()
        for item in items where item.deletedAt == nil && item.type == "note" {
            // Folder ancestors come from the same walk as the counts, so a folder's filtered notes match its count.
            var ancestors = Set<String>()
            var parent = item.parentId
            var visited = Set<String>()
            while let folderID = parent, visited.insert(folderID).inserted, folders[folderID] != nil {
                ancestors.insert(folderID)
                parent = unique[folderID]?.parentId
            }
            guard let id = item.id, let canonical = unique[id], canonical.type == "note",
                  let title = NoteTitle(
                    id: id,
                    title: item.name,
                    body: HomePreviewContentMapper.toPreviewText(item.content),
                    folderIds: ancestors,
                    version: item.version,
                    editable: item.accessRole == NoteItemDTO.fullAccessRole, isFavorite: item.isFavorite == true,
                    parentId: item.parentId
                  ), seenNotes.insert(title.id).inserted else { continue }
            titles.append(title)
            for folderID in ancestors { counts[folderID, default: 0] += 1 }
        }
        var previews: [FolderPreview] = []
        for (id, folder) in folders {
            previews.append(FolderPreview(id: id, name: folder.name, updatedAt: folder.date,
                                          noteCount: counts[id, default: 0]))
        }
        previews.sort { left, right in
            if left.updatedAt == right.updatedAt { return left.id < right.id }
            return left.updatedAt > right.updatedAt
        }
        return HomePreview(folders: previews, titles: titles)
    }
}
