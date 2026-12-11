import SwiftUI

/// What replaces the tree and Shared while a query is not blank. A failed load shows nothing here: the screen already
/// shows its one error with Retry under the tiles.
struct FoldersSearchArea: View {
    /// The design centres progress and the empty message this far below the 12 pt section gap under the tiles.
    private static let messageTop: CGFloat = 32

    let state: CollectionsState
    let results: FoldersSearchUi?
    let actions: FoldersTreeActions

    var body: some View {
        if state == .loading {
            StatusProgressView(
                diameter: 24,
                identifier: "folders_search_progress",
                label: "folders_collections_loading_label",
                color: AppColors.primary
            )
            .frame(maxWidth: .infinity)
            .padding(.top, Self.messageTop)
        } else if let results {
            if results.isEmpty {
                Text("folders_search_empty_state")
                    .font(.system(size: 14))
                    .foregroundStyle(ThemeColors.textSecondary)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: .infinity)
                    .padding(.top, Self.messageTop)
                    .accessibilityIdentifier("folders_search_empty")
            } else {
                matches(results).padding(.top, -2)
            }
        }
    }

    /// My Notes keeps its heading and add button when only shared items match; Shared shows only with a match.
    private func matches(_ results: FoldersSearchUi) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 0) {
                MyNotesHeading(enabled: true, onAdd: { actions.onAdd(nil) })
                rows(results.ownedRows).padding(.top, 3)
            }
            if !results.sharedRows.isEmpty {
                VStack(alignment: .leading, spacing: 0) {
                    Text("folders_shared_heading")
                        .font(.headline)
                        .frame(height: 24)
                        .accessibilityAddTraits(.isHeader)
                    rows(results.sharedRows)
                }
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("folders_search_results")
    }

    private func rows(_ rows: [TreeRowUi]) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(rows) { FoldersTreeRow(row: $0, actions: actions) }
        }
    }
}
