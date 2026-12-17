import SwiftUI

/// The More sheet in the Home item-options style: the note name over eight 52 pt rows.
struct EditorMoreSheet: View {
    /// Nil while the note failed to load: the sheet then shows every row disabled, as no note is eligible.
    let model: EditorViewModel?

    private var busy: EditorViewModel.ManageAction? {
        guard let model, case .actions(_, let busy?) = model.items?.sheet else { return nil }
        return busy == .favorite ? .favorite : .archive
    }

    var body: some View {
        // Scrolls only when large text makes the rows taller than the sheet; otherwise a swipe down closes it.
        ViewThatFits(in: .vertical) {
            content
            ScrollView { content }
        }
    }

    private var noteTitle: String { model?.state.title ?? "" }

    private var content: some View {
        VStack(alignment: .leading, spacing: 0) {
            ItemSheetHeading(
                title: noteTitle.isEmpty ? Text("folders_untitled_note_label") : Text(noteTitle),
                subtitle: Text("editor_note_options")
            )
            actions
        }
        .padding(EdgeInsets(top: 26, leading: 16, bottom: 12, trailing: 16))
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("editor_more_sheet")
    }

    /// Share, the comment rows and Export stay deferred.
    @ViewBuilder private var actions: some View {
        row(model?.state.isFavorite == true ? "editor_remove_favorite" : "editor_favorite_label",
            symbol: "star", identifier: "editor_more_favorite", action: .favorite)
        deferred("editor_share_label", symbol: "point.3.connected.trianglepath.dotted", identifier: "editor_more_share")
        deferred("editor_add_comment", symbol: "plus.bubble", identifier: "editor_more_add_comment")
        deferred("editor_view_comments", symbol: "bubble.left.and.bubble.right",
                 identifier: "editor_more_view_comments")
        row("editor_move_label", symbol: "folder", identifier: "editor_more_move", action: .move)
        row("editor_rename_label", symbol: "pencil", identifier: "editor_more_rename", action: .rename)
        deferred("editor_export_label", symbol: "square.and.arrow.down", identifier: "editor_more_export")
        row("editor_archive_label", symbol: "archivebox", identifier: "editor_more_archive", action: .archive)
    }

    private func deferred(_ title: LocalizedStringKey, symbol: String, identifier: String) -> some View {
        row(title, symbol: symbol, identifier: identifier, action: nil)
    }

    private func row(
        _ title: LocalizedStringKey, symbol: String, identifier: String, action: EditorViewModel.ManageAction?
    ) -> some View {
        ItemActionRow(
            symbol: symbol,
            title: title,
            identifier: identifier,
            enabled: action != nil && model?.canManage == true,
            progress: action != nil && busy == action,
            tint: action == .archive ? ThemeColors.error : ThemeColors.textPrimary,
            editorStyle: true,
            action: { if let model, let action { model.perform(action) } }
        )
    }
}
