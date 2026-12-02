import SwiftUI

// Cards take the design's padding and item spacing; the Settings and Home frames set them explicitly.
struct SampleCard<Content: View>: View {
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

struct SampleSearch: View {
    var body: some View {
        HStack(spacing: 8) {
            Label(String(localized: "search_notes_field_placeholder"), systemImage: "magnifyingglass")
                .font(.subheadline)
                .foregroundStyle(SampleColors.secondary)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(12)
                .background(SampleColors.gray, in: RoundedRectangle(cornerRadius: 8))
            Image(systemName: "person")
                .foregroundStyle(SampleColors.text)
                .frame(width: 38, height: 38)
                .background(SampleColors.yellow, in: RoundedRectangle(cornerRadius: 10))
                .accessibilityHidden(true)
        }
    }
}
