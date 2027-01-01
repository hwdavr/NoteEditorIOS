import SwiftUI
import Testing
@testable import NotesTakingAppiOS

/// Structural checks, in process, for the diagram states that need no keyboard (UI_contract.md of mermaid-diagrams).
@MainActor @Suite(.serialized)
struct EditorMermaidLayoutTests {
    // state:mermaid-panel
    @Test func showPanel() async throws {
        try await expect("mermaid-panel", shows: ["editor_block_mermaid"])
    }

    // state:mermaid-source-empty
    @Test func showSourceEmpty() async throws {
        try await expect("mermaid-source-empty", shows: [
            "mermaid_source", "mermaid_edit_code", "mermaid_view_chart", "mermaid_more",
            "mermaid_template_flowchart"
        ])
    }

    // state:mermaid-source-ready
    @Test func showSourceReady() async throws {
        try await expect("mermaid-source-ready", shows: [
            "mermaid_source", "mermaid_edit_code", "mermaid_view_chart", "mermaid_more",
            "mermaid_template_state"
        ])
    }

    // state:mermaid-template-confirm
    @Test func showTemplateConfirm() async throws {
        try await expect("mermaid-template-confirm", shows: ["mermaid_template_cancel", "mermaid_template_replace"])
    }

    // state:mermaid-chart
    @Test func showChart() async throws {
        try await expect("mermaid-chart", shows: ["mermaid_chart_canvas", "mermaid_fullscreen", "mermaid_more"])
    }

    // state:mermaid-error
    @Test func showError() async throws {
        try await expect("mermaid-error", shows: ["mermaid_chart_status", "mermaid_edit_code"])
    }

    // state:mermaid-unsupported
    @Test func showUnsupported() async throws {
        try await expect("mermaid-unsupported", shows: ["mermaid_chart_status", "mermaid_edit_code"])
    }

    // state:mermaid-empty-chart
    @Test func showEmptyChart() async throws {
        try await expect("mermaid-empty-chart", shows: ["mermaid_chart_status", "mermaid_edit_code"])
    }

    // state:mermaid-options
    @Test func showOptions() async throws {
        try await expect("mermaid-options", shows: ["mermaid_option_copy", "mermaid_option_delete"])
    }

    // state:mermaid-options-empty
    @Test func showOptionsEmpty() async throws {
        try await expect("mermaid-options-empty", shows: ["mermaid_option_copy", "mermaid_option_delete"])
    }

    // state:mermaid-readonly
    @Test func showReadonly() async throws {
        try await expect("mermaid-readonly", shows: ["mermaid_chart_canvas", "mermaid_fullscreen"])
    }

    // state:mermaid-viewer
    @Test func showViewer() async throws {
        try await expect("mermaid-viewer", shows: [
            "mermaid_viewer_back", "mermaid_viewer_canvas", "mermaid_zoom_out", "mermaid_zoom_in",
            "mermaid_fit", "mermaid_copy_source", "mermaid_share_svg"
        ])
    }

    // state:mermaid-share-error
    @Test func showShareError() async throws {
        try await expect("mermaid-share-error", shows: ["mermaid_share_error_dismiss"])
    }

    // state:mermaid-document-unsupported
    @Test func showDocumentUnsupported() async throws {
        try await expect("mermaid-document-unsupported", shows: ["editor_title"])
    }

    // state:mermaid-conflict-draft
    @Test func showConflictDraft() async throws {
        try await expect("mermaid-conflict-draft", shows: ["mermaid_draft_source", "mermaid_draft_copy"])
    }

    /// Every control the state offers is there and lies inside the screen's width.
    private func expect(_ state: String, shows identifiers: [String]) async throws {
        let view = try #require(editorMermaidReviewState(state), "No preview for \(state)")
        let screen = try HostedScreen(view)
        defer { screen.close() }
        for identifier in identifiers {
            let element = try await screen.element(identifier)
            #expect(element.frame.width > 0, "\(identifier) is not drawn")
            #expect(element.frame.minX >= 0 && element.frame.maxX <= screen.bounds.maxX, "\(identifier) is cut off")
        }
    }
}
