import Foundation

/// A search query as folded words. Case and accents are ignored, and text is matched literally.
struct SearchQuery: Equatable, Sendable {
    private let words: [String]

    init(_ raw: String) {
        words = Self.fold(raw).unicodeScalars
            .split { $0.properties.isWhitespace }
            .map { String(String.UnicodeScalarView($0)) }
    }

    var isBlank: Bool { words.isEmpty }

    /// Every word must be part of one of the fields; a word never spans two fields. The fields are folded.
    func matches(foldedFields: [String]) -> Bool {
        words.allSatisfy { word in
            foldedFields.contains { ($0 as NSString).range(of: word, options: .literal).location != NSNotFound }
        }
    }

    /// Canonical decomposition without combining marks, lowercased; the two Greek sigmas are one letter.
    static func fold(_ text: String) -> String {
        let scalars = text.decomposedStringWithCanonicalMapping.unicodeScalars
            .filter { !(0x300...0x36F).contains($0.value) }
        return String(String.UnicodeScalarView(scalars))
            .lowercased()
            .replacingOccurrences(of: "\u{03C2}", with: "\u{03C3}", options: .literal)
    }
}
