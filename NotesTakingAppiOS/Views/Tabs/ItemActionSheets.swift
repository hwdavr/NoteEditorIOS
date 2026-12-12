import SwiftUI

/// The item actions sheet and its rename and description step, shared by the Home and Folders tabs, in the same
/// edge-attached style as the add sheets.
struct ItemSheetContent: View {
    let sheet: ItemSheetUi
    let model: ItemActionsViewModel
    @FocusState private var fieldFocused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            switch sheet {
            case .actions(let target, let busy): actions(target, busy: busy)
            case .edit(let edit): editStep(edit)
            }
        }
        .padding(EdgeInsets(top: 26, leading: 16, bottom: 12, trailing: 16))
        // A tap outside the field closes the keyboard; the multi-line field has no key that does.
        .contentShape(Rectangle())
        .onTapGesture { fieldFocused = false }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier(isEditing ? "item_edit_sheet" : "item_actions_sheet")
    }

    private var isEditing: Bool {
        if case .edit = sheet { return true }
        return false
    }

    private func heading(title: Text, subtitle: Text, identifier: String) -> some View {
        VStack(spacing: 3) {
            title.font(.system(size: 17, weight: .semibold)).lineLimit(1).truncationMode(.tail)
                .frame(minHeight: 23)
            subtitle.font(.system(size: 12)).foregroundStyle(ThemeColors.textSecondary).lineLimit(1)
        }
        .frame(maxWidth: .infinity)
        .padding(.bottom, 17)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier(identifier)
    }

    private func name(of target: ItemTarget) -> Text {
        target.name.map { Text($0) }
            ?? Text(target.isFolder ? "folders_untitled_folder_label" : "folders_untitled_note_label")
    }

    // While a request runs every other row is dimmed and inactive; the pressed one shows its progress.
    private func actions(_ target: ItemTarget, busy: BusyAction?) -> some View {
        let idle = target.canChange && busy == nil
        return VStack(alignment: .leading, spacing: 0) {
            heading(
                title: name(of: target),
                subtitle: Text(
                    target.isFolder ? "folders_folder_options_subtitle_label" : "folders_note_options_subtitle_label"
                ),
                identifier: "item_actions_heading"
            )
            ItemActionRow(
                symbol: "star",
                title: target.isFavorite ? "item_remove_favorite_label" : "folders_sheet_favorite_label",
                identifier: "item_action_favorite",
                enabled: idle,
                progress: busy == .favorite,
                action: model.toggleFavorite
            )
            ItemActionRow(
                symbol: "folder",
                title: "folders_sheet_move_label",
                identifier: "item_action_move",
                enabled: idle,
                action: model.openMove
            )
            if target.isFolder {
                ItemActionRow(
                    symbol: "doc.text",
                    title: "folders_sheet_description_label",
                    identifier: "item_action_description",
                    enabled: idle,
                    action: model.startDescription
                )
            }
            ItemActionRow(
                symbol: "pencil",
                title: "folders_sheet_rename_label",
                identifier: "item_action_rename",
                enabled: idle,
                action: model.startRename
            )
            ItemActionRow(
                symbol: "archivebox",
                title: "folders_sheet_archive_label",
                identifier: "item_action_archive",
                enabled: idle,
                progress: busy == .archive,
                tint: ThemeColors.error,
                action: model.archive
            )
        }
    }

    private func editStep(_ edit: EditSheetState) -> some View {
        let rename = edit.field == .rename
        return VStack(alignment: .leading, spacing: 0) {
            heading(
                title: Text(rename ? "folders_sheet_rename_label" : "folders_sheet_description_label"),
                subtitle: name(of: edit.target),
                identifier: "item_edit_heading"
            )
            ItemEditField(
                text: edit.value,
                singleLine: rename,
                enabled: !edit.saving,
                identifier: rename ? "sheet_rename_field" : "sheet_description_field",
                focus: $fieldFocused,
                onChange: model.changeValue,
                onSubmit: model.save
            )
            if edit.failed {
                Text(rename ? "item_rename_error_label" : "item_description_error_label")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(ThemeColors.error)
                    .padding(.top, 8)
                    .padding(.leading, 4)
                    .accessibilityIdentifier("sheet_edit_error")
            }
            buttons(edit)
                .padding(.top, edit.failed ? 11 : 16)
        }
    }

    private func buttons(_ edit: EditSheetState) -> some View {
        HStack(spacing: 16) {
            SheetCancelButton(identifier: "sheet_cancel", disabled: edit.saving, action: model.dismiss)
            Button(action: model.save) {
                if edit.saving {
                    ProgressView().tint(.white).frame(maxWidth: .infinity, minHeight: 50)
                        .accessibilityLabel(Text("item_in_progress_label"))
                } else {
                    Text(edit.failed ? "folders_add_retry_label" : "item_save_label")
                        .fontWeight(.semibold)
                        .frame(maxWidth: .infinity, minHeight: 50)
                }
            }
            .buttonStyle(PrimaryFillButtonStyle(faded: !(edit.canSave || edit.saving)))
            .disabled(!edit.canSave)
            .accessibilityIdentifier("sheet_save")
        }
    }
}

/// One 52 pt action row. A busy row keeps its tint and shows the turning arc; a disabled row is dimmed.
private struct ItemActionRow: View {
    let symbol: String
    let title: LocalizedStringKey
    let identifier: String
    let enabled: Bool
    var progress = false
    var tint: Color = ThemeColors.textPrimary
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 14) {
                if progress {
                    ItemProgressArc(color: tint)
                        .frame(width: 18, height: 18)
                        .accessibilityIdentifier("item_action_progress")
                } else {
                    Image(systemName: symbol).font(.system(size: 17)).frame(width: 20)
                }
                Text(title)
            }
            .font(.system(size: 16))
            .foregroundStyle(tint)
            .frame(maxWidth: .infinity, minHeight: 52, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        // The busy row is locked without `.disabled`, so it is not dimmed.
        .disabled(!enabled && !progress)
        .allowsHitTesting(!progress)
        .accessibilityRespondsToUserInteraction(enabled)
        .accessibilityValue(progress ? Text("item_in_progress_label") : Text(verbatim: ""))
        .opacity(enabled || progress ? 1 : 0.5)
        .accessibilityIdentifier(identifier)
    }
}

/// The approved progress frame: a 270-degree arc, 1.5 pt round-capped stroke, turning while a request is in flight.
private struct ItemProgressArc: View {
    let color: Color
    @State private var turned = false

    var body: some View {
        Circle()
            .trim(from: 0, to: 0.75)
            .stroke(color, style: StrokeStyle(lineWidth: 1.5, lineCap: .round))
            .rotationEffect(.degrees(turned ? 360 : 0))
            .onAppear {
                withAnimation(.linear(duration: 0.9).repeatForever(autoreverses: false)) { turned = true }
            }
    }
}

/// The rename field (one line, 48 pt) or the description field (96 pt). It takes the keyboard when the step shows.
private struct ItemEditField: View {
    let text: String
    let singleLine: Bool
    let enabled: Bool
    let identifier: String
    let focus: FocusState<Bool>.Binding
    let onChange: (String) -> Void
    let onSubmit: () -> Void

    var body: some View {
        TextField("", text: Binding(get: { text }, set: onChange), axis: singleLine ? .horizontal : .vertical)
            .focused(focus)
            .submitLabel(singleLine ? .done : .return)
            .onSubmit(onSubmit)
            .disabled(!enabled)
            .font(.system(size: 16, weight: .medium))
            .padding(.horizontal, 16)
            .padding(.vertical, singleLine ? 0 : 14)
            .frame(height: singleLine ? 48 : 96, alignment: singleLine ? .center : .topLeading)
            .overlay(RoundedRectangle(cornerRadius: 14)
                .stroke(focus.wrappedValue ? AppColors.primary : AppColors.border))
            // The field's padding belongs to the field, not to the sheet's empty area.
            .contentShape(Rectangle())
            .onTapGesture { focus.wrappedValue = true }
            .onAppear { focus.wrappedValue = true }
            .accessibilityIdentifier(identifier)
    }
}

extension ItemSheetUi {
    /// The approved frames' sheet heights, which include the 34 pt home-indicator band the system draws.
    var designHeight: CGFloat {
        switch self {
        case .actions(let target, _): target.isFolder ? 390 : 338
        case .edit(let edit): (edit.field == .rename ? 244 : 292) + (edit.failed ? 20 : 0)
        }
    }
}

/// The filled primary button of the sheets. Only the fill fades when disabled, so the label stays white;
/// a custom style also avoids the system dimming that `.plain` adds.
struct PrimaryFillButtonStyle: ButtonStyle {
    let faded: Bool

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .foregroundStyle(.white)
            .background(AppColors.primary.opacity(faded ? 0.5 : 1), in: RoundedRectangle(cornerRadius: 14))
            .opacity(configuration.isPressed ? 0.8 : 1)
    }
}

/// Shared cancel control for the add and item-edit sheets.
struct SheetCancelButton: View {
    let identifier: String
    var disabled = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text("folders_cancel_label").fontWeight(.semibold).frame(maxWidth: .infinity, minHeight: 50)
        }
        .buttonStyle(.plain)
        .background(ThemeColors.sheetButton, in: RoundedRectangle(cornerRadius: 14))
        .foregroundStyle(AppColors.text)
        .disabled(disabled)
        .accessibilityIdentifier(identifier)
    }
}
