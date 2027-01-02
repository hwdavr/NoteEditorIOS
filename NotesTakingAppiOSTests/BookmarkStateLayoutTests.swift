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

    /// TC-US-1-06. state:bookmark-card-readonly web-bookmarks#AC-010 note-editor#AC-029 note-editor#AC-163
    @Test func aReadOnlyCardStaysALinkAndOffersNoChange() async throws {
        let (screen, _) = try await screen(access: .readOnly)
        defer { screen.close() }

        let card = try await screen.element("bookmark_block")

        #expect(card.isEnabled && !screen.exists("bookmark_more"))
    }

    /// TC-US-1-06. state:bookmark-unavailable web-bookmarks#AC-024 note-editor#AC-028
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

    /// TC-US-1-06. state:bookmark-actions state:bookmark-delete-confirm web-bookmarks#AC-012
    @Test func theActionsLeadToEditAndToAConfirmedDelete() async throws {
        let (screen, model) = try await screen()
        defer { screen.close() }

        #expect(try await screen.element("bookmark_more").node.accessibilityActivate())
        let edit = try await screen.element("bookmark_action_edit")
        let delete = try await screen.element("bookmark_action_delete")
        #expect(edit.frame.height >= 56 && delete.frame.height >= 56)
        #expect(delete.node.accessibilityActivate())

        let keep = try await screen.element("bookmark_delete_cancel")
        _ = try await screen.element("bookmark_delete_confirm")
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
}
