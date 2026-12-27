#if DEBUG
import SwiftUI

// Review captures for block types (UI_contract.md of note-editor-blocks). The keyboard state and the scrolled panel
// are captured by EditorBlocksReviewCaptureTests.

struct ReviewLine {
    let text: String
    var type: BlockType?
    var checked = false
    var isOpen = true

    init(_ text: String, _ type: BlockType? = nil, checked: Bool = false, isOpen: Bool = true) {
        self.text = text
        self.type = type
        self.checked = checked
        self.isOpen = isOpen
    }
}

extension EditorReviewFixture {
    static func blocks(_ lines: [ReviewLine], access: EditorInitialNote.Access = .editable) -> EditorReviewFixture {
        var start = 0
        var found: [LineBlock] = []
        for line in lines {
            if let type = line.type {
                found.append(LineBlock(start: start, checked: line.checked, type: type, isOpen: line.isOpen))
            }
            start += line.text.utf16.count + 1
        }
        return EditorReviewFixture(
            title: "Launch plan", body: lines.map(\.text).joined(separator: "\n"), bodyBlocks: found, access: access
        )
    }

    static let blocksReady = blocks([
        ReviewLine("Goals", .heading1),
        ReviewLine("Ship the update in January."),
        ReviewLine("Scope", .heading2),
        ReviewLine("Both apps", .bulleted),
        ReviewLine("Shared content rules for every block type on each platform", .bulleted),
        ReviewLine("Steps", .heading3),
        ReviewLine("Freeze the design", .numbered),
        ReviewLine("Test on a real device", .numbered),
        ReviewLine("From the review", .heading4),
        ReviewLine("Keep the note as the writer left it", .quote)
    ])

    static let blocksMore = blocks([
        ReviewLine("Confirm the date", .todo),
        ReviewLine("Book the demo room", .todo),
        ReviewLine("Open questions", .toggle),
        ReviewLine("Who writes the release notes?"),
        ReviewLine("Do we tell beta users first?"),
        ReviewLine("Last year's notes", .toggle, isOpen: false),
        ReviewLine("The store review takes about a week, so submit early.", .callout),
        ReviewLine("Small releases are easier to trust.", .quote),
        ReviewLine("Said at the retro.", .quote)
    ])

    static let blocksReadOnly = blocks([
        ReviewLine("Scope", .heading2),
        ReviewLine("Both apps", .bulleted),
        ReviewLine("Freeze the design", .numbered),
        ReviewLine("Book the demo room", .todo),
        ReviewLine("Last year's notes", .toggle, isOpen: false),
        ReviewLine("The store review takes about a week, so submit early.", .callout)
    ], access: .readOnly)
}

// As in the frames, an edit is waiting to sync: the last full stop is typed, and the first to-do ticked, in the editor.
@MainActor private func readyReview(panel: Bool = false) -> some View {
    editorReview(.blocksReady) { model in
        let text = model.state.body.text
        let end = text.utf16.count + 1
        model.bodyChanged(text: text + ".", selection: TextSelection(start: end, end: end))
        if panel { model.showBlocksPanel(true) }
    }
}

/// The states this file draws, by UI_contract State ID, for its previews and the layout tests.
@MainActor private func editorBlocksReviewStates() -> ReviewStateTable {
    [
        "editor-blocks-ready": { AnyView(readyReview()) },
        "editor-blocks-panel": { AnyView(readyReview(panel: true)) },
        "editor-blocks-more": {
            AnyView(
                editorReview(.blocksMore) { model in
                    if let first = model.state.body.blocks.first { model.toggleTick(at: first.start) }
                }
            )
        },
        "editor-blocks-readonly": { AnyView(editorReview(.blocksReadOnly)) }
    ]
}

@MainActor func editorBlocksReviewState(_ id: String) -> AnyView? { editorBlocksReviewStates()[id]?() }

#Preview("editor-blocks-ready") { editorBlocksReviewState("editor-blocks-ready") }
#Preview("editor-blocks-dark") { editorBlocksReviewState("editor-blocks-ready").preferredColorScheme(.dark) }
#Preview("editor-blocks-panel") { editorBlocksReviewState("editor-blocks-panel") }
#Preview("editor-blocks-more") { editorBlocksReviewState("editor-blocks-more") }
#Preview("editor-blocks-more-dark") { editorBlocksReviewState("editor-blocks-more").preferredColorScheme(.dark) }
#Preview("editor-blocks-readonly") { editorBlocksReviewState("editor-blocks-readonly") }
#endif
