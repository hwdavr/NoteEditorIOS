import SwiftUI

struct FoldersScreen: View {
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                // Design frame: search 66–103 below the 62 pt status-bar chrome.
                AppSearch().frame(height: 37)
                Text("folders_collections_heading").font(.headline)
                HStack(spacing: 8) {
                    AppCard(color: AppColors.gray) {
                        Image(systemName: "note.text")
                        Text("folders_all_notes_label")
                        Text("folders_twelve_notes_count_label").font(.caption)
                    }
                    AppCard(color: AppColors.yellow) {
                        Image(systemName: "star")
                        Text("folders_favorites_label")
                        Text("folders_favorites_count_label").font(.caption)
                    }
                    AppCard(color: AppColors.purple) {
                        Image(systemName: "archivebox")
                        Text("folders_archive_label")
                        Text("folders_archive_count_label").font(.caption)
                    }
                }
                sectionTitle("folders_my_notes_heading")
                row("folders_personal_label", symbol: "folder", identifier: "sample_folders_item")
                row("folders_travel_plans_label", symbol: "folder", nested: true)
                row("folders_hong_kong_label", symbol: "doc.text", nested: true)
                row("folders_health_label", symbol: "folder", nested: true)
                row("folders_work_label", symbol: "folder")
                row("folders_ideas_label", symbol: "folder")
                sectionTitle("folders_shared_heading")
                row("folders_alex_notes_label", symbol: "doc.text")
                row("folders_client_feedback_label", symbol: "doc.text")
                row("folders_roadmap_label", symbol: "doc.text")
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(EdgeInsets(top: DesignChrome.statusBarHeight + 4, leading: 16, bottom: 16, trailing: 16))
        }.accessibilityIdentifier("sample_folders_content")
    }

    private func sectionTitle(_ title: LocalizedStringKey) -> some View {
        HStack {
            Text(title).font(.headline)
            Spacer()
            Image(systemName: "plus")
                .foregroundStyle(AppColors.primary)
                .frame(width: 32, height: 32)
                .background(.white, in: RoundedRectangle(cornerRadius: 10))
                .accessibilityHidden(true)
        }
    }

    // The identifier sits on a 37 pt hit area: SwiftUI reports a container's frame from its children, which
    // would shrink the element to the label height.
    private func row(
        _ title: LocalizedStringKey,
        symbol: String,
        nested: Bool = false,
        identifier: String? = nil
    ) -> some View {
        HStack(spacing: 10) {
            if symbol == "folder" {
                Image(systemName: "chevron.right").font(.caption).foregroundStyle(AppColors.secondary)
            }
            Image(systemName: symbol).foregroundStyle(AppColors.primary)
            Text(title)
            Spacer()
            Image(systemName: "ellipsis").foregroundStyle(AppColors.secondary)
            Image(systemName: "plus").foregroundStyle(AppColors.primary)
        }
        .frame(height: 37)   // every design row is 37 pt tall, label centred
        .background {
            if let identifier {
                Color.clear.frame(height: 37).accessibilityElement().accessibilityIdentifier(identifier)
            }
        }
        .padding(.leading, nested ? 24 : 0)
    }
}
