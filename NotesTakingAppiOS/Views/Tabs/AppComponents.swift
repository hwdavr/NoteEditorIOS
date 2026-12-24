import SwiftUI

// Cards take the design's padding and item spacing; the Settings and Home frames set them explicitly.
struct AppCard<Content: View>: View {
    let color: Color
    var spacing: CGFloat = 6
    var insets: EdgeInsets = EdgeInsets(top: 14, leading: 14, bottom: 14, trailing: 14)
    @ViewBuilder var content: Content
    var body: some View {
        VStack(alignment: .leading, spacing: spacing) { content }
            .padding(insets)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(color, in: RoundedRectangle(cornerRadius: 18))
    }
}

/// An editable search field's binding, focus and stable identifiers.
struct SearchInput {
    let text: Binding<String>
    let focus: FocusState<Bool>.Binding
    let fieldIdentifier: String
    let clearIdentifier: String
}

/// The search field of a tab with the account avatar. The field grows with the text scale.
struct AppSearch: View {
    var avatarSize: CGFloat = 38
    var minFieldHeight: CGFloat = 40
    let input: SearchInput

    var body: some View {
        HStack(spacing: 8) {
            SearchField(input: input, minHeight: minFieldHeight)
            Image(systemName: "person")
                .foregroundStyle(ThemeColors.textPrimary)
                .frame(width: avatarSize, height: avatarSize)
                .background(AppColors.avatar, in: RoundedRectangle(cornerRadius: 10))
                .accessibilityHidden(true)
        }
    }
}

/// The search key only closes the keyboard: results already follow every edit.
struct SearchField: View {
    let input: SearchInput
    let minHeight: CGFloat
    var placeholder: LocalizedStringKey = "search_notes_field_placeholder"
    @ScaledMetric private var textSize: CGFloat = 14

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 14))
                .foregroundStyle(AppColors.searchIcon)
                .frame(width: 16, height: 16)
                .accessibilityHidden(true)
            TextField(
                text: input.text,
                prompt: Text(placeholder).foregroundStyle(ThemeColors.textSecondary)
            ) {
                Text(placeholder)
            }
            .font(.system(size: textSize))
            .foregroundStyle(ThemeColors.textPrimary)
            .tint(ThemeColors.primary)
            .submitLabel(.search)
            .focused(input.focus)
            .onSubmit { input.focus.wrappedValue = false }
            .padding(.vertical, 10)
            .accessibilityLabel(Text(placeholder))
            .accessibilityIdentifier(input.fieldIdentifier)
            if !input.text.wrappedValue.isEmpty { clearButton }
        }
        .padding(.horizontal, 12)
        .frame(minHeight: minHeight)
        .background {
            RoundedRectangle(cornerRadius: 8)
                .fill(AppColors.search)
                .onTapGesture { input.focus.wrappedValue = true }
                .accessibilityHidden(true)
        }
    }

    /// A 16 pt icon in the layout with a 48 pt touch target around it.
    private var clearButton: some View {
        Button {
            input.text.wrappedValue = ""
        } label: {
            Image(systemName: "xmark")
                .font(.system(size: 12))
                .foregroundStyle(ThemeColors.textSecondary)
                .frame(width: 48, height: 48)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text("search_clear_button_label"))
        .accessibilityIdentifier(input.clearIdentifier)
        .padding(-16)
    }
}

extension View {
    /// Reports the software keyboard appearing and disappearing.
    func onKeyboardVisibilityChange(_ action: @escaping (Bool) -> Void) -> some View {
        onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillShowNotification)) { _ in
            action(true)
        }
        .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillHideNotification)) { _ in
            action(false)
        }
    }
}
