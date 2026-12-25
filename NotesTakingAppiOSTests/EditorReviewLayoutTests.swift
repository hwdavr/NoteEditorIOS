import SwiftUI
import Testing
@testable import NotesTakingAppiOS

/// Structural checks, in process, for the note editor conformance states that need no keyboard, typing, gesture or
/// navigation. They use the fixtures of the editor's review previews. `EditorReviewStructureTests` checks the others.
///
/// The two skeleton tests carry no state tag: they draw the editor's own skeleton, while a saved note opens on the one
/// in `MainTabView`, which the tagged XCUITests check.
@MainActor @Suite(.serialized)
struct EditorReviewLayoutTests {
    private static let tools = ["add", "format", "checklist", "link", "mention", "comment", "smile", "undo", "redo"]
    private static let formatControls = [
        "body", "bold", "italic", "underline", "strike", "link", "code", "formula", "collapse"
    ]

    // MARK: Loading and status states

    /// Editor skeleton, shimmering.
    @Test func shimmeringSkeletonStandsInForTheNote() async throws {
        let screen = try HostedScreen(editorReview { $0.state.phase = .loading })
        defer { screen.close() }
        try await expectSkeleton(on: screen)
    }

    /// Editor skeleton, static.
    @Test func staticSkeletonStandsInForTheNote() async throws {
        let screen = try HostedScreen(
            editorReview { $0.state.phase = .loading }.environment(\.shimmerPreviewStatic, true)
        )
        defer { screen.close() }
        try await expectSkeleton(on: screen)
    }

    // state:editor-status-none
    @Test func untouchedNoteShowsNoStatusAndEveryTool() async throws {
        let screen = try HostedScreen(editorReview())
        defer { screen.close() }

        let title = try await screen.element("editor_title")
        let body = try await screen.element("editor_body")

        #expect(!screen.exists("editor_sync_status"), "A status shows before any edit")
        #expect(title.isEnabled && body.isEnabled, "The editable note is not editable")
        try await screen.expectTopBar()
        #expect(try await screen.element("editor_more").isEnabled, "More is disabled on an editable note")
        for tool in Self.tools {
            #expect(screen.exists("editor_tool_\(tool)"), "editor_tool_\(tool) is missing")
        }
    }

    // state:editor-status-truncated
    @Test func longStatusStaysOnScreenAtTheLargestTextSize() async throws {
        let screen = try HostedScreen(
            editorReview(EditorReviewFixture(access: .readOnly)).dynamicTypeSize(.accessibility5)
        )
        defer { screen.close() }

        let status = try await screen.element("editor_sync_status")

        screen.expectInside(status)
        #expect(screen.isHittable(try await screen.element("editor_back")), "Back is not reachable")
        #expect(screen.exists("editor_more"), "More is missing")
        #expect(screen.exists("editor_body"), "The body is missing at the largest text size")
    }

    // state:editor-status-readonly
    @Test func readOnlyNoteSaysSoAndDisablesEditing() async throws {
        let screen = try HostedScreen(editorReview(EditorReviewFixture(access: .readOnly)))
        defer { screen.close() }

        let status = try await screen.element("editor_sync_status")

        #expect(status.label.contains("Read-only"), "The status reads \"\(status.label)\"")
        #expect(!(try await screen.element("editor_title").isEnabled), "The read-only title is editable")
        #expect(!(try await screen.element("editor_body").isEnabled), "The read-only body is editable")
        try await screen.expectHistoryDisabled()
        for tool in Self.tools {
            #expect(!(try await screen.element("editor_tool_\(tool)").isEnabled), "editor_tool_\(tool) is enabled")
        }
        try await screen.expectTopBar()
    }

    // state:editor-status-unsupported
    @Test func unsupportedNoteKeepsItsContentAndDisablesEditing() async throws {
        let content = #"{"version":1,"blocks":[{"id":"block-1","type":"unknown"}]}"#
        let screen = try HostedScreen(editorReview(EditorReviewFixture(body: content, access: .unsupported)))
        defer { screen.close() }

        let status = try await screen.element("editor_sync_status")
        let body = try await screen.element("editor_body")

        #expect(status.label.contains("Editing unavailable"), "The status reads \"\(status.label)\"")
        #expect(!(try await screen.element("editor_title").isEnabled), "The unsupported title is editable")
        #expect(!body.isEnabled, "The unsupported body is editable")
        #expect(body.value == content, "The unsupported content changed")
        try await screen.expectHistoryDisabled()
        try await screen.expectTopBar()
    }

    // MARK: Format row and formatted text

    // state:editor-format-row-cursor
    @Test func formatOpensTheRowInPlaceOfTheTools() async throws {
        let screen = try HostedScreen(editorReview())
        defer { screen.close() }

        screen.activate(try await screen.element("editor_tool_format"))

        _ = try await screen.element("editor_format_collapse")
        for control in Self.formatControls {
            #expect(screen.exists("editor_format_\(control)"), "editor_format_\(control) is missing")
        }
        #expect(try await screen.disappears("editor_tool_add"), "The tools stayed beside the open row")
        #expect(screen.exists("editor_body"), "The body is missing while the row is open")
        try await screen.expectTopBar()
    }

    // state:editor-format-row-bold-cursor
    @Test func formatRowShowsBoldActiveAtACursorInTheBoldWord() async throws {
        let bold = try boldWord()
        let screen = try HostedScreen(editorReview(.formatted) {
            $0.selectionChanged(.caret(bold.start + 3))
            $0.openFormatRow()
        })
        defer { screen.close() }

        #expect(try await screen.element("editor_format_bold").value == "active", "Bold is not active")
        #expect(try await screen.element("editor_format_italic").value == "inactive", "Italic is active")
        try await screen.expectTopBar()
    }

    // state:editor-format-row-selection
    @Test func formatRowShowsBoldActiveForTheSelectedBoldWord() async throws {
        let bold = try boldWord()
        let screen = try HostedScreen(editorReview(.formatted) {
            $0.selectionChanged(TextSelection(start: bold.start, end: bold.end))
            $0.openFormatRow()
        })
        defer { screen.close() }

        #expect(try await screen.element("editor_format_bold").value == "active", "Bold is not active")
        screen.expectInside(try await screen.element("editor_format_collapse"))
        try await screen.expectTopBar()
    }

    // state:editor-format-row-disabled
    @Test func formatDoesNotOpenTheRowOnAReadOnlyNote() async throws {
        let screen = try HostedScreen(editorReview(EditorReviewFixture(access: .readOnly)))
        defer { screen.close() }
        let format = try await screen.element("editor_tool_format")

        screen.activate(format)

        #expect(!format.isEnabled, "Format is enabled on a read-only note")
        try await screen.expectHistoryDisabled()
        #expect(!screen.exists("editor_format_bold"), "The row opened on a read-only note")
        #expect(!(try await screen.element("editor_body").isEnabled), "The read-only body is editable")
        #expect(try await screen.element("editor_sync_status").label.contains("Read-only"), "Read-only is not shown")
    }

    // state:editor-formatted-body
    @Test func formattedNoteOpensBelowItsTitleWithNothingToUndo() async throws {
        let screen = try HostedScreen(editorReview(.formatted))
        defer { screen.close() }

        let title = try await screen.element("editor_title")
        let body = try await screen.element("editor_body")

        #expect(body.value?.hasPrefix("Discuss roadmap for the next release.") == true, "The body text differs")
        #expect(try await screen.element("editor_tool_format").isEnabled, "Format is disabled on the formatted note")
        #expect(!(try await screen.element("editor_tool_undo").isEnabled), "Undo is enabled before any edit")
        #expect(title.frame.minY < body.frame.minY, "The body is not below the title")
        try await screen.expectTopBar()
    }

    // state:editor-conflict-draft-formatted
    @Test func conflictDraftOffersCopyWithoutTheToolbar() async throws {
        let screen = try HostedScreen(editorReview(.conflictedFormatted()) { $0.viewDraft() })
        defer { screen.close() }

        _ = try await screen.element("editor_draft_body")

        #expect(screen.exists("editor_copy_draft"), "Copy is missing")
        #expect(try await screen.disappears("editor_tool_format"), "The conflict draft shows the toolbar")
        try await screen.expectTopBar()
    }
}

// MARK: Shared checks

private extension EditorReviewLayoutTests {
    /// The one bold run of the formatted review note.
    func boldWord() throws -> MarkSpan {
        try #require(EditorReviewFixture.formatted.bodyMarks.first { $0.marks == .bold })
    }

    func expectSkeleton(on screen: HostedScreen) async throws {
        let skeleton = try await screen.element("editor_loading_skeleton")
        screen.expectInside(skeleton)
        #expect(screen.exists("editor_more"), "More is missing from the top bar")
        #expect(try await screen.disappears("editor_title"), "The title shows before the note loads")
        #expect(try await screen.disappears("editor_body"), "The body shows before the note loads")
        try await screen.expectTopBar()
    }
}
