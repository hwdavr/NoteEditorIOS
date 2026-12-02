import SwiftUI

/// Stateful Home wrapper: starts the session's first title load and forwards Retry. The model outlives tab
/// switches, so returning to Home shows the titles already loaded.
struct HomeScreen: View {
    let model: HomeViewModel
    /// False only in the review preview of the idle state, which must not start the load.
    var loadsOnAppear = true

    var body: some View {
        HomeContent(state: model.state, onRetry: { model.retry() })
            .task { if loadsOnAppear { model.loadIfNeeded() } }
    }
}

/// Stateless Home layout for every title state.
struct HomeContent: View {
    let state: HomeNotesState
    let onRetry: () -> Void

    var body: some View {
        Group {
            if case .loaded(let items) = state {
                loadedContent(items)
            } else {
                statusContent
            }
        }
        // .contain keeps a container element so the id does not overwrite the children's own identifiers.
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("sample_home_content")
    }

    // MARK: Loaded: original Recent Folders strip above the title-only note grid

    private func loadedContent(_ items: [NoteTitleItem]) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                Text("home_recent_folders_heading")
                    .font(.system(size: 18, weight: .semibold))
                    .frame(height: 22, alignment: .leading)
                    .accessibilityAddTraits(.isHeader)
                    .accessibilityIdentifier("home_recent_folders_heading")
                folderStrip
                Text("home_ideas_notes_heading")
                    .font(.system(size: 18))
                    .frame(height: 22, alignment: .leading)
                    .accessibilityAddTraits(.isHeader)
                    .accessibilityIdentifier("home_ideas_notes_heading")
                noteGrid(items)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(EdgeInsets(top: DesignChrome.statusBarHeight + 16, leading: 16, bottom: 16, trailing: 16))
        }
    }

    /// Illustrative preview: labels, counts and the highlighted Ideas folder are static and not interactive.
    private var folderStrip: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(Self.folders, id: \.symbol) { folder in
                    folderCard(folder)
                }
            }
        }
        .accessibilityHidden(true)
    }

    private struct PreviewFolder {
        let color: Color
        let symbol: String
        let title: LocalizedStringKey
        let count: LocalizedStringKey
        var selected = false
    }

    private static let folders = [
        PreviewFolder(color: SampleColors.gray, symbol: "book.closed", title: "folders_all_notes_label",
                      count: "home_all_notes_count_label"),
        PreviewFolder(color: SampleColors.mint, symbol: "lightbulb", title: "folders_ideas_label",
                      count: "home_ideas_count_label", selected: true),
        PreviewFolder(color: SampleColors.yellow, symbol: "star", title: "folders_favorites_label",
                      count: "home_favorites_count_label"),
        PreviewFolder(color: SampleColors.purple, symbol: "heart", title: "folders_personal_label",
                      count: "home_personal_count_label"),
        PreviewFolder(color: SampleColors.gray, symbol: "briefcase", title: "folders_work_label",
                      count: "home_work_count_label"),
        PreviewFolder(color: SampleColors.mint, symbol: "airplane", title: "folders_travel_label",
                      count: "home_travel_count_label")
    ]

    private func folderCard(_ folder: PreviewFolder) -> some View {
        VStack(spacing: 0) {
            Image(systemName: folder.symbol)
                .font(.system(size: 16))
                .foregroundStyle(SampleColors.primary)
                .frame(width: 36, height: 36)
                .background(.white, in: RoundedRectangle(cornerRadius: 12))
            Text(folder.title).font(.system(size: 15)).padding(.top, 8)
            Text(folder.count).font(.system(size: 12)).foregroundStyle(SampleColors.secondary).padding(.top, 2)
        }
        .padding(.top, 12)
        .frame(width: 96, height: 103, alignment: .top)
        .background(folder.color, in: RoundedRectangle(cornerRadius: 18))
        .overlay {
            if folder.selected { RoundedRectangle(cornerRadius: 18).stroke(SampleColors.mintStroke, lineWidth: 2) }
        }
    }

    private static let cardColors = [SampleColors.purple, Color.white, SampleColors.mint, SampleColors.yellow]

    private func noteGrid(_ items: [NoteTitleItem]) -> some View {
        let indexed = Array(items.enumerated())
        return HStack(alignment: .top, spacing: 10) {
            noteColumn(indexed.filter { $0.offset.isMultiple(of: 2) })
            noteColumn(indexed.filter { !$0.offset.isMultiple(of: 2) })
        }
        .accessibilityIdentifier("notes_title_list")
        // `notes_title_list` is inherited by the cards (journey tests read their labels); this marker gives the
        // 358 x 138 grid area its own element for the structure check.
        .background { Color.clear.accessibilityElement().accessibilityIdentifier("notes_title_grid") }
    }

    private func noteColumn(_ entries: [(offset: Int, element: NoteTitleItem)]) -> some View {
        VStack(spacing: 10) {
            ForEach(entries, id: \.element.id) { entry in
                Text(entry.element.title)
                    .font(.system(size: 15))
                    .foregroundStyle(SampleColors.text)
                    .frame(maxWidth: .infinity, minHeight: 36, alignment: .topLeading)
                    .padding(14)
                    .frame(minHeight: 64, alignment: .topLeading)
                    .background(
                        Self.cardColors[entry.offset % Self.cardColors.count],
                        in: RoundedRectangle(cornerRadius: 18)
                    )
                    .accessibilityIdentifier("notes_title_item")
            }
        }
        .frame(maxWidth: .infinity)
    }

    // MARK: Heading with loading, empty or error status

    // Status content is placed from the end of the heading block, using each design frame's distance from the
    // header bottom (y 126 of the 390 x 844 frame): loading 409, empty 423, error 386. The distances are device
    // independent; the design status-bar chrome is reserved above the heading.
    private enum StatusTop {
        static let loading: CGFloat = 283
        static let empty: CGFloat = 297
        static let error: CGFloat = 260
        static let retryGap: CGFloat = 14
    }

    private var statusContent: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("home_notes_heading_label")
                .font(.system(size: 22, weight: .semibold))
                .frame(height: 32, alignment: .leading)
                .accessibilityAddTraits(.isHeader)
                .accessibilityIdentifier("home_notes_heading")
                .padding(EdgeInsets(top: DesignChrome.statusBarHeight + 15, leading: 16, bottom: 17, trailing: 16))
            ZStack(alignment: .top) {
                switch state {
                case .loading: loadingStatus.padding(.top, StatusTop.loading)
                case .empty: emptyStatus.padding(.top, StatusTop.empty)
                case .failed: errorStatus.padding(.top, StatusTop.error)
                case .idle, .loaded: EmptyView()
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            .padding(.horizontal, 16)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    private var loadingStatus: some View {
        VStack(spacing: 12) {
            StatusProgressView(diameter: 24, identifier: "notes_load_progress")
            Text("home_loading_status_label")
                .font(.system(size: 14))
                .foregroundStyle(SampleColors.secondary)
                .frame(height: 22)
        }
        .accessibilityElement(children: .contain)
        .accessibilityAddTraits(.updatesFrequently)
    }

    private var emptyStatus: some View {
        Text("home_empty_message_label")
            .font(.system(size: 16, weight: .semibold))
            .foregroundStyle(SampleColors.text)
            .multilineTextAlignment(.center)
            .frame(height: 23)
            .accessibilityIdentifier("notes_empty_message")
    }

    private var errorStatus: some View {
        VStack(spacing: StatusTop.retryGap) {
            Text("home_error_message_label")
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(ThemeColors.error)
                .multilineTextAlignment(.center)
                .frame(height: 23)
                .accessibilityIdentifier("notes_load_error")
            Button(action: onRetry) {
                Text("home_retry_button_label")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(ThemeColors.onPrimary)
                    .frame(width: 96, height: 48)
                    .background(ThemeColors.primary, in: RoundedRectangle(cornerRadius: 14))
            }
            .accessibilityIdentifier("notes_retry")
        }
    }
}
