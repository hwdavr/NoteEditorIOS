import SwiftUI
import Testing
@testable import NotesTakingAppiOS

/// The bookmark states of the shipped editor, drawn in process and read through their accessibility elements.
@MainActor @Suite(.serialized)
struct BookmarkStateLayoutTests {
    private static let card = #"{"id":"b1","type":"web_bookmark","url":"https://example.com/guide","#
        + #""description":"A short guide","children":[{"text":"Guide"}],"checked":false}"#

    private func screen(
        _ block: String = card, access: EditorInitialNote.Access = .editable
    ) async throws -> (HostedScreen, EditorViewModel) {
        let content = #"{"version":1,"blocks":[{"id":"p1","type":"paragraph","children":[{"text":"Before"}],"#
            + #""checked":false},\#(block)]}"#
        let shown = try #require(NoteDocument(content: content) ?? NoteDocument(protecting: content)).styledText
        let note = EditorInitialNote(
            id: "bookmark-states", title: "Plan", body: shown.text, access: access, isNew: false, isFavorite: false,
            version: 1, content: content, bodyCodes: shown.codes
        )
        let model = EditorViewModel(
            note: note,
            drafts: EditorDraftUseCase(repository: NECovDraftRepository(),
                                       identity: SessionIdentity(subject: "fixture|states", generation: UUID())),
            formulaService: NativeFormulaService(), highlighter: FakeCodeHighlighter(), diagrams: .fake(), onBack: {}
        )
        let screen = try HostedScreen(NavigationStack { EditorScreen(model: model) })
        _ = try await screen.element("editor_title")
        return (screen, model)
    }

    /// TC-US-1-06. state:bookmark-card-saved web-bookmarks#AC-010 web-bookmarks#AC-019
    @Test func aCardShowsTitleDescriptionAndAddressWithItsActionsBeside() async throws {
        let (screen, _) = try await screen()
        defer { screen.close() }

        let card = try await screen.element("bookmark_block")
        let more = try await screen.element("bookmark_more")

        #expect(card.label.contains("Guide"))
        #expect(card.value?.contains("A short guide") == true)
        #expect(card.value?.contains("https://example.com/guide") == true)
        #expect(card.node.accessibilityTraits.contains(.link))
        #expect(abs(more.frame.width - 48) <= 1 && abs(more.frame.height - 48) <= 1)
        #expect(card.frame.maxX <= more.frame.minX + 1)
        screen.expectInside(more)
    }

    /// TC-US-1-06. state:bookmark-readonly web-bookmarks#AC-010 note-editor#AC-029 note-editor#AC-163
    @Test func aReadOnlyCardStaysALinkAndOffersNoChange() async throws {
        let (screen, _) = try await screen(access: .readOnly)
        defer { screen.close() }

        let card = try await screen.element("bookmark_block")

        #expect(card.isEnabled && !screen.exists("bookmark_more"))
    }

    /// TC-US-1-06. state:bookmark-unsupported web-bookmarks#AC-024 note-editor#AC-028
    @Test func aBookmarkThatCannotBeKeptIsAPlaceholder() async throws {
        let (screen, _) = try await screen(
            #"{"id":"b1","type":"web_bookmark","children":[{"text":"x"}],"checked":false}"#, access: .unsupported
        )
        defer { screen.close() }

        let placeholder = try await screen.element("bookmark_unavailable")

        #expect(placeholder.label.contains("Bookmark unavailable"))
        #expect(!screen.exists("bookmark_block") && !screen.exists("bookmark_more"))
        #expect(try await screen.element("editor_body").value == "Before")
    }

    /// TC-US-1-06. state:bookmark-address-ready web-bookmarks#AC-002 web-bookmarks#AC-018 note-editor#AC-188
    @Test func theAddressSheetEnablesSaveOnlyForAValidAddress() async throws {
        let (screen, model) = try await screen()
        defer { screen.close() }
        model.addBookmark()
        _ = try await screen.element("bookmark_address")
        var save = try await screen.element("bookmark_save")
        #expect(!save.isEnabled && !screen.exists("bookmark_validation"))

        model.setBookmarkDraft("ftp://nope")
        _ = try await screen.element("bookmark_validation")
        save = try await screen.element("bookmark_save")
        #expect(!save.isEnabled)

        model.setBookmarkDraft("https://example.com")
        #expect(try await screen.disappears("bookmark_validation"))
        save = try await screen.element("bookmark_save")
        #expect(save.isEnabled)
        let cancel = try await screen.element("bookmark_cancel")
        screen.expectPairedActions(cancel, save)
        #expect(cancel.node.accessibilityActivate())
        #expect(try await screen.disappears("bookmark_address"))
        #expect(model.state.bookmarkSession == nil)
    }

    /// TC-US-1-06. state:bookmark-actions web-bookmarks#AC-012
    @Test func theActionsLeadToEditAndDelete() async throws {
        let (screen, _) = try await screen()
        defer { screen.close() }

        #expect(try await screen.element("bookmark_more").node.accessibilityActivate())
        let edit = try await screen.element("bookmark_action_edit")
        let delete = try await screen.element("bookmark_action_delete")
        #expect(edit.frame.height >= 56 && delete.frame.height >= 56)
        #expect(delete.node.accessibilityActivate())
        _ = try await screen.element("bookmark_delete_confirm")
    }

    /// TC-US-1-06. state:bookmark-delete web-bookmarks#AC-012
    @Test func deleteIsConfirmedAndCancelKeepsTheBookmark() async throws {
        let (screen, model) = try await screen()
        defer { screen.close() }
        model.requestDeleteBookmark("b1")

        let keep = try await screen.element("bookmark_delete_cancel")
        let confirm = try await screen.element("bookmark_delete_confirm")
        let message = try #require(screen.frame(showing: "will be removed from the note"))
        #expect(abs(confirm.frame.minY - message.maxY - 16) <= 2, "The actions are not 16 below the message")
        #expect(keep.node.accessibilityActivate())
        #expect(try await screen.disappears("bookmark_delete_cancel"))
        #expect(model.state.body.codes.count == 1)

        model.requestDeleteBookmark("b1")
        #expect(try await screen.element("bookmark_delete_confirm").node.accessibilityActivate())
        #expect(try await screen.disappears("bookmark_block"))
    }

    /// TC-US-1-06. state:bookmark-browser-error web-bookmarks#AC-011
    @Test func aBrowserFailureIsSaidAndDismissed() async throws {
        let (screen, model) = try await screen()
        defer { screen.close() }
        model.bookmarkOpenFailed()

        let dismiss = try await screen.element("bookmark_browser_error_ok")

        #expect(screen.showsText("The address couldn’t be opened in a browser."))
        #expect(dismiss.node.accessibilityActivate())
        #expect(try await screen.disappears("bookmark_browser_error_ok"))
    }

    /// The state as its review preview draws it, which is the screen the app shows.
    private func review(_ state: String) throws -> HostedScreen {
        try HostedScreen(try #require(editorBookmarkReviewState(state), "No preview draws \(state)"))
    }

    /// Where the frame of mockup_<state>.layout.json draws a control, within 4 pt and 5 % of its size.
    private func expect(
        _ element: HostedScreen.Element, _ left: CGFloat, _ top: CGFloat, _ width: CGFloat, _ height: CGFloat
    ) {
        let frame = element.frame
        #expect(abs(frame.minX - left) <= 4 && abs(frame.minY - top) <= 4, "\(element.identifier) is at \(frame.origin)")
        #expect(abs(frame.width - width) <= max(4, width * 0.05) && abs(frame.height - height) <= max(4, height * 0.05),
                "\(element.identifier) is \(frame.size)")
    }

    /// TC-US-2-10. state:bookmark-panel web-bookmarks#AC-001 note-editor#AC-160
    @Test func thePanelOffersWebBookmarkInItsAdvancedGroup() async throws {
        let screen = try review("bookmark-panel")
        defer { screen.close() }

        let panel = try await screen.element("basic_blocks_panel")
        let tile = try await screen.element("editor_block_web_bookmark")

        #expect(tile.isEnabled && tile.frame.height >= 48)
        #expect(tile.frame.minX >= panel.frame.minX && tile.frame.maxX <= panel.frame.maxX)
    }

    /// TC-US-2-10. state:bookmark-preview web-bookmarks#AC-031
    @Test func theWaitingSheetShowsProgressBelowTheFieldAndOnlyCancel() async throws {
        let screen = try review("bookmark-preview")
        defer { screen.close() }

        let progress = try await screen.element("bookmark_preview_progress")
        let field = try await screen.element("bookmark_address")
        let cancel = try await screen.element("bookmark_cancel")
        let save = try await screen.element("bookmark_save")

        #expect(!save.isEnabled && cancel.isEnabled && !field.isEnabled)
        #expect(field.frame.maxY <= progress.frame.minY && progress.frame.maxY <= cancel.frame.minY)
        expect(cancel, 16, 760, 171, 50)
        expect(save, 203, 760, 171, 50)
    }

    /// TC-US-2-10. state:bookmark-save-error web-bookmarks#AC-022
    @Test func aFailedSaveOffersRetryAndKeepsTheBookmark() async throws {
        let screen = try review("bookmark-save-error")
        defer { screen.close() }

        let retry = try await screen.element("editor_retry")

        #expect(retry.isEnabled)
        #expect(screen.showsText("Your draft is kept."))
        screen.expectInside(retry)
        #expect(screen.exists("bookmark_block"))
    }

    /// TC-US-2-10. state:bookmark-conflict web-bookmarks#AC-023
    @Test func theKeptDraftShowsItsBookmarkAboveTheRecoveryActions() async throws {
        let screen = try review("bookmark-conflict")
        defer { screen.close() }

        let copy = try await screen.element("editor_copy_draft")
        let latest = try await screen.element("editor_view_latest")
        let card = try await screen.element("bookmark_block")

        #expect(card.frame.maxY <= copy.frame.minY)
        screen.expectPairedActions(copy, latest)
    }
}
