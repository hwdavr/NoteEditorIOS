import SwiftUI

/// Hands a bookmark's address to the system, which opens it in the default browser, or says that it cannot.
@MainActor func openBookmark(_ model: EditorViewModel, _ id: String, with openURL: OpenURLAction) {
    guard let url = model.addressToOpen(id) else { return }
    openURL(url) { accepted in
        if !accepted { model.bookmarkOpenFailed() }
    }
}

/// One bookmark: its title, description and saved address. A tap opens the address; the other actions are behind their
/// own button (web-bookmarks#AC-010). A bookmark that cannot be kept is a placeholder that opens nothing.
struct BookmarkCard: View {
    let details: BookmarkDetails
    let address: String
    let open: () -> Void
    /// `nil` where the note cannot be changed.
    var showActions: (() -> Void)?
    /// Whether this card's actions are open, so that closing them brings VoiceOver back to it.
    var returnsFocus = false
    @AccessibilityFocusState private var focused: Bool

    var body: some View {
        Group {
            if details.isAvailable { card } else { placeholder }
        }
        .overlay { RoundedRectangle(cornerRadius: 18).strokeBorder(ThemeColors.border, lineWidth: 1) }
        .padding(.vertical, 8)
        .onChange(of: returnsFocus) { _, open in if !open { focused = true } }
    }

    private var card: some View {
        HStack(alignment: .top, spacing: 0) {
            Button(action: open) {
                HStack(alignment: .top, spacing: 10) {
                    badge
                    text
                    Spacer(minLength: 0)
                }
                .padding(12)
                .contentShape(Rectangle())
            }
            .buttonStyle(UndimmedButtonStyle())
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(Text(verbatim: isolated(details.title)))
            .accessibilityValue(Text(verbatim: spokenValue))
            .accessibilityHint(Text("bookmark_open_action"))
            .accessibilityAddTraits(.isLink)
            .accessibilityAction(.default, open)
            .accessibilityIdentifier("bookmark_block")
            .accessibilityFocused($focused)
            if let showActions {
                Button(action: showActions) {
                    Image(systemName: "ellipsis").font(.system(size: 19, weight: .medium))
                        .frame(width: 48, height: 48).contentShape(Rectangle())
                }
                .buttonStyle(UndimmedButtonStyle())
                .padding([.top, .trailing], 12)
                .accessibilityLabel(Text("bookmark_actions_label"))
                .accessibilityIdentifier("bookmark_more")
            }
        }
    }

    private var shownDescription: String? {
        details.description.flatMap { $0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : $0 }
    }

    // Page text and addresses are data: each reads in its own direction and cannot reorder what is around it.
    private func isolated(_ text: String) -> String { "\u{2068}\(text)\u{2069}" }

    private var spokenValue: String {
        [shownDescription, address].compactMap { $0.map(isolated) }.joined(separator: ", ")
    }

    private var badge: some View {
        Image(systemName: details.isAvailable ? "globe" : "bookmark").font(.system(size: 18)).foregroundStyle(ThemeColors.iconGlobe)
            .frame(width: 36, height: 36)
            .background(ThemeColors.accentPurple, in: RoundedRectangle(cornerRadius: 10))
            .accessibilityHidden(true)
    }

    private var text: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(verbatim: details.title).font(.system(size: 17, weight: .semibold))
                .foregroundStyle(ThemeColors.textPrimary).lineLimit(2)
            if let shownDescription {
                Text(verbatim: shownDescription).font(.system(size: 14))
                    .foregroundStyle(ThemeColors.textSecondary).lineLimit(2)
            }
            // The address takes only what it needs, so the arrow stays beside it and is never pushed out.
            HStack(spacing: 4) {
                Text(verbatim: address).font(.system(size: 12)).lineLimit(1).truncationMode(.tail)
                    .environment(\.layoutDirection, .leftToRight)
                Image(systemName: "arrow.up.right.square").font(.system(size: 10)).layoutPriority(1)
            }
            .foregroundStyle(ThemeColors.textSecondary)
        }
        .multilineTextAlignment(.leading)
    }

    private var placeholder: some View {
        HStack(spacing: 10) {
            badge
            Text("bookmark_unavailable_label").font(.system(size: 17, weight: .semibold))
                .foregroundStyle(ThemeColors.textPrimary)
            Spacer(minLength: 0)
        }
        .padding(12)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("bookmark_unavailable")
    }
}
