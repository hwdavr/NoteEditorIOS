import SwiftUI

/// Read-only list of one collection. Rows have no action; back is the only control.
struct CollectionListScreen: View {
    let kind: CollectionKind
    let items: [CollectionItem]
    let onBack: () -> Void
    var onOpenNote: (String) -> Void = { _ in }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            header
            if items.isEmpty {
                Text("folders_collection_empty_message")
                    .font(.subheadline)
                    .foregroundStyle(AppColors.secondary)
                    .accessibilityIdentifier("collection_empty")
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    // The design centres the message on the screen, above the middle of the space under the header.
                    .padding(EdgeInsets(top: 0, leading: 10, bottom: 108, trailing: 0))
            } else {
                ScrollView {
                    LazyVStack(spacing: 8) {
                        ForEach(items) { item in row(item) }
                    }
                }
            }
        }
        .padding(EdgeInsets(top: DesignChrome.statusBarHeight, leading: 15, bottom: 0, trailing: 25))
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .contentShape(Rectangle())
        // The list is not a navigation push, so the system back gestures are provided here.
        .gesture(DragGesture(minimumDistance: 24).onEnded { value in
            if value.startLocation.x < 24, value.translation.width > 60 { onBack() }
        })
        .accessibilityAction(.escape, onBack)
    }

    private var header: some View {
        HStack(spacing: 0) {
            Button(action: onBack) {
                Image(systemName: "chevron.left")
                    .foregroundStyle(AppColors.text)
                    .frame(width: 44, height: 44, alignment: .leading)
                    .contentShape(Rectangle())
            }
            .accessibilityLabel(Text("folders_collection_back_button_label"))
            .accessibilityIdentifier("collection_back")
            // The title starts at the design's 48 pt, inside the back button's 44 pt target.
            Text(title)
                .font(.title3.weight(.semibold))
                .padding(.leading, -11)
                .accessibilityAddTraits(.isHeader)
                .accessibilityIdentifier("collection_title")
        }
    }

    private var title: LocalizedStringKey {
        switch kind {
        case .allNotes: "folders_all_notes_label"
        case .favorites: "folders_favorites_label"
        case .archive: "folders_archive_label"
        }
    }

    @ViewBuilder private func row(_ item: CollectionItem) -> some View {
        switch item.kind {
        case .note(let preview):
            Button { onOpenNote(item.id) } label: {
            VStack(alignment: .leading, spacing: 6) {
                heading(item.name ?? String(localized: "home_untitled_note_label"), symbol: "doc.text")
                if let preview {
                    Text(preview)
                        .font(.caption)
                        .foregroundStyle(AppColors.secondary)
                        .lineLimit(2, reservesSpace: true)
                        .padding(.leading, 28)
                }
            }
            .padding(14)
            .frame(maxWidth: .infinity, minHeight: 48, alignment: .leading)
            .background(ThemeColors.surface, in: RoundedRectangle(cornerRadius: 18))
            .overlay(RoundedRectangle(cornerRadius: 18).stroke(AppColors.border, lineWidth: 1))
            .accessibilityElement(children: .combine)
            }
            .buttonStyle(.plain)
            .disabled(kind == .archive)
            .accessibilityIdentifier("collection_note_card")
        case .folder:
            heading(item.name ?? String(localized: "folders_untitled_folder_label"), symbol: "folder")
                .padding(.horizontal, 14)
                .frame(maxWidth: .infinity, minHeight: 48, alignment: .leading)
                .background(AppColors.purple, in: RoundedRectangle(cornerRadius: 18))
                .accessibilityElement(children: .combine)
                .accessibilityIdentifier("collection_folder_row")
        }
    }

    private func heading(_ name: String, symbol: String) -> some View {
        HStack(spacing: 10) {
            Image(systemName: symbol)
                .foregroundStyle(AppColors.primary)
                .frame(width: 18)
                .accessibilityHidden(true)
            Text(name).font(.subheadline.weight(.medium)).lineLimit(1)
        }
    }
}
