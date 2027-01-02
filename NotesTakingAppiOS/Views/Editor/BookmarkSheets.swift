import SwiftUI

/// The address sheet and the actions sheet of a bookmark.
struct BookmarkOverlays: View {
    let model: EditorViewModel

    var body: some View {
        if let session = model.addressSession { BookmarkAddressOverlay(model: model, session: session) }
        if case .actions(let id) = model.state.bookmarkPrompt, model.formatEnabled {
            BookmarkActionsOverlay(model: model, id: id)
        }
    }
}

/// The sheet that takes a web address, for a new bookmark or the one being edited. It ends just above the keyboard;
/// without one its buttons end at the bottom safe area.
private struct BookmarkAddressOverlay: View {
    let model: EditorViewModel
    let session: BookmarkSession
    @State private var contentHeight: CGFloat = 200
    @State private var keyboardShown = false
    @FocusState private var typing: Bool
    private let grabberSpace: CGFloat = 20

    var body: some View {
        GeometryReader { screen in
            let bottomSpace = FormulaSheetLayout.bottomSpace(
                keyboardShown: keyboardShown, safeArea: screen.safeAreaInsets.bottom
            )
            let available = screen.size.height + (keyboardShown ? 0 : screen.safeAreaInsets.bottom)
            BottomSheetOverlay(height: min(grabberSpace + contentHeight + bottomSpace, available),
                               scrim: ThemeColors.scrim, topCornerRadius: 16, fill: ThemeColors.surface,
                               onDismiss: model.cancelBookmark) {
                ScrollView {
                    content.onGeometryChange(for: CGFloat.self) { $0.size.height } action: { contentHeight = $0 }
                }
                .scrollBounceBehavior(.basedOnSize)
                .padding(.top, grabberSpace)
                .padding(.bottom, bottomSpace)
                .accessibilityElement(children: .contain)
                .accessibilityIdentifier("bookmark_address_sheet")
            }
        }
        .onKeyboardVisibilityChange { keyboardShown = $0 }
        // The keyboard leaves when a lookup starts, and its progress is said once.
        .onChange(of: session.isLookingUp) { _, lookingUp in
            guard lookingUp else { return }
            typing = false
            AccessibilityNotification.Announcement(String(localized: "bookmark_lookup_progress")).post()
        }
    }

    private var content: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(session.target == nil ? "bookmark_add_title" : "bookmark_edit_title")
                .font(.system(size: 18, weight: .semibold)).frame(maxWidth: .infinity).padding(.top, 6)
                .accessibilityAddTraits(.isHeader)
                .accessibilityIdentifier("bookmark_address_heading")
            // The visible label is read as the field's own name.
            Text("bookmark_address_label").font(.system(size: 14, weight: .semibold))
                .padding(.top, 15).padding(.bottom, 8).accessibilityHidden(true)
            field
            if session.showsError {
                Label("bookmark_address_invalid", systemImage: "exclamationmark.circle")
                    .font(.system(size: 13)).foregroundStyle(ThemeColors.error).padding(.top, 10)
                    .accessibilityElement(children: .combine)
                    .accessibilityIdentifier("bookmark_validation")
            }
            if session.isLookingUp { progress.padding(.top, 10) }
            buttons.padding(.top, 16)
        }
        .padding(.horizontal, 16)
    }

    private var progress: some View {
        HStack(spacing: 8) {
            StatusProgressView(diameter: 16, color: ThemeColors.textSecondary)
            Text("bookmark_lookup_progress").font(.system(size: 13)).foregroundStyle(ThemeColors.textSecondary)
        }
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("bookmark_preview_progress")
    }

    private var field: some View {
        TextField("bookmark_address_label", text: Binding(get: { session.draft }, set: model.setBookmarkDraft),
                  // Verbatim: a localized key holding an address would be drawn as a link.
                  prompt: Text(verbatim: String(localized: "bookmark_address_hint"))
                      .foregroundStyle(ThemeColors.textSecondary))
            .font(.system(size: 16))
            .keyboardType(.URL).textContentType(.URL)
            .textInputAutocapitalization(.never).autocorrectionDisabled()
            .submitLabel(.done).onSubmit(model.saveBookmark)
            .environment(\.layoutDirection, .leftToRight)
            .focused($typing)
            .disabled(session.isLookingUp)
            .foregroundStyle(session.isLookingUp ? ThemeColors.textSecondary : ThemeColors.textPrimary)
            .padding(.horizontal, 12)
            .frame(minHeight: 48)
            .background(session.isLookingUp ? ThemeColors.background : .clear, in: RoundedRectangle(cornerRadius: 12))
            .overlay(RoundedRectangle(cornerRadius: 12)
                .stroke(borderColor, lineWidth: 1))
            .accessibilityLabel(Text("bookmark_address_label"))
            .accessibilityHint(session.showsError ? Text("bookmark_address_invalid") : Text(verbatim: ""))
            .accessibilityIdentifier("bookmark_address")
    }

    private var borderColor: Color {
        if session.showsError { return ThemeColors.error }
        return typing ? ThemeColors.primary : AppColors.border
    }

    private var canSave: Bool { session.address != nil && !session.isLookingUp }

    private var buttons: some View {
        HStack(spacing: 16) {
            SheetCancelButton(identifier: "bookmark_cancel", action: model.cancelBookmark)
            Button(action: model.saveBookmark) {
                Text("bookmark_save_button").fontWeight(.semibold).frame(maxWidth: .infinity, minHeight: 50)
            }
            .buttonStyle(PrimaryFillButtonStyle(faded: !canSave))
            .disabled(!canSave)
            .accessibilityIdentifier("bookmark_save")
        }
    }
}

/// Edit and Delete for one bookmark.
private struct BookmarkActionsOverlay: View {
    let model: EditorViewModel
    let id: String

    var body: some View {
        if let range = model.state.body.bookmark(id: id), let details = range.bookmark {
            // The grabber and heading above the rows and the home-indicator band below them.
            BottomSheetOverlay(height: 84 + 56 * 2 + 34, scrim: ThemeColors.scrim,
                               fill: ThemeColors.surface, onDismiss: model.dismissBookmarkPrompt) {
                VStack(spacing: 0) {
                    ItemSheetHeading(
                        title: Text(verbatim: details.title.isEmpty ? model.state.body.codeText(range) : details.title),
                        subtitle: Text("bookmark_options_subtitle")
                    )
                    .accessibilityIdentifier("bookmark_actions_heading")
                    SheetOptionRow("pencil", "bookmark_edit_button", "bookmark_action_edit", height: 56) {
                        model.editBookmark(id)
                    }
                    SheetOptionRow("trash", "bookmark_delete_button", "bookmark_action_delete", tint: ThemeColors.error,
                                   height: 56) { model.requestDeleteBookmark(id) }
                }
                .padding(.horizontal, 16)
                .padding(.top, 26)
                .accessibilityElement(children: .contain)
                .accessibilityIdentifier("bookmark_actions_sheet")
            }
        }
    }
}
