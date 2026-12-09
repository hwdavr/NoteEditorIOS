import SwiftUI

/// The bottom sheets over the Folders tab, in the approved edge-attached iOS style: a centred heading, 52 pt rows,
/// and 50 pt buttons on the `background` fill.
struct FoldersSheetContent: View {
    let sheet: FoldersSheetUi
    let onChooseKind: (Bool) -> Void
    let onNameChange: (String) -> Void
    let onCreate: () -> Void
    let onDismiss: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            switch sheet {
            case .add(_, let parentName): add(parentName)
            case .name(let name): nameStep(name)
            case .actions(_, let isFolder, let name): actions(isFolder: isFolder, name: name)
            }
        }
        .padding(EdgeInsets(top: 26, leading: 16, bottom: 12, trailing: 16))
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier(sheetIdentifier)
    }

    private var sheetIdentifier: String {
        switch sheet {
        case .add: "folders_add_sheet"
        case .name: "folders_add_name_sheet"
        case .actions: "folders_actions_sheet"
        }
    }

    private func heading(title: Text, subtitle: LocalizedStringKey, identifier: String) -> some View {
        VStack(spacing: 3) {
            title.font(.system(size: 17, weight: .semibold)).lineLimit(1).truncationMode(.tail)
                .frame(minHeight: 23)
            Text(subtitle).font(.system(size: 12)).foregroundStyle(ThemeColors.textSecondary)
        }
        .frame(maxWidth: .infinity)
        .padding(.bottom, 17)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier(identifier)
    }

    private func parentTitle(_ parentName: String?) -> Text {
        parentName.map { Text($0) } ?? Text("folders_my_notes_heading")
    }

    private var parentName: String? {
        switch sheet {
        case .add(_, let name): name
        case .name(let step): step.parentName
        case .actions(_, _, let name): name
        }
    }

    private var inParent: LocalizedStringKey {
        let parent = parentName ?? String(localized: "folders_my_notes_heading")
        return "folders_add_in_parent_label \(parent)"
    }

    private func add(_ parentName: String?) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            heading(
                title: parentTitle(parentName),
                subtitle: "folders_add_sheet_subtitle_label",
                identifier: "folders_add_heading"
            )
            optionRow("folder", "folders_new_folder_option_label", "folders_add_new_folder") { onChooseKind(true) }
            optionRow("doc.text", "folders_new_note_option_label", "folders_add_new_note") { onChooseKind(false) }
        }
    }

    private func nameStep(_ sheet: FoldersSheetUi.NameSheet) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            heading(
                title: Text(sheet.isFolder ? "folders_new_folder_title_label" : "folders_new_note_title_label"),
                subtitle: inParent,
                identifier: "folders_add_name_heading"
            )
            NameField(text: sheet.name, enabled: !sheet.creating, onChange: onNameChange, onSubmit: onCreate)
            if sheet.failed {
                Text("folders_add_create_error_label")
                    .font(.system(size: 12))
                    .foregroundStyle(ThemeColors.error)
                    .fontWeight(.semibold)
                    .padding(.top, 8)
                    .padding(.leading, 4)
                    .accessibilityIdentifier("folders_add_error")
            }
            HStack(spacing: 16) {
                Button(action: onDismiss) {
                    Text("folders_cancel_label").fontWeight(.semibold).frame(maxWidth: .infinity, minHeight: 50)
                }
                .buttonStyle(.plain)
                .background(ThemeColors.sheetButton, in: RoundedRectangle(cornerRadius: 14))
                .foregroundStyle(AppColors.text)
                .accessibilityIdentifier("folders_add_cancel")
                Button(action: onCreate) {
                    if sheet.creating {
                        ProgressView().tint(.white).frame(maxWidth: .infinity, minHeight: 50)
                    } else {
                        Text(sheet.failed ? "folders_add_retry_label" : "folders_create_label")
                            .fontWeight(.semibold)
                            .frame(maxWidth: .infinity, minHeight: 50)
                    }
                }
                .buttonStyle(.plain)
                .foregroundStyle(.white)
                .background(AppColors.primary, in: RoundedRectangle(cornerRadius: 14))
                .opacity(sheet.canCreate ? 1 : 0.4)
                .disabled(!sheet.canCreate)
                .accessibilityIdentifier("folders_add_create")
            }
            .padding(.top, sheet.failed ? 11 : 16)
        }
    }

    // The actions are not available yet: shown, disabled, and never acting.
    private func actions(isFolder: Bool, name: String?) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            heading(
                title: name.map { Text($0) }
                    ?? Text(isFolder ? "folders_untitled_folder_label" : "folders_untitled_note_label"),
                subtitle: isFolder ? "folders_folder_options_subtitle_label" : "folders_note_options_subtitle_label",
                identifier: "folders_actions_heading"
            )
            optionRow("star", "folders_sheet_favorite_label", "folders_action_favorite", enabled: false) {}
            optionRow("folder", "folders_sheet_move_label", "folders_action_move", enabled: false) {}
            if isFolder {
                optionRow(
                    "doc.text", "folders_sheet_description_label", "folders_action_description", enabled: false
                ) {}
            }
            optionRow("pencil", "folders_sheet_rename_label", "folders_action_rename", enabled: false) {}
            optionRow(
                "archivebox", "folders_sheet_archive_label", "folders_action_archive", enabled: false,
                tint: ThemeColors.error
            ) {}
        }
    }

    private func optionRow(
        _ symbol: String,
        _ title: LocalizedStringKey,
        _ identifier: String,
        enabled: Bool = true,
        tint: Color = ThemeColors.textPrimary,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack(spacing: 14) {
                Image(systemName: symbol).font(.system(size: 17)).frame(width: 20)
                Text(title)
            }
                .font(.system(size: 16))
                .foregroundStyle(tint)
                .frame(maxWidth: .infinity, minHeight: 52, alignment: .leading)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .opacity(enabled ? 1 : 0.5)
        .disabled(!enabled)
        .accessibilityIdentifier(identifier)
    }
}

/// The name field. It takes the keyboard as soon as the sheet shows, and Return creates.
private struct NameField: View {
    let text: String
    let enabled: Bool
    let onChange: (String) -> Void
    let onSubmit: () -> Void
    @FocusState private var focused: Bool

    var body: some View {
        TextField("folders_add_name_placeholder", text: Binding(get: { text }, set: onChange))
            .focused($focused)
            .submitLabel(.done)
            .onSubmit(onSubmit)
            .disabled(!enabled)
            .font(.system(size: 16, weight: .medium))
            .padding(.horizontal, 16)
            .frame(height: 48)
            .overlay(RoundedRectangle(cornerRadius: 14).stroke(focused ? AppColors.primary : AppColors.border))
            .onAppear { focused = true }
            .accessibilityIdentifier("folders_add_name_field")
    }
}

/// A bottom sheet attached to the screen edges, as the design draws it: the system sheet floats as an inset card
/// on iOS 26. Dismisses on a tap outside, on a downward drag, and when its content goes away.
struct BottomSheetOverlay<Content: View>: View {
    let height: CGFloat
    let onDismiss: () -> Void
    @ViewBuilder let content: Content
    @State private var drag: CGFloat = 0

    var body: some View {
        ZStack(alignment: .bottom) {
            Color.black.opacity(0.4)
                .ignoresSafeArea()
                .onTapGesture(perform: onDismiss)
                .accessibilityHidden(true)
            ZStack(alignment: .top) {
                content.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                Capsule()
                    .fill(ThemeColors.sheetGrabber)
                    .frame(width: 36, height: 5)
                    .padding(.top, 8)
                    .accessibilityHidden(true)
            }
            .frame(height: height)
            .background(
                UnevenRoundedRectangle(topLeadingRadius: 28, topTrailingRadius: 28).fill(ThemeColors.background)
            )
            .offset(y: max(drag, 0))
            .gesture(
                DragGesture()
                    .onChanged { drag = $0.translation.height }
                    .onEnded { value in
                        if value.translation.height > 80 { onDismiss() }
                        drag = 0
                    }
            )
        }
        .ignoresSafeArea(.container, edges: .all)
        .transition(.opacity)
        .accessibilityAddTraits(.isModal)
    }
}

extension FoldersSheetUi {
    /// The approved frames' sheet heights, which include the 34 pt home-indicator band the system draws.
    var designHeight: CGFloat {
        switch self {
        case .add: 234
        case .name(let step): step.failed ? 264 : 244
        case .actions(_, let isFolder, _): isFolder ? 390 : 338
        }
    }
}
