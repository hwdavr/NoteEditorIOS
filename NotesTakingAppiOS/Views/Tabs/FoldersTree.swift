import SwiftUI

/// Callbacks of the My Notes tree; the screen owns no state of its own.
struct FoldersTreeActions {
    let onToggle: (String) -> Void
    let onAdd: (String?) -> Void
    let onOptions: (String) -> Void
}

/// The real, read-only My Notes tree: the heading with its add button, then one 37 pt row per visible item.
struct MyNotesTree: View {
    let state: CollectionsState
    let rows: [TreeRowUi]
    let actions: FoldersTreeActions

    private var loaded: Bool {
        if case .loaded = state { return true }
        return false
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text("folders_my_notes_heading").font(.headline)
                Spacer()
                Button { actions.onAdd(nil) } label: {
                    Image(systemName: "plus")
                        .foregroundStyle(AppColors.primary)
                        .frame(width: 30, height: 30)
                        .background(.white, in: Circle())
                }
                .opacity(loaded ? 1 : 0.4)
                .disabled(!loaded)
                .accessibilityLabel(Text("folders_add_to_my_notes_label"))
                .accessibilityIdentifier("folders_tree_add_root")
            }
            .frame(height: 30)
            if loaded && rows.isEmpty {
                Text("folders_tree_empty_label")
                    .font(.system(size: 14, weight: .medium))
                    .foregroundStyle(AppColors.secondary)
                    .padding(.top, 12)
                    .accessibilityIdentifier("folders_tree_empty")
            }
            VStack(alignment: .leading, spacing: 0) {
                ForEach(Array(rows.enumerated()), id: \.element.id) { index, row in
                    treeRow(row)
                        .background {
                            // The first row keeps the stable ID of the former sample row, on its own hit area.
                            if index == 0 {
                                Color.clear.frame(height: 37).accessibilityElement()
                                    .accessibilityIdentifier("sample_folders_item")
                            }
                        }
                }
            }
            .padding(.top, 3)
        }
    }

    private func treeRow(_ row: TreeRowUi) -> some View {
        let untitled = String(localized: row.isFolder ? "folders_untitled_folder_label" : "folders_untitled_note_label")
        let label = row.name ?? untitled
        return HStack(spacing: 10) {
            Button { actions.onToggle(row.id) } label: {
                HStack(spacing: 10) {
                    if row.isFolder {
                        Image(systemName: row.expanded ? "chevron.down" : "chevron.right")
                            .font(.caption)
                            .foregroundStyle(AppColors.secondary)
                            .frame(width: 12)
                    } else {
                        Color.clear.frame(width: 12, height: 1)
                    }
                    Image(systemName: row.isFolder ? "folder" : "doc.text").foregroundStyle(AppColors.primary)
                    if let name = row.name {
                        Text(name).lineLimit(1)
                    } else {
                        Text(row.isFolder ? "folders_untitled_folder_label" : "folders_untitled_note_label")
                            .lineLimit(1)
                    }
                    Spacer(minLength: 0)
                }
                .frame(maxWidth: .infinity, minHeight: 37, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("folders_tree_row")
            Button { actions.onOptions(row.id) } label: {
                Image(systemName: "ellipsis").foregroundStyle(AppColors.secondary).frame(width: 40, height: 37)
            }
            .accessibilityLabel(Text("folders_options_for_label \(label)"))
            .accessibilityIdentifier("folders_tree_more")
            if row.isFolder {
                Button { actions.onAdd(row.id) } label: {
                    Image(systemName: "plus").foregroundStyle(AppColors.primary).frame(width: 40, height: 37)
                }
                .accessibilityLabel(Text("folders_add_to_label \(label)"))
                .accessibilityIdentifier("folders_tree_add")
            }
        }
        .frame(height: 37)
        .padding(.leading, CGFloat(row.depth) * 24)
        .foregroundStyle(AppColors.text)
    }
}
