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

struct AppSearch: View {
    var body: some View {
        HStack(spacing: 8) {
            Label(String(localized: "search_notes_field_placeholder"), systemImage: "magnifyingglass")
                .font(.subheadline)
                .foregroundStyle(ThemeColors.textSecondary)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(12)
                .background(AppColors.search, in: RoundedRectangle(cornerRadius: 8))
            Image(systemName: "person")
                .foregroundStyle(ThemeColors.textPrimary)
                .frame(width: 38, height: 38)
                .background(AppColors.avatar, in: RoundedRectangle(cornerRadius: 10))
                .accessibilityHidden(true)
        }
    }
}
