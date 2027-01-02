#if DEBUG
import SwiftUI

// Review captures for web bookmarks (UI_contract.md of web-bookmarks). The four keyboard states, and the blocks panel
// scrolled to its Advanced group, are captured by EditorBookmarkReviewCaptureTests.

/// A page that has not answered yet.
private struct UnansweredPageLookup: PageDetailsLookup {
    func details(for address: String) async -> PageDetails? {
        try? await Task.sleep(for: .seconds(600))
        return nil
    }
}

private enum ReviewBookmark {
    static let title = "Field journal"
    static let address = "https://guide.example/field-notes"
    static let intro = "Reference for our next field visit."
    static let outro = "Add trail conditions below."
    static let card = #"{"id":"b1","type":"web_bookmark","url":"https://guide.example/field-notes","description":"#
        + #""A short guide to recording observations outdoors.","children":[{"text":"Field notes"}],"checked":false}"#
    static let invalidCard = #"{"id":"b1","type":"web_bookmark","children":[{"text":"x"}],"checked":false}"#

    private static func paragraph(_ id: String, _ text: String) -> String {
        #"{"id":"\#(id)","type":"paragraph","children":[{"text":"\#(text)"}],"checked":false}"#
    }

    /// The two lines of the frames, with `block` between them when there is one.
    static func shown(_ block: String? = card, intro: String = intro, outro: String? = outro) -> StyledText {
        let blocks = [paragraph("p1", intro), block, outro.map { paragraph("p2", $0) }].compactMap { $0 }
        let content = #"{"version":1,"blocks":[\#(blocks.joined(separator: ","))]}"#
        let document = NoteDocument(content: content) ?? NoteDocument(protecting: content)
        return document?.styledText ?? StyledText(text: intro)
    }

    static func note(
        _ block: String? = card, access: EditorInitialNote.Access = .editable
    ) -> EditorReviewFixture {
        let text = shown(block)
        return EditorReviewFixture(
            title: title, body: text.text, bodyBlocks: text.blocks, bodyCodes: text.codes, access: access
        )
    }

    /// The note of the reused recovery frames, with the bookmark kept in its unsent draft.
    static func unsent(conflict: Bool) -> EditorReviewFixture {
        let meeting = "Meeting notes"
        let text = shown(intro: "Discuss roadmap for the next release.", outro: nil)
        let sync = DraftSync(version: 1, title: meeting, content: "Discuss roadmap", conflict: conflict)
        var fixture = conflict ? EditorReviewFixture.conflicted() : EditorReviewFixture(savesFail: true)
        fixture.drafts = EditorReviewDrafts(draft: EditorDraft(
            title: meeting, styledBody: text, generation: 1, sync: sync
        ))
        return fixture
    }

    static func waiting() -> EditorReviewFixture {
        var fixture = note(nil)
        fixture.pageDetails = LookUpPageDetails(lookup: UnansweredPageLookup()) { _ in
            try? await Task.sleep(for: .seconds(600))
        }
        return fixture
    }
}

@MainActor private func addressReview(_ fixture: EditorReviewFixture, saves: Bool = false) -> some View {
    editorReview(fixture) { model in
        model.addBookmark()
        model.setBookmarkDraft(ReviewBookmark.address)
        if saves { model.saveBookmark() }
    }
}

/// The states this file draws, by UI_contract State ID, for its previews and the layout tests.
@MainActor private func editorBookmarkReviewStates() -> ReviewStateTable {
    [
        "bookmark-panel": { AnyView(editorReview(ReviewBookmark.note(nil)) { $0.showBlocksPanel(true) }) },
        "bookmark-address-ready": { AnyView(addressReview(ReviewBookmark.note(nil))) },
        // The design draws the progress arc at rest.
        "bookmark-preview": {
            AnyView(addressReview(ReviewBookmark.waiting(), saves: true).environment(\.reviewStaticProgress, true))
        },
        "bookmark-card-saved": { AnyView(editorReview(ReviewBookmark.note())) },
        "bookmark-actions": { AnyView(editorReview(ReviewBookmark.note()) { $0.showBookmarkActions("b1") }) },
        "bookmark-delete": { AnyView(editorReview(ReviewBookmark.note()) { $0.requestDeleteBookmark("b1") }) },
        "bookmark-readonly": { AnyView(editorReview(ReviewBookmark.note(access: .readOnly))) },
        "bookmark-browser-error": { AnyView(editorReview(ReviewBookmark.note()) { $0.bookmarkOpenFailed() }) },
        "bookmark-unsupported": {
            AnyView(editorReview(ReviewBookmark.note(ReviewBookmark.invalidCard, access: .unsupported)))
        },
        "bookmark-save-error": { AnyView(editorReview(ReviewBookmark.unsent(conflict: false))) },
        "bookmark-conflict": {
            AnyView(editorReview(ReviewBookmark.unsent(conflict: true)) { $0.viewDraft() })
        }
    ]
}

@MainActor func editorBookmarkReviewState(_ id: String) -> AnyView? { editorBookmarkReviewStates()[id]?() }

#Preview("bookmark-panel") { editorBookmarkReviewState("bookmark-panel") }
#Preview("bookmark-address-ready") { editorBookmarkReviewState("bookmark-address-ready") }
#Preview("bookmark-preview") { editorBookmarkReviewState("bookmark-preview") }
#Preview("bookmark-card-saved") { editorBookmarkReviewState("bookmark-card-saved") }
#Preview("bookmark-actions") { editorBookmarkReviewState("bookmark-actions") }
#Preview("bookmark-delete") { editorBookmarkReviewState("bookmark-delete") }
#Preview("bookmark-readonly") { editorBookmarkReviewState("bookmark-readonly") }
#Preview("bookmark-browser-error") { editorBookmarkReviewState("bookmark-browser-error") }
#Preview("bookmark-unsupported") { editorBookmarkReviewState("bookmark-unsupported") }
#Preview("bookmark-save-error") { editorBookmarkReviewState("bookmark-save-error") }
#Preview("bookmark-conflict") { editorBookmarkReviewState("bookmark-conflict") }
#endif
