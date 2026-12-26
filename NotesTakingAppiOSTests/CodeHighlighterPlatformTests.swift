import Foundation
import Testing
@testable import NotesTakingAppiOS

/// The real highlighter: highlight.js from the app bundle in the system JavaScriptCore.
struct CodeHighlighterPlatformTests {
    private let highlighter = JavaScriptCodeHighlighter()

    private struct Sample {
        let language: CodeLanguage
        let code: String
        let tokens: [CodeToken]
    }

    private func samples(_ scenario: SharedScenario) throws -> [Sample] {
        let raw = try #require(scenario.json["samples"] as? [[String: Any]])
        return try raw.map { sample in
            let tokens = try #require(sample["tokens"] as? [[String: Any]])
            return Sample(
                language: CodeLanguage(stored: sample["language"] as? String),
                code: try #require(sample["code"] as? String),
                tokens: try tokens.map { token in
                    CodeToken(
                        start: try #require(token["start"] as? Int), end: try #require(token["end"] as? Int),
                        kind: try #require((token["kind"] as? String).flatMap(CodeTokenKind.init(rawValue:)))
                    )
                }
            )
        }
    }

    /// intent#SC-003 code-blocks#AC-042
    @Test func everyLanguageColorsItsSampleOnTheRealEngine() async throws {
        let samples = try samples(try SharedScenario.load("note-editor-code-highlighting.json"))
        #expect(Set(samples.map(\.language)) == Set(CodeLanguage.allCases))

        for sample in samples {
            let tokens = await highlighter.highlight(sample.code, language: sample.language)
            #expect(tokens == sample.tokens, "\(sample.language.rawValue) was colored differently")
            #expect(sample.language == .plaintext || !sample.tokens.isEmpty)
        }
    }

    /// code-blocks#AC-043
    /// Code that looks like script, or would end a string, is only ever colored.
    @Test func codeIsPassedAsData() async throws {
        let code = ##"'); throw new Error("run"); ('\ \u{2028}</script> ${x} `y`"##

        let tokens = try #require(await highlighter.highlight(code, language: .javascript))

        #expect(tokens.allSatisfy { $0.end <= code.utf16.count })
        let next = await highlighter.highlight("const a = 1", language: .javascript)
        #expect(next?.first == CodeToken(start: 0, end: 5, kind: .keyword))
    }

    /// code-blocks#AC-044
    @Test func anOversizedBlockIsLeftPlain() async {
        let code = String(repeating: "a", count: maxHighlightedCodeLength + 1)

        #expect(await highlighter.highlight(code, language: .kotlin) == nil)
    }

    /// code-blocks#AC-043
    @Test func theLargestColoredBlockFinishesInTime() async throws {
        let line = "val a = \"b\" // c\n"
        let code = String(repeating: line, count: maxHighlightedCodeLength / line.utf16.count)
        let clock = ContinuousClock()
        let started = clock.now

        let tokens = try #require(await highlighter.highlight(code, language: .kotlin))

        #expect(clock.now - started < .seconds(2))
        #expect(!tokens.isEmpty)
    }

    /// code-blocks#AC-044
    @Test func aMissingScriptLeavesCodePlain() async {
        let broken = JavaScriptCodeHighlighter(bundle: Bundle(for: BundleMarker.self))

        #expect(await broken.highlight("val a", language: .kotlin) == nil)
    }
}

private final class BundleMarker {}
