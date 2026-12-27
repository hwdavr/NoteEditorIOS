import Foundation
import JavaScriptCore
import os

/// highlight.js in the system JavaScriptCore. The context has no access to the app: it holds the two bundled scripts,
/// and the code reaches them as an argument, never as part of a script. JavaScriptCore offers no public time limit, so
/// only the size of a block bounds a run; it runs off the main actor, apart from typing.
actor JavaScriptCodeHighlighter: CodeHighlighting {
    private static let log = Logger(
        subsystem: Bundle.main.bundleIdentifier ?? "com.example.notesapp", category: "CodeHighlighting"
    )
    private static let scripts = ["highlight.min", "highlight-tokens"]

    private let bundle: Bundle
    private var context: JSContext?
    private var failed = false

    init(bundle: Bundle = .main) {
        self.bundle = bundle
    }

    func highlight(_ code: String, language: CodeLanguage) async -> [CodeToken]? {
        let length = code.utf16.count
        guard language != .plaintext, length > 0 else { return [] }
        guard length <= maxHighlightedCodeLength, let context = engine() else { return nil }
        let function = context.objectForKeyedSubscript("codeTokens")
        let output = function?.call(withArguments: [code, language.rawValue])
        if context.exception != nil {
            context.exception = nil
            Self.log.error("highlighting failed")
            return nil
        }
        return output?.toString().flatMap { Self.tokens(from: $0, length: length) }
    }

    /// The ranges are only used as colors, so anything that does not fit the code is refused.
    static func tokens(from output: String, length: Int) -> [CodeToken]? {
        guard let ranges = try? JSONSerialization.jsonObject(with: Data(output.utf8)) as? [[Any]] else { return nil }
        var tokens: [CodeToken] = []
        for range in ranges {
            guard range.count == 3, let start = range[0] as? Int, let end = range[1] as? Int,
                  let kind = (range[2] as? String).flatMap(CodeTokenKind.init(rawValue:)),
                  start >= 0, start < end, end <= length else { return nil }
            tokens.append(CodeToken(start: start, end: end, kind: kind))
        }
        return tokens
    }

    private func engine() -> JSContext? {
        if let context { return context }
        guard !failed, let context = JSContext() else { return unavailable() }
        for name in Self.scripts {
            guard let url = bundle.url(forResource: name, withExtension: "js", subdirectory: "Highlighting"),
                  let script = try? String(contentsOf: url, encoding: .utf8) else { return unavailable() }
            context.evaluateScript(script)
            if context.exception != nil { return unavailable() }
        }
        self.context = context
        return context
    }

    private func unavailable() -> JSContext? {
        if !failed { Self.log.error("the highlighter is unavailable") }
        failed = true
        return nil
    }
}
