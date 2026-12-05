import Foundation
import CoreFoundation

enum HomePreviewContentMapper {
    private static let malformedDocumentPrefix = #"^\{\s*"version"\s*:\s*\d+\s*,\s*"blocks"\s*:"#

    static func toPreviewText(_ content: String?) -> String? {
        guard let content else { return nil }
        let source = content.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !source.isEmpty else { return content }

        guard let data = source.data(using: .utf8),
              let document = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return source.range(of: malformedDocumentPrefix, options: .regularExpression) != nil ? "" : content
        }
        guard let version = document["version"] as? NSNumber,
              CFGetTypeID(version) != CFBooleanGetTypeID(),
              document.keys.contains("blocks") else { return content }
        guard version.doubleValue == 1,
              let blocks = document["blocks"] as? [[String: Any]] else { return "" }

        let paragraphs = blocks.compactMap { block -> String? in
            guard let children = block["children"] as? [[String: Any]] else { return nil }
            let paragraph = children.compactMap { $0["text"] as? String }
                .joined()
                .trimmingCharacters(in: .whitespacesAndNewlines)
            return paragraph.isEmpty ? nil : paragraph
        }
        return paragraphs.joined(separator: "\n")
    }
}
