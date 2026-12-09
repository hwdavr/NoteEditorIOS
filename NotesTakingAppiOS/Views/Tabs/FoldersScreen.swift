import SwiftUI

struct FoldersScreen: View {
    /// `nil` only in review previews of other tabs: the tiles then stay in their loading state.
    var model: FoldersViewModel?

    var body: some View {
        ZStack {
            if let model, let kind = model.openCollection, case .loaded(let collections) = model.state {
                CollectionListScreen(kind: kind, items: collections.items(kind), onBack: model.close)
            } else {
                overview
            }
        }
        .onAppear { model?.shown() }
        .onDisappear { model?.hidden() }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("sample_folders_content")
    }

    /// The Collections tiles are the account's own; search, the folder tree and Shared are still sample content.
    private var overview: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                // Design frame: search 66–103 below the 62 pt status-bar chrome.
                AppSearch().frame(height: 37)
                // Design frame: heading at 120 (24 pt), tiles at 155, My Notes at 263, first row at 296.
                Text("folders_collections_heading").font(.headline)
                    .frame(height: 24)
                    .padding(.top, 5)
                CollectionTiles(state: model?.state ?? .loading) { model?.open($0) }
                    .padding(.top, -1)
                if let model, model.state == .failed {
                    CollectionsErrorView(onRetry: model.retry)
                }
                sectionTitle("folders_my_notes_heading")
                    .padding(.top, -2)
                    .padding(.bottom, -9)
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
            // The approved frame's content column is 350 pt wide, 15 pt from the left.
            .padding(EdgeInsets(top: DesignChrome.statusBarHeight + 4, leading: 15, bottom: 16, trailing: 25))
        }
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
