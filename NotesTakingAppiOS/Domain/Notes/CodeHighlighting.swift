import Foundation

/// The languages a code block offers, in the order offered. The raw value is the name kept in the note.
enum CodeLanguage: String, CaseIterable, Sendable {
    case plaintext, kotlin, swift, java, javascript, python, json, shell, typescript, html, css, sql
    case cLanguage = "c"
    case cpp
    case golang = "go"
    case rust

    /// An unknown or missing name shows as Plain Text; the stored value itself is left as it is.
    init(stored: String?) {
        self = stored.flatMap(CodeLanguage.init(rawValue:)) ?? .plaintext
    }
}

enum CodeTokenKind: String, Sendable {
    case keyword, string, comment
}

/// One colored range of a block's code, in UTF-16 units; `end` is excluded.
struct CodeToken: Equatable, Sendable {
    var start: Int
    var end: Int
    let kind: CodeTokenKind
}

/// Colors code on the device.
protocol CodeHighlighting: Sendable {
    /// The colored ranges of `code`; `nil` when it cannot be highlighted, which shows it plain.
    func highlight(_ code: String, language: CodeLanguage) async -> [CodeToken]?
}

/// A longer block is shown plain: highlighting work stays bounded whatever a note holds.
let maxHighlightedCodeLength = 20_000

/// The ranges last made for a block, with the code and language they were made from. Kept in memory only.
struct CodeHighlight: Equatable, Sendable {
    let code: String
    let language: CodeLanguage
    let tokens: [CodeToken]

    /// The ranges to draw over `current` while newer ones are on their way: those in the unchanged beginning stay,
    /// those in the unchanged end move with it and those the edit touches are left out.
    func tokens(for current: String) -> [CodeToken] {
        if current.utf16.elementsEqual(code.utf16) { return tokens }
        let old = Array(code.utf16), new = Array(current.utf16)
        let shorter = min(old.count, new.count)
        var head = 0
        while head < shorter && old[head] == new[head] { head += 1 }
        var tail = 0
        while tail < shorter - head && old[old.count - 1 - tail] == new[new.count - 1 - tail] { tail += 1 }
        let moved = new.count - old.count
        return tokens.compactMap { token in
            if token.end <= head { return token }
            guard token.start >= old.count - tail else { return nil }
            return CodeToken(start: token.start + moved, end: token.end + moved, kind: token.kind)
        }
    }
}
