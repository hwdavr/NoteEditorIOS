import Foundation

/// A note reduced to what Home displays: its stable identifier and optional title. Bodies, timestamps and
/// sharing data never enter the domain model.
struct NoteTitle: Equatable, Hashable, Sendable, Identifiable {
    static let maxLength = 256

    let id: String
    /// Trimmed, printable title, or `nil` when the note has none (the UI shows its "Untitled note" label).
    let title: String?

    /// Returns `nil` for a blank identifier so a note that cannot be tracked stably is never displayed.
    init?(id: String?, title: String?) {
        guard let id = id?.trimmingCharacters(in: .whitespacesAndNewlines), !id.isEmpty else { return nil }
        self.id = id
        self.title = Self.sanitize(title)
    }

    private static func sanitize(_ value: String?) -> String? {
        guard let value else { return nil }
        let printable = value.unicodeScalars.filter { !CharacterSet.controlCharacters.contains($0) }
        let trimmed = String(String.UnicodeScalarView(printable)).trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : String(trimmed.prefix(maxLength))
    }
}
