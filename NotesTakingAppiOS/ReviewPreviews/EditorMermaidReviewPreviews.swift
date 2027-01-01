#if DEBUG
import SwiftUI

// Review captures for diagrams (UI_contract.md of mermaid-diagrams). The four keyboard states are captured by
// EditorMermaidReviewCaptureTests.

private enum ReviewDiagram {
    static let flowchart = "flowchart TD\nA[Start]\nB[Finish]\nA --> B"
    static let overview = "Diagram overview"
    static let trailing = "Continue your notes here."

    /// A diagram between two lines of text.
    static func note(
        _ source: String, access: EditorInitialNote.Access = .editable, title: String = "Build notes"
    ) -> EditorReviewFixture {
        let start = overview.utf16.count + 1
        let block = CodeRange(
            id: "diagram", start: start, end: start + source.utf16.count, language: nil, diagram: true
        )
        return EditorReviewFixture(
            title: title, body: [overview, source, trailing].joined(separator: "\n"), bodyCodes: [block],
            access: access
        )
    }

    static func conflictDraft() -> EditorReviewFixture {
        var fixture = EditorReviewFixture.conflicted()
        let lead = "Check the tag before release."
        let start = lead.utf16.count + 1
        let block = CodeRange(
            id: "diagram", start: start, end: start + flowchart.utf16.count, language: nil, diagram: true
        )
        let body = lead + "\n" + flowchart
        let sync = DraftSync(version: 1, title: "Meeting notes", content: body, conflict: true)
        fixture.drafts = EditorReviewDrafts(draft: EditorDraft(
            title: "Meeting notes", styledBody: StyledText(text: body, codes: [block]), generation: 1, sync: sync
        ))
        return fixture
    }
}

/// As in the frames, an edit is waiting to sync: a space is typed at the end of the note.
@MainActor private func pendingReview(
    _ source: String, then drive: (@MainActor (EditorViewModel) async -> Void)? = nil
) -> some View {
    editorReview(ReviewDiagram.note(source)) { model in
        let text = model.state.body.text + " "
        let end = text.utf16.count
        model.bodyChanged(text: text, selection: TextSelection(start: end, end: end))
        await drive?(model)
    }
}

/// Once the chart is drawn, `drive` changes what is on screen.
@MainActor private func chartReview(
    _ source: String, then drive: (@MainActor (EditorViewModel) -> Void)? = nil
) -> some View {
    pendingReview(source) { model in
        model.showDiagram("diagram", chart: true)
        guard let drive else { return }
        while model.render(of: "diagram") == nil { await Task.yield() }
        drive(model)
    }
}

/// The states this file draws, by UI_contract State ID, for its previews and the layout tests.
@MainActor private func editorMermaidReviewStates() -> ReviewStateTable {
    let flowchart = ReviewDiagram.flowchart
    let edited = flowchart.replacingOccurrences(of: "A[Start]", with: "A[Begin]")
    return [
        "mermaid-panel": { AnyView(editorReview(.blocksReady) { $0.showBlocksPanel(true) }) },
        "mermaid-source-empty": { AnyView(pendingReview("")) },
        "mermaid-source-ready": { AnyView(pendingReview(flowchart)) },
        "mermaid-template-confirm": {
            AnyView(pendingReview(edited) { $0.chooseTemplate(.sequence, for: "diagram") })
        },
        "mermaid-chart": { AnyView(chartReview(flowchart)) },
        "mermaid-error": { AnyView(chartReview("flowchart TD\nA -->")) },
        "mermaid-unsupported": { AnyView(chartReview("pie title Pets")) },
        "mermaid-empty-chart": { AnyView(chartReview("")) },
        "mermaid-options": {
            AnyView(pendingReview(flowchart) { $0.showCodeOptions("diagram") })
        },
        "mermaid-options-empty": {
            AnyView(pendingReview("") { $0.showCodeOptions("diagram") })
        },
        "mermaid-readonly": { AnyView(editorReview(ReviewDiagram.note(flowchart, access: .readOnly))) },
        "mermaid-viewer": { AnyView(chartReview(flowchart) { $0.openViewer("diagram") }) },
        "mermaid-share-error": {
            AnyView(chartReview(flowchart) { model in
                model.openViewer("diagram")
                Task { @MainActor in
                    try? await Task.sleep(for: .milliseconds(700))
                    model.diagramShared(failed: true)
                }
            })
        },
        "mermaid-document-unsupported": {
            AnyView(editorReview(EditorReviewFixture(
                title: "Meeting notes",
                body: "Discuss roadmap for the next release.\nConfirm priorities and share the updated timeline.",
                access: .unsupported
            )))
        },
        "mermaid-conflict-draft": { AnyView(editorReview(ReviewDiagram.conflictDraft()) { $0.viewDraft() }) }
    ]
}

@MainActor func editorMermaidReviewState(_ id: String) -> AnyView? { editorMermaidReviewStates()[id]?() }

#Preview("mermaid-panel") { editorMermaidReviewState("mermaid-panel") }
#Preview("mermaid-source-empty") { editorMermaidReviewState("mermaid-source-empty") }
#Preview("mermaid-source-ready") { editorMermaidReviewState("mermaid-source-ready") }
#Preview("mermaid-template-confirm") { editorMermaidReviewState("mermaid-template-confirm") }
#Preview("mermaid-chart") { editorMermaidReviewState("mermaid-chart") }
#Preview("mermaid-error") { editorMermaidReviewState("mermaid-error") }
#Preview("mermaid-unsupported") { editorMermaidReviewState("mermaid-unsupported") }
#Preview("mermaid-empty-chart") { editorMermaidReviewState("mermaid-empty-chart") }
#Preview("mermaid-options") { editorMermaidReviewState("mermaid-options") }
#Preview("mermaid-options-empty") { editorMermaidReviewState("mermaid-options-empty") }
#Preview("mermaid-readonly") { editorMermaidReviewState("mermaid-readonly") }
#Preview("mermaid-viewer") { editorMermaidReviewState("mermaid-viewer") }
#Preview("mermaid-share-error") { editorMermaidReviewState("mermaid-share-error") }
#Preview("mermaid-document-unsupported") { editorMermaidReviewState("mermaid-document-unsupported") }
#Preview("mermaid-conflict-draft") { editorMermaidReviewState("mermaid-conflict-draft") }
#endif
