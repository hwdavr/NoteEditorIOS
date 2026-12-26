@testable import NotesTakingAppiOS

/// Colors what the test says; `nil` stands for code that cannot be highlighted.
struct FakeCodeHighlighter: CodeHighlighting {
    var tokens: @Sendable (String, CodeLanguage) -> [CodeToken]? = { _, _ in [] }

    func highlight(_ code: String, language: CodeLanguage) async -> [CodeToken]? {
        tokens(code, language)
    }
}
