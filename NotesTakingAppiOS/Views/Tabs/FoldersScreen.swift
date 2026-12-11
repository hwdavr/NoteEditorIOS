import SwiftUI

struct FoldersScreen: View {
    /// `nil` only in review previews of other tabs: the tiles then stay in their loading state.
    var model: FoldersViewModel?
    /// Opens the item actions sheet for a tree row.
    var onOptions: (String) -> Void = { _ in }
    @FocusState private var searchFocused: Bool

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

    /// The Collections tiles, the tree and the search are the account's own; the Shared section outside a search is
    /// still sample content.
    private var overview: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                // Design frame: search 66–103 below the 62 pt status-bar chrome.
                AppSearch(minFieldHeight: 37, input: searchInput)
                // Design frame: heading at 120 (24 pt), tiles at 155, My Notes at 263, first row at 296.
                Text("folders_collections_heading").font(.headline)
                    .frame(height: 24)
                    .padding(.top, 4)
                CollectionTiles(state: model?.state ?? .loading) { kind in
                    // The search keyboard closes before the collection list opens.
                    searchFocused = false
                    model?.open(kind)
                }
                    .padding(.top, -1)
                if let model, model.state == .failed {
                    CollectionsErrorView(onRetry: model.retry)
                }
                if let model, model.isSearching {
                    FoldersSearchArea(state: model.state, results: model.search, actions: treeActions)
                } else {
                    MyNotesTree(state: model?.state ?? .loading, rows: model?.treeRows ?? [], actions: treeActions)
                        .padding(.top, -2)
                    // The design stacks the heading and its rows edge to edge, 37 pt per row.
                    VStack(alignment: .leading, spacing: 0) {
                        sectionTitle("folders_shared_heading")
                        row("folders_alex_notes_label", symbol: "doc.text")
                        row("folders_client_feedback_label", symbol: "doc.text")
                        row("folders_roadmap_label", symbol: "doc.text")
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            // The approved frame's content column is 350 pt wide, 15 pt from the left.
            .padding(EdgeInsets(top: DesignChrome.statusBarHeight + 4, leading: 15, bottom: 16, trailing: 25))
        }
        .scrollDismissesKeyboard(.immediately)
    }

    private var searchInput: SearchInput {
        SearchInput(
            text: Binding(get: { model?.searchQuery ?? "" }, set: { model?.updateSearchQuery($0) }),
            focus: $searchFocused,
            fieldIdentifier: "folders_search_field",
            clearIdentifier: "folders_search_clear"
        )
    }

    /// Opening a sheet closes the search keyboard first.
    private var treeActions: FoldersTreeActions {
        FoldersTreeActions(
            onToggle: { model?.toggle($0) },
            onAdd: {
                searchFocused = false
                model?.openAdd(parentId: $0)
            },
            onOptions: {
                searchFocused = false
                onOptions($0)
            }
        )
    }

    private func sectionTitle(_ title: LocalizedStringKey) -> some View {
        HStack {
            Text(title).font(.headline)
            Spacer()
            Image(systemName: "plus")
                .foregroundStyle(AppColors.primary)
                .frame(width: 30, height: 30)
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
        HStack(spacing: 0) {
            TreeRowTitle(
                expandable: symbol == "folder",
                expanded: false,
                isFolder: symbol == "folder",
                name: nil,
                titleKey: title
            )
            Image(systemName: "ellipsis")
                .font(.system(size: 14))
                .foregroundStyle(AppColors.secondary)
                .frame(width: TreeRowMetrics.moreWidth)
            Image(systemName: "plus")
                .font(.system(size: 14))
                .foregroundStyle(AppColors.primary)
                .frame(width: TreeRowMetrics.addWidth)
        }
        .frame(height: TreeRowMetrics.height)   // every design row is 37 pt tall, label centred
        .background {
            if let identifier {
                Color.clear.frame(height: 37).accessibilityElement().accessibilityIdentifier(identifier)
            }
        }
        .padding(.leading, nested ? 24 : 0)
    }
}
