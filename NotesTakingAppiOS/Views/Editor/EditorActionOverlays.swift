import SwiftUI

/// The rename sheet, Move to picker and failure dialog of an editor More action, shared with Home.
struct EditorActionOverlays: View {
    let model: EditorViewModel

    var body: some View {
        if let items = model.items {
            ZStack {
                if let sheet = items.sheet, case .edit = sheet {
                    BottomSheetOverlay(height: sheet.designHeight, scrim: ThemeColors.scrim, onDismiss: items.dismiss) {
                        ItemSheetContent(sheet: sheet, model: items, savingLabel: "editor_saving_change_label")
                    }
                }
                if let move = items.move {
                    MoveScreen(move: move, model: items, editorStyle: true)
                        // The picker reserves the frame's status band itself.
                        .ignoresSafeArea()
                }
                if items.errorDialog {
                    EditorDialog(
                        title: title, message: "item_action_failed_message_label",
                        identifier: "item_action_failed_dialog",
                        actions: [.init("item_action_failed_ok_label", "item_action_failed_ok", items.dismissError)]
                    )
                }
            }
            // A failed Favorite or Archive closes More so its dialog is visible.
            .onChange(of: items.errorDialog) { _, failed in if failed { model.showMore(false) } }
        }
    }

    private var title: LocalizedStringKey {
        model.pendingAction == .archive ? "editor_archive_error_title" : "editor_favorite_error_title"
    }
}
