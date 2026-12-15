import SwiftUI

struct FoldersScreen: View {
    /// `nil` only in review previews of other tabs: the tiles then stay in their loading state.
    var model: FoldersViewModel?
    /// Opens the item actions sheet for a tree row.
    var onOptions: (String) -> Void = { _ in }
    var onOpenNote: (String) -> Void = { _ in }
    @FocusState private var searchFocused: Bool

    var body: some View {
        ZStack {
            if let model, let kind = model.openCollection, case .loaded(let collections) = model.state {
                CollectionListScreen(
                    kind: kind, items: collections.items(kind), onBack: model.close, onOpenNote: onOpenNote
                )
            } else {
                overview
            }
        }
        .onAppear { model?.shown() }
        .onDisappear { model?.hidden() }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("sample_folders_content")
    }

    /// Collections, owned tree, shared notes and search for the current account.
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
                    if let model, !model.sharedRows.isEmpty {
                        VStack(alignment: .leading, spacing: 0) {
                            Text("folders_shared_heading").font(.headline)
                            ForEach(model.sharedRows) { row in
                                FoldersTreeRow(row: row, actions: treeActions)
                            }
                        }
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
            onToggle: { id in
                guard let target = model?.targetFor(id) else { return }
                if target.isFolder { model?.toggle(id) } else { searchFocused = false; onOpenNote(id) }
            },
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

}
