import Foundation
import os

/// Writes the SVG to the app's temporary folder under a name that says nothing about the note. An earlier file stays
/// long enough for the app it was shared with to read it.
struct TemporaryDiagramFiles: DiagramFiling {
    private static let log = Logger(
        subsystem: Bundle.main.bundleIdentifier ?? "com.example.notesapp", category: "Diagram"
    )
    private static let kept: TimeInterval = 60 * 60

    var folder = FileManager.default.temporaryDirectory.appendingPathComponent("mermaid", isDirectory: true)

    func export(_ svg: String) async -> URL? {
        let manager = FileManager.default
        do {
            try manager.createDirectory(at: folder, withIntermediateDirectories: true)
            removeOld()
            let file = folder.appendingPathComponent("diagram-\(UUID().uuidString).svg")
            try Data(svg.utf8).write(to: file, options: [.atomic, .completeFileProtection])
            return file
        } catch {
            // The error can name a path, so only its kind is recorded.
            Self.log.error("export failed: \(String(describing: type(of: error)), privacy: .public)")
            return nil
        }
    }

    private func removeOld() {
        let manager = FileManager.default
        let old = Date().addingTimeInterval(-Self.kept)
        let files = (try? manager.contentsOfDirectory(
            at: folder, includingPropertiesForKeys: [.contentModificationDateKey]
        )) ?? []
        for file in files {
            let changed = try? file.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate
            if let changed, changed < old { try? manager.removeItem(at: file) }
        }
    }
}
