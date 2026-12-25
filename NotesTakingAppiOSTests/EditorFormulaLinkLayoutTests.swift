import SwiftUI
import Testing
@testable import NotesTakingAppiOS

/// Structural checks, in process, for the editor's formula and note link states.
@MainActor @Suite(.serialized)
struct EditorFormulaLinkLayoutTests {
    // state:formula-format-row note-editor#AC-058
    @Test func formatRowOffersFormulaOnAnEditableNote() async throws {
        let screen = try HostedScreen(editorReview(.formulaBackground) { $0.openFormatRow() })
        defer { screen.close() }

        let formula = try await screen.element("editor_format_formula")

        #expect(formula.isEnabled, "Formula is disabled on the editable note")
        #expect(screen.exists("editor_body"), "The body is missing while the row is open")
    }

    // state:formula-rendered note-editor#AC-117
    @Test func shortFormulaStaysInlineWithItsText() async throws {
        let screen = try HostedScreen(editorReview(.formula("x^2")))
        defer { screen.close() }

        let formula = try await screen.element("editor_formula_rendered")
        let body = try await screen.element("editor_body")

        #expect(formula.value == "x^2", "The formula reads \(formula.value ?? "nothing")")
        #expect(formula.frame.width > 0 && formula.frame.width < 80, "The formula is wider than its math")
        #expect(formula.frame.height > 0 && formula.frame.height <= 32, "The formula takes a full line")
        #expect(formula.frame.width <= body.frame.width, "The formula is wider than the note")
    }

    // state:link-picker-loading note-editor#AC-126
    @Test func linkPickerShowsProgressBelowItsSearchField() async throws {
        let screen = try HostedScreen(linkPicker(.held))
        defer { screen.close() }

        try await screen.expectStacked(["link_picker_back", "link_picker_search", "link_picker_message"])

        #expect(screen.exists("link_picker_loading"), "The spinner is missing")
    }

    // state:link-picker-empty note-editor#AC-126
    @Test func linkPickerWithoutNotesCentresItsMessage() async throws {
        let screen = try HostedScreen(linkPicker(.empty))
        defer { screen.close() }

        try await screen.expectStacked(["link_picker_back", "link_picker_search", "link_picker_message"])

        let search = try await screen.element("link_picker_search")
        let message = try await screen.element("link_picker_message")
        let middle = (search.frame.maxY + screen.bounds.maxY) / 2
        #expect(try await screen.disappears("link_picker_loading"), "The spinner stayed after the notes loaded")
        #expect(!screen.exists("link_picker_note"), "A note is listed")
        #expect(abs(message.frame.midY - middle) <= 12, "The message is not centred below the search field")
    }

    // state:editor-link-ready note-editor#AC-135
    @Test func linkedNoteShowsNoLinkActionsAwayFromTheLink() async throws {
        let body = "See Groceries"
        let screen = try HostedScreen(editorReview(
            EditorReviewFixture(body: body, bodyLinks: [LinkSpan(start: 4, end: 13, targetId: "groceries")])
        ))
        defer { screen.close() }

        #expect(try await screen.element("editor_body").value == body, "The linked text differs")
        #expect(screen.exists("editor_tool_link"), "Link is missing from the toolbar")
        #expect(!screen.exists("editor_link_bar"), "The link actions show away from the link")
    }

    /// The picker over the editor, as Link in the toolbar opens it.
    private func linkPicker(_ notes: LinkableNotes) -> some View {
        editorReview {
            let identity = SessionIdentity(subject: "layout", generation: UUID())
            $0.state.linkPicker = LinkPickerViewModel(
                currentNoteId: "review-note", currentTitle: "Meeting notes",
                loadCandidates: LoadLinkCandidates(repository: notes, identity: identity)
            )
        }
    }
}

/// No note to link to, or a list that never arrives.
private enum LinkableNotes: NoteTitleRepository {
    case empty, held

    func loadTitles(for identity: SessionIdentity) async throws -> [NoteTitle] {
        try await loadHome(for: identity).titles
    }

    func loadHome(for identity: SessionIdentity) async throws -> HomePreview {
        if self == .held { try await Task.sleep(for: .seconds(3600)) }
        return HomePreview(folders: [], titles: [])
    }
}
