import SwiftUI

/// The full-screen Move to picker: My Notes and the owned folders as an indented tree. The current location and the
/// item's own subtree cannot be chosen; Move is enabled once a destination is selected.
struct MoveScreen: View {
    let move: MoveUi
    let model: ItemActionsViewModel

    var body: some View {
        VStack(spacing: 0) {
            header
            Group {
                if move.loading {
                    loading
                } else if move.loadFailed {
                    loadFailed
                } else {
                    destinations
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .padding(.top, 27)
            footer
        }
        .padding(.top, DesignChrome.statusBarHeight)
        .background(ThemeColors.background)
        .foregroundStyle(AppColors.text)
        .accessibilityElement(children: .contain)
        .accessibilityAddTraits(.isModal)
        .accessibilityIdentifier("move_screen")
    }

    private var header: some View {
        HStack(spacing: 4) {
            Button(action: model.closeMove) {
                Image(systemName: "chevron.left").frame(width: 44, height: 44).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(move.moving)
            .accessibilityLabel(Text("folders_collection_back_button_label"))
            .accessibilityIdentifier("move_back_button")
            VStack(alignment: .leading, spacing: 2) {
                Text("item_move_title_label").font(.system(size: 18, weight: .semibold))
                    .accessibilityAddTraits(.isHeader)
                targetName.font(.system(size: 13)).foregroundStyle(ThemeColors.textSecondary).lineLimit(1)
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
    }

    private var targetName: Text {
        move.target.name.map { Text($0) }
            ?? Text(move.target.isFolder ? "folders_untitled_folder_label" : "folders_untitled_note_label")
    }

    private var loading: some View {
        VStack(spacing: 10) {
            ProgressView().tint(AppColors.primary)
            Text("item_move_loading_label").font(.system(size: 13)).foregroundStyle(ThemeColors.textSecondary)
        }
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("move_loading")
    }

    private var loadFailed: some View {
        VStack(spacing: 10) {
            Text("item_move_load_error_label").font(.system(size: 13)).foregroundStyle(ThemeColors.error)
                .accessibilityIdentifier("move_load_failed")
            Button(action: model.retryDestinations) {
                Text("folders_add_retry_label").foregroundStyle(.white).padding(.horizontal, 24).frame(height: 44)
                    .background(AppColors.primary, in: RoundedRectangle(cornerRadius: 14))
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("move_load_retry")
        }
    }

    private var destinations: some View {
        ScrollView {
            VStack(spacing: 0) {
                ForEach(move.destinations) { row($0) }
            }
            .padding(.horizontal, 16)
        }
    }

    private func row(_ destination: DestinationUi) -> some View {
        let selected = move.hasSelection && move.selectedParentId == destination.parentId
        return Button { model.select(destination.parentId) } label: {
            HStack(spacing: 12) {
                // The approved frame marks every folder row with a chevron; the tree is always fully shown.
                if !destination.root {
                    Image(systemName: "chevron.right").font(.system(size: 12))
                        .foregroundStyle(ThemeColors.textSecondary).frame(width: 17)
                        .accessibilityHidden(true)
                }
                Image(systemName: "folder").foregroundStyle(AppColors.primary).frame(width: 20)
                rowName(destination).font(.system(size: 15)).lineLimit(1)
                Spacer(minLength: 0)
                if destination.current {
                    Text("item_move_current_label").font(.system(size: 12))
                        .foregroundStyle(ThemeColors.textSecondary)
                } else if selected {
                    Image(systemName: "checkmark").foregroundStyle(AppColors.primary)
                }
            }
            .padding(.leading, 4 + 26 * CGFloat(destination.depth))
            .padding(.trailing, 12)
            .frame(maxWidth: .infinity, minHeight: 48, alignment: .leading)
            .background(selected ? ThemeColors.selectedRow : .clear, in: RoundedRectangle(cornerRadius: 10))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .opacity(destination.current ? 0.45 : 1)
        .disabled(destination.current || move.moving)
        .accessibilityAddTraits(selected ? .isSelected : [])
        .accessibilityIdentifier("move_destination")
    }

    private func rowName(_ destination: DestinationUi) -> Text {
        if destination.root { return Text("folders_my_notes_heading") }
        return destination.name.map { Text($0) } ?? Text("folders_untitled_folder_label")
    }

    private var footer: some View {
        VStack(alignment: .leading, spacing: 8) {
            if move.failed {
                Text("item_move_error_label").font(.system(size: 12)).foregroundStyle(ThemeColors.error)
                    .padding(.leading, 4)
                    .accessibilityIdentifier("move_error")
            }
            Button(action: model.confirmMove) {
                Group {
                    if move.moving {
                        ProgressView().tint(.white).accessibilityLabel(Text("item_in_progress_label"))
                    } else {
                        Text(move.failed ? "folders_add_retry_label" : "item_move_label").fontWeight(.semibold)
                    }
                }
                .frame(maxWidth: .infinity, minHeight: 50)
            }
            .buttonStyle(PrimaryFillButtonStyle(faded: !(move.canMove || move.moving)))
            .disabled(!move.canMove)
            .accessibilityIdentifier("move_confirm_button")
        }
        .padding(.horizontal, 16)
        .padding(.bottom, 24)
    }
}

/// Shown over the tab when a favorite or archive request fails; the item is unchanged and OK returns to the tab.
struct ItemFailedDialog: View {
    let onDismiss: () -> Void

    var body: some View {
        ZStack {
            Color.black.opacity(0.4)
                .ignoresSafeArea()
            VStack(alignment: .leading, spacing: 16) {
                Text("item_action_failed_title_label")
                    .font(.system(size: 20, weight: .semibold))
                    .foregroundStyle(ThemeColors.textPrimary)
                    .accessibilityAddTraits(.isHeader)
                Text("item_action_failed_message_label")
                    .font(.system(size: 14))
                    .foregroundStyle(ThemeColors.textSecondary)
                HStack {
                    Spacer(minLength: 0)
                    Button(action: onDismiss) {
                        Text("item_action_failed_ok_label")
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundStyle(ThemeColors.textPrimary)
                            .padding(.horizontal, 24)
                            .frame(height: 40)
                            .background(AppColors.gray, in: RoundedRectangle(cornerRadius: 14))
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("item_action_failed_ok")
                }
            }
            .padding(24)
            .frame(maxWidth: 330, alignment: .leading)
            .background(ThemeColors.surface, in: RoundedRectangle(cornerRadius: 16))
            .accessibilityElement(children: .contain)
            .accessibilityAddTraits(.isModal)
            .accessibilityIdentifier("item_action_failed_dialog")
        }
    }
}
