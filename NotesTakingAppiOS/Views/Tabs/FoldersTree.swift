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
            MyNotesHeading(enabled: loaded, onAdd: { actions.onAdd(nil) })
            if loaded && rows.isEmpty {
                Text("folders_tree_empty_label")
                    .font(.system(size: 14, weight: .medium))
                    .foregroundStyle(AppColors.secondary)
                    .padding(.top, 12)
                    .accessibilityIdentifier("folders_tree_empty")
            }
            VStack(alignment: .leading, spacing: 0) {
                ForEach(Array(rows.enumerated()), id: \.element.id) { index, row in
                    FoldersTreeRow(row: row, actions: actions)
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
}

/// The My Notes heading with its add button. The 30 pt button takes taps in a 48 pt square without growing.
struct MyNotesHeading: View {
    let enabled: Bool
    let onAdd: () -> Void

    var body: some View {
        HStack {
            Text("folders_my_notes_heading").font(.headline)
            Spacer()
            Button(action: onAdd) {
                Image(systemName: "plus")
                    .foregroundStyle(AppColors.primary)
                    .frame(width: 30, height: 30)
                    .background(ThemeColors.surface, in: Circle())
                    .contentShape(Rectangle().inset(by: -9))
            }
            .opacity(enabled ? 1 : 0.4)
            .disabled(!enabled)
            .accessibilityLabel(Text("folders_add_to_my_notes_label"))
            .accessibilityIdentifier("folders_tree_add_root")
        }
        .frame(height: 30)
    }
}

/// The design's row geometry, measured from the layout frames: icon centres of the more and add buttons sit
/// 37 and 11.5 pt from the row end, so every row (folder, note, shared) puts them in the same two columns.
enum TreeRowMetrics {
    static let height: CGFloat = 37
    static let indent: CGFloat = 24
    static let moreWidth: CGFloat = 26
    static let addWidth: CGFloat = 24
    /// Hit areas stop at the middle between the two icons, so they never overlap; vertically they reach 48 pt.
    static let moreHit = OutsetRectangle(leading: 11, trailing: 0, vertical: 5.5)
    static let addHit = OutsetRectangle(leading: 0, trailing: 12, vertical: 5.5)
}

/// One 37 pt folder or note row with its more and add buttons.
struct FoldersTreeRow: View {
    let row: TreeRowUi
    let actions: FoldersTreeActions

    var body: some View {
        let untitled = String(localized: row.isFolder ? "folders_untitled_folder_label" : "folders_untitled_note_label")
        let label = row.name ?? untitled
        return HStack(spacing: 0) {
            Button { actions.onToggle(row.id) } label: { title }
                .buttonStyle(.plain)
                .accessibilityIdentifier("folders_tree_row")
            Button { actions.onOptions(row.id) } label: {
                Image(systemName: "ellipsis")
                    .font(.system(size: 14))
                    .foregroundStyle(AppColors.secondary)
                    .frame(width: TreeRowMetrics.moreWidth, height: TreeRowMetrics.height)
                    .contentShape(TreeRowMetrics.moreHit)
            }
            .accessibilityLabel(Text("folders_options_for_label \(label)"))
            .accessibilityIdentifier("folders_tree_more")
            if row.isFolder {
                Button { actions.onAdd(row.id) } label: {
                    Image(systemName: "plus")
                        .font(.system(size: 14))
                        .foregroundStyle(AppColors.primary)
                        .frame(width: TreeRowMetrics.addWidth, height: TreeRowMetrics.height)
                        .contentShape(TreeRowMetrics.addHit)
                }
                .disabled(!row.canAdd)
                .opacity(row.canAdd ? 1 : 0.4)
                .accessibilityLabel(Text("folders_add_to_label \(label)"))
                .accessibilityIdentifier("folders_tree_add")
            } else {
                // A note has no add button; its slot keeps the more buttons in one column.
                Color.clear.frame(width: TreeRowMetrics.addWidth, height: TreeRowMetrics.height)
            }
        }
        .frame(height: TreeRowMetrics.height)
        .padding(.leading, CGFloat(row.depth) * TreeRowMetrics.indent)
        .foregroundStyle(AppColors.text)
    }

    private var title: some View {
        TreeRowTitle(
            expandable: row.expandable,
            expanded: row.expanded,
            isFolder: row.isFolder,
            name: row.name
        )
        .frame(maxWidth: .infinity, minHeight: TreeRowMetrics.height, alignment: .leading)
        .contentShape(Rectangle())
    }
}

/// The chevron slot, icon and name of a row, spaced as in the design (chevron 4 pt in, icon at 28 pt, name at 55 pt).
struct TreeRowTitle: View {
    let expandable: Bool
    let expanded: Bool
    let isFolder: Bool
    let name: String?
    var titleKey: LocalizedStringKey?

    var body: some View {
        HStack(spacing: 9) {
            Group {
                if expandable {
                    Image(systemName: expanded ? "chevron.down" : "chevron.right")
                        .font(.system(size: 11))
                        .foregroundStyle(AppColors.secondary)
                } else {
                    Color.clear
                }
            }
            .frame(width: 15, height: 15)
            Image(systemName: isFolder ? "folder" : "doc.text")
                .font(.system(size: 14))
                .foregroundStyle(AppColors.primary)
                .frame(width: 18)
            Group {
                if let name {
                    Text(name)
                } else if let titleKey {
                    Text(titleKey)
                } else {
                    Text(isFolder ? "folders_untitled_folder_label" : "folders_untitled_note_label")
                }
            }
            .font(.system(size: 14, weight: isFolder ? .medium : .regular))
            .lineLimit(1)
            Spacer(minLength: 0)
        }
        .padding(.leading, 4)
    }
}

/// A hit area that reaches beyond its view on each side.
struct OutsetRectangle: Shape {
    let leading: CGFloat
    let trailing: CGFloat
    let vertical: CGFloat

    func path(in rect: CGRect) -> Path {
        Path(
            CGRect(
                x: rect.minX - leading,
                y: rect.minY - vertical,
                width: rect.width + leading + trailing,
                height: rect.height + 2 * vertical
            )
        )
    }
}
