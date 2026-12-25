import SwiftUI
import Testing
@testable import NotesTakingAppiOS

/// Structural checks, in process, for the editor's More sheet and the Move to picker it opens.
///
/// The Rename sheet opens the keyboard by itself, so EditorRenameStateStructureTests checks it in the running app.
@MainActor @Suite(.serialized)
struct EditorSheetLayoutTests {
    private static let actions = [
        "editor_more_favorite", "editor_more_move", "editor_more_rename", "editor_more_archive"
    ]
    private static let deferredRows = [
        "editor_more_share", "editor_more_add_comment", "editor_more_view_comments", "editor_more_export"
    ]

    // MARK: More

    // state:editor-more-favorite
    @Test func moreOffersToRemoveAFavorite() async throws {
        let screen = try HostedScreen(editorReview(EditorReviewFixture(isFavorite: true)) { $0.showMore(true) })
        defer { screen.close() }

        let favorite = try await screen.element("editor_more_favorite")

        #expect(favorite.label.contains("Remove from Favorites"), "The row reads \"\(favorite.label)\"")
        for row in Self.actions {
            #expect(try await screen.element(row).isEnabled, "\(row) is not enabled")
        }
        for row in Self.deferredRows {
            #expect(!(try await screen.element(row).isEnabled), "\(row) is enabled")
        }
    }

    // MARK: Move to

    // state:editor-move-ready
    @Test func moveListsTheFoldersWithTheCurrentOneDisabled() async throws {
        let screen = try HostedScreen(editorReview { $0.perform(.move) })
        defer { screen.close() }

        _ = try await screen.element("move_destination")
        let rows = screen.elements(named: "move_destination")

        #expect(rows.count >= 3, "The folder tree is incomplete")
        #expect(rows.contains { $0.isEnabled }, "No destination is selectable")
        #expect(rows.contains { !$0.isEnabled }, "The current location is not disabled")
        #expect(!(try await screen.element("move_confirm_button").isEnabled), "Move is enabled with nothing chosen")
        #expect(screen.exists("move_back_button"), "Back is missing from the picker")
    }

    // state:editor-move-loading
    @Test func moveShowsProgressUntilTheFoldersLoad() async throws {
        let screen = try HostedScreen(editorReview(EditorReviewFixture(folders: .loading)) { $0.perform(.move) })
        defer { screen.close() }

        _ = try await screen.element("move_loading")

        #expect(screen.showsText("Loading folders"), "The loading label is missing")
        #expect(!screen.exists("move_destination"), "Destinations show before the folders load")
        #expect(!(try await screen.element("move_confirm_button").isEnabled), "Move is enabled while loading")
    }

    // state:editor-move-empty
    @Test func moveWithoutFoldersListsOnlyTheCurrentLocation() async throws {
        let screen = try HostedScreen(
            editorReview(EditorReviewFixture(parentId: nil, folders: .empty)) { $0.perform(.move) }
        )
        defer { screen.close() }

        let myNotes = try await screen.element("move_destination")

        #expect(screen.elements(named: "move_destination").count == 1, "Only My Notes should be listed")
        #expect(myNotes.label.contains("My Notes"), "The only destination reads \"\(myNotes.label)\"")
        #expect(!myNotes.isEnabled, "The current location is selectable")
        #expect(!(try await screen.element("move_confirm_button").isEnabled), "Move is enabled with no destination")
    }

    // state:editor-move-error
    @Test func failedMoveOffersRetry() async throws {
        let screen = try HostedScreen(editorReview(EditorReviewFixture(changes: .failing)) {
            $0.perform(.move)
            while $0.items?.move?.loading == true { await Task.yield() }
            $0.items?.select("work")
            $0.items?.confirmMove()
        })
        defer { screen.close() }

        _ = try await screen.element("move_error")
        let confirm = try await screen.element("move_confirm_button")

        #expect(screen.showsText("move it"), "The move error message is missing")
        #expect(confirm.isEnabled, "Retry is disabled after a failed move")
        #expect(confirm.label == "Retry", "The button reads \"\(confirm.label)\" after a failed move")
    }
}
