import SwiftUI

/// The three collection tiles. They show counts and open only when the items are loaded.
struct CollectionTiles: View {
    let state: CollectionsState
    let onOpen: (CollectionKind) -> Void

    var body: some View {
        HStack(spacing: 8) {
            tile(Spec(kind: .allNotes, title: "folders_all_notes_label", icon: .asset("notebook"),
                      tint: AppColors.iconNotebook, fill: AppColors.gray, identifier: "folders_collection_all_notes"))
            tile(Spec(kind: .favorites, title: "folders_favorites_label", icon: .symbol("star"),
                      tint: AppColors.iconStar, fill: AppColors.yellow, identifier: "folders_collection_favorites"))
            tile(Spec(kind: .archive, title: "folders_archive_label", icon: .symbol("archivebox"),
                      tint: AppColors.iconFolder, fill: AppColors.purple, identifier: "folders_collection_archive"))
        }
    }

    private enum Icon {
        case symbol(String)
        case asset(String)
    }

    private struct Spec {
        let kind: CollectionKind
        let title: LocalizedStringKey
        let icon: Icon
        let tint: Color
        let fill: Color
        let identifier: String
    }

    /// The notebook is a design asset: no SF Symbol draws the design's spiral notebook.
    @ViewBuilder
    private func icon(_ icon: Icon) -> some View {
        switch icon {
        case .symbol(let name): Image(systemName: name)
        case .asset(let name): Image(name).renderingMode(.template)
        }
    }

    private func tile(_ spec: Spec) -> some View {
        Button { onOpen(spec.kind) } label: {
            VStack(alignment: .leading, spacing: 7) {
                icon(spec.icon)
                    .foregroundStyle(spec.tint)
                    .frame(width: 33, height: 33)
                    .background(ThemeColors.surface, in: RoundedRectangle(cornerRadius: 11))
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text(spec.title).font(.subheadline.weight(.medium)).lineLimit(1)
                    count(spec.kind)
                }
            }
            .padding(11)
            .frame(maxWidth: .infinity, minHeight: 98, alignment: .topLeading)
            .background(spec.fill, in: RoundedRectangle(cornerRadius: 18))
        }
        .buttonStyle(CollectionTileStyle())
        .disabled(!isLoaded)
        .accessibilityValue(state == .loading ? Text("folders_collections_loading_label") : Text(verbatim: ""))
        .accessibilityIdentifier(spec.identifier)
    }

    private var isLoaded: Bool {
        if case .loaded = state { return true }
        return false
    }

    /// The line keeps its height in every state, so the content below never moves.
    @ViewBuilder private func count(_ kind: CollectionKind) -> some View {
        switch state {
        case .loaded(let collections):
            Text(countLabel(kind, collections.items(kind).count)).font(.caption2)
        case .failed:
            Text("folders_count_unavailable_label").font(.caption2)
        case .loading:
            Text("folders_count_unavailable_label").font(.caption2).hidden()
                .overlay(alignment: .leading) {
                    StatusProgressView(diameter: 12, identifier: "folders_collections_progress",
                                       color: AppColors.secondary)
                }
        }
    }

    private func countLabel(_ kind: CollectionKind, _ count: Int) -> String {
        kind == .allNotes
            ? String(localized: "folders_collection_notes_count \(count)")
            : String(localized: "folders_collection_items_count \(count)")
    }
}

/// The design keeps a disabled tile at full colour; only a press dims it.
private struct CollectionTileStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.opacity(configuration.isPressed ? 0.7 : 1)
    }
}

/// Failed load: the message and Retry shown under the tiles.
struct CollectionsErrorView: View {
    let onRetry: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("folders_collections_error_message")
                .font(.footnote)
                .foregroundStyle(AppColors.secondary)
                .accessibilityIdentifier("folders_collections_error")
            Button(action: onRetry) {
                Text("folders_collections_retry_button_label")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(AppColors.primary)
                    .frame(minHeight: 44)
            }
            .accessibilityIdentifier("folders_collections_retry")
        }
    }
}
