#if DEBUG
import SwiftUI

// Review captures for checklists (UI_contract.md of note-editor-checklists, the states without a keyboard). The
// keyboard state is captured by EditorChecklistReviewCaptureTests.

private extension EditorReviewFixture {
    /// The note of the checklist frames: a ticked item, a wrapped one and one with a mark, between plain lines.
    static func checklist(ticked: Bool = true, access: EditorInitialNote.Access = .editable) -> EditorReviewFixture {
        let items = [
            "Confirm the date", "Send the draft announcement to the design and support teams for review",
            "Book the demo room"
        ]
        let intro = "Before the release:"
        let body = ([intro] + items + ["Notes from Monday are in the shared folder."]).joined(separator: "\n")
        var start = intro.utf16.count + 1
        var positions: [LineBlock] = []
        for item in items {
            positions.append(LineBlock(start: start, checked: ticked && positions.isEmpty))
            start += item.utf16.count + 1
        }
        let bold = positions[2].start
        return EditorReviewFixture(
            title: "Launch plan", body: body, bodyMarks: [MarkSpan(start: bold, end: bold + 4, marks: .bold)],
            bodyBlocks: positions, access: access
        )
    }
}

// The first item is ticked in the editor, so the note is pending and Undo is available, as in the frame.

/// The states this file draws, by UI_contract State ID, for its previews and the layout tests.
@MainActor private func editorChecklistReviewStates() -> ReviewStateTable {
    [
        "editor-checklist-ready": {
            AnyView(
                editorReview(.checklist(ticked: false)) { model in
                    if let first = model.state.body.blocks.first { model.toggleTick(at: first.start) }
                }
            )
        },
        "editor-checklist-readonly": { AnyView(editorReview(.checklist(access: .readOnly))) }
    ]
}

@MainActor func editorChecklistReviewState(_ id: String) -> AnyView? { editorChecklistReviewStates()[id]?() }

#Preview("editor-checklist-ready") { editorChecklistReviewState("editor-checklist-ready") }
#Preview("editor-checklist-dark") { editorChecklistReviewState("editor-checklist-ready").preferredColorScheme(.dark) }
#Preview("editor-checklist-readonly") { editorChecklistReviewState("editor-checklist-readonly") }
#endif
