#if DEBUG
import SwiftUI

// Review captures for code blocks (UI_contract.md of note-editor-code-blocks). The keyboard states are captured by
// EditorCodeReviewCaptureTests. The dark states are the same previews captured with the dark appearance.

private enum ReviewCode {
    static let kotlin = """
    fun releaseTag(version: String, build: Int): String {
        // Tag format agreed with both apps and CI
        return "release/$version+$build"
    }
    """
    static let shell = "./gradlew assembleRelease\nxcodebuild archive"

    /// Text lines and code blocks in order; a part with a language is one block.
    static func note(_ parts: [(String, String?)],
        access: EditorInitialNote.Access = .editable) -> EditorReviewFixture {
        var start = 0
        var codes: [CodeRange] = []
        for (index, part) in parts.enumerated() {
            let length = part.0.utf16.count
            if let language = part.1 {
                codes.append(CodeRange(id: "code-\(index)", start: start, end: start + length, language: language))
            }
            start += length + 1
        }
        return EditorReviewFixture(
            title: "Build notes", body: parts.map(\.0).joined(separator: "\n"), bodyCodes: codes, access: access
        )
    }

    static func ready(access: EditorInitialNote.Access = .editable) -> EditorReviewFixture {
        note([("Check the tag before release.", nil), (kotlin, "kotlin"),
              ("Run this after the tag is pushed.", nil), (shell, CodeRange.plainText),
              ("Ask Sam to review.", nil)], access: access)
    }

    static func conflictDraft() -> EditorReviewFixture {
        var fixture = EditorReviewFixture.conflicted()
        let draft = note([("Check the tag before release.", nil), (kotlin, "kotlin")])
        let sync = DraftSync(version: 1, title: "Meeting notes", content: draft.body, conflict: true)
        fixture.drafts = EditorReviewDrafts(draft: EditorDraft(
            title: "Meeting notes", styledBody: StyledText(text: draft.body, codes: draft.bodyCodes),
            generation: 1, sync: sync
        ))
        return fixture
    }
}

/// As in the frames, an edit is waiting to sync: the last full stop is typed in the editor.
@MainActor private func pendingReview(then drive: (@MainActor (EditorViewModel) -> Void)? = nil) -> some View {
    editorReview(ReviewCode.ready()) { model in
        let text = model.state.body.text
        let end = text.utf16.count + 1
        model.bodyChanged(text: text + " ", selection: TextSelection(start: end, end: end))
        drive?(model)
    }
}

@MainActor private func firstBlock(_ model: EditorViewModel) -> String { model.state.body.codes.first?.id ?? "" }

/// The states this file draws, by UI_contract State ID, for its previews and the layout tests.
@MainActor private func editorCodeReviewStates() -> ReviewStateTable {
    [
        "editor-code-ready": { AnyView(pendingReview()) },
        "editor-code-language": { AnyView(pendingReview { $0.showCodeLanguages(firstBlock($0)) }) },
        "editor-code-copied": { AnyView(pendingReview { $0.codeCopied(firstBlock($0), showingFor: .seconds(600)) }) },
        "editor-code-readonly": { AnyView(editorReview(ReviewCode.ready(access: .readOnly))) },
        "editor-code-options": { AnyView(pendingReview { $0.showCodeOptions(firstBlock($0)) }) },
        "editor-code-options-readonly": {
            AnyView(
                editorReview(ReviewCode.ready(access: .readOnly)) { $0.showCodeOptions(firstBlock($0)) }
            )
        },
        "editor-code-options-empty": {
            AnyView(
                editorReview(ReviewCode.note([("Check the tag before release.", nil), ("", CodeRange.plainText),
                                              ("Run this after the tag is pushed.", nil)])) {
                                                  $0.showCodeOptions(firstBlock($0))
                                              }
            )
        },
        "editor-conflict-draft-code": { AnyView(editorReview(ReviewCode.conflictDraft()) { $0.viewDraft() }) },
        "editor-blocks-panel-code": { AnyView(editorReview(.blocksReady) { $0.showBlocksPanel(true) }) }
    ]
}

@MainActor func editorCodeReviewState(_ id: String) -> AnyView? { editorCodeReviewStates()[id]?() }

#Preview("editor-code-ready") { editorCodeReviewState("editor-code-ready") }
#Preview("editor-code-ready-dark") { editorCodeReviewState("editor-code-ready").preferredColorScheme(.dark) }
#Preview("editor-code-language") { editorCodeReviewState("editor-code-language") }
#Preview("editor-code-language-dark") { editorCodeReviewState("editor-code-language").preferredColorScheme(.dark) }
#Preview("editor-code-copied") { editorCodeReviewState("editor-code-copied") }
#Preview("editor-code-readonly") { editorCodeReviewState("editor-code-readonly") }
#Preview("editor-code-options") { editorCodeReviewState("editor-code-options") }
#Preview("editor-code-options-dark") { editorCodeReviewState("editor-code-options").preferredColorScheme(.dark) }
#Preview("editor-code-options-readonly") { editorCodeReviewState("editor-code-options-readonly") }
#Preview("editor-code-options-empty") { editorCodeReviewState("editor-code-options-empty") }
#Preview("editor-conflict-draft-code") { editorCodeReviewState("editor-conflict-draft-code") }
#Preview("editor-conflict-draft-code-dark") {
    editorCodeReviewState("editor-conflict-draft-code").preferredColorScheme(.dark)
}
#Preview("editor-blocks-panel-code") { editorCodeReviewState("editor-blocks-panel-code") }
#Preview("editor-blocks-panel-code-dark") {
    editorCodeReviewState("editor-blocks-panel-code").preferredColorScheme(.dark)
}
#endif
