import Foundation

/// A read-only Home preview with a stable identifier, title and body.
struct NoteTitle: Equatable, Hashable, Sendable, Identifiable {
    static let maxLength = 256

    let id: String
    /// Trimmed, printable title, or `nil` when the note has none (the UI shows its "Untitled note" label).
    let title: String?
    let body: String?
    /// Folder ancestors of the note that Home shows; the folder filter keeps notes whose set contains the folder.
    let folderIds: Set<String>
    /// Item version this device last synced; Archive sends it. `nil` when the server did not return one.
    let version: Int64?
    /// True only for a `full_access` note; a read-only or unknown-role note cannot be archived.
    let editable: Bool
    let isFavorite: Bool
    /// The folder that holds the note directly; `nil` at the top level.
    let parentId: String?

    /// Returns `nil` for a blank identifier so a note that cannot be tracked stably is never displayed.
    init?(
        id: String?,
        title: String?,
        body: String? = nil,
        folderIds: Set<String> = [],
        version: Int64? = nil,
        editable: Bool = false,
        isFavorite: Bool = false,
        parentId: String? = nil
    ) {
        guard let id = id?.trimmingCharacters(in: .whitespacesAndNewlines), !id.isEmpty else { return nil }
        self.id = id
        self.title = Self.sanitize(title)
        self.body = body
        self.folderIds = folderIds
        self.version = version
        self.editable = editable
        self.isFavorite = isFavorite
        self.parentId = parentId?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false
            ? parentId : nil
    }

    private static func sanitize(_ value: String?) -> String? {
        guard let value else { return nil }
        let printable = value.unicodeScalars.filter { !CharacterSet.controlCharacters.contains($0) }
        let trimmed = String(String.UnicodeScalarView(printable)).trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : String(trimmed.prefix(maxLength))
    }
}

struct FolderPreview: Equatable, Sendable, Identifiable {
    let id: String
    let name: String
    let updatedAt: Date
    let noteCount: Int
}

struct HomePreview: Equatable, Sendable {
    let folders: [FolderPreview]
    let titles: [NoteTitle]
}
