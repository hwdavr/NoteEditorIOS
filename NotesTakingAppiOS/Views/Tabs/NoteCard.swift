import SwiftUI

/// A note as the All Notes collection shows it: title and, when the note has text, a two-line preview. Shared with
/// the link picker.
struct NoteCard: View {
    let title: String?
    let preview: String?
    var previewIdentifier: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            CardHeading(name: title ?? String(localized: "home_untitled_note_label"), symbol: "doc.text")
            if let preview {
                Text(preview)
                    .font(.caption)
                    .foregroundStyle(AppColors.secondary)
                    .lineLimit(2, reservesSpace: true)
                    .padding(.leading, 28)
                    .accessibilityIdentifier(previewIdentifier ?? "")
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, minHeight: 48, alignment: .leading)
        .background(ThemeColors.surface, in: RoundedRectangle(cornerRadius: 18))
        .overlay(RoundedRectangle(cornerRadius: 18).stroke(AppColors.border, lineWidth: 1))
        .accessibilityElement(children: .combine)
    }
}

/// The icon and one-line name at the top of a collection row.
struct CardHeading: View {
    let name: String
    let symbol: String

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: symbol)
                .foregroundStyle(AppColors.primary)
                .frame(width: 18)
                .accessibilityHidden(true)
            Text(name).font(.subheadline.weight(.medium)).lineLimit(1)
        }
    }
}
