import SwiftUI
/// Stateful Home wrapper: starts the session's first title load and forwards Retry and folder selection. The model
/// outlives tab switches, so returning to Home shows the titles, folder and search already chosen.
struct HomeScreen: View {
    let model: HomeViewModel
    /// False only in the review preview of the idle state, which must not start the load.
    var loadsOnAppear = true
    /// Opens the item actions sheet for a note card.
    var onOpenNoteOptions: (String) -> Void = { _ in }
    var onOpenNote: (String) -> Void = { _ in }
    var onNewNote: () -> Void = {}
    var body: some View {
        HomeContent(
            state: model.state,
            folders: model.folders,
            allNotesCount: model.allNotesCount,
            selectedFolderID: model.selectedFolderID,
            selectedFolderName: model.selectedFolderName,
            onRetry: { model.retry() },
            onSelectFolder: { model.selectFolder($0) },
            onOpenNoteOptions: onOpenNoteOptions,
            onOpenNote: onOpenNote,
            onNewNote: onNewNote,
            localDraftIDs: model.localDraftIDs,
            hasLoadError: model.hasLoadError,
            searchQuery: model.searchQuery,
            isSearching: model.isSearching,
            onSearchQueryChange: { model.updateSearchQuery($0) }
        )
        .task { if loadsOnAppear { model.loadIfNeeded() } }
    }
}
/// Stateless Home layout for every title state.
struct HomeContent: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var shimmer = false
    @State private var keyboardShown = false
    @FocusState private var searchFocused: Bool
    let state: HomeNotesState
    var folders: [FolderPreview] = []
    /// Active note count shown on the All Notes card.
    var allNotesCount = 0
    /// The selected folder's id; `nil` selects All Notes.
    var selectedFolderID: String?
    /// The selected folder's name for the notes heading; `nil` for All Notes.
    var selectedFolderName: String?
    let onRetry: () -> Void
    var onSelectFolder: (String?) -> Void = { _ in }
    var onOpenNoteOptions: (String) -> Void = { _ in }
    var onOpenNote: (String) -> Void = { _ in }
    var onNewNote: () -> Void = {}
    var localDraftIDs: Set<String> = []
    var hasLoadError = false
    var searchQuery = ""
    /// True while the query narrows the notes.
    var isSearching = false
    var onSearchQueryChange: (String) -> Void = { _ in }
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                AppSearch(avatarSize: 36, input: searchInput)
                    .padding(.top, 2)
                    .padding(.bottom, 4)
                    .frame(minHeight: 46)
                if state == .failed {
                    errorStatus.frame(maxWidth: .infinity, minHeight: 522)
                } else {
                    if hasLoadError { errorStatus.frame(maxWidth: .infinity) }
                    Text("home_recent_folders_heading")
                        .font(.system(size: 18, weight: .semibold))
                        .frame(height: 22, alignment: .leading)
                        .accessibilityAddTraits(.isHeader)
                        .accessibilityIdentifier("home_recent_folders_heading")
                    Group {
                        if state == .loading { folderSkeletons } else { folderStrip }
                    }
                    .frame(maxWidth: .infinity, minHeight: 103, alignment: .topLeading)
                    if state == .loading {
                        loadingStatus.frame(maxWidth: .infinity, minHeight: 364)
                    } else {
                        Text(notesHeading)
                            .font(.system(size: 18))
                            .lineLimit(1)
                            .truncationMode(.tail)
                            .frame(maxWidth: .infinity, minHeight: 22, alignment: .leading)
                            .accessibilityAddTraits(.isHeader)
                            .accessibilityIdentifier("home_notes_heading")
                        noteContent
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(EdgeInsets(top: DesignChrome.statusBarHeight + 10, leading: 16, bottom: 16, trailing: 16))
        }
        .scrollDismissesKeyboard(.immediately)
        .overlay(alignment: .bottomTrailing) {
            if !keyboardShown { floatingAdd }
        }
        .onKeyboardVisibilityChange { keyboardShown = $0 }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("sample_home_content")
    }
    @ViewBuilder private var noteContent: some View {
        if case .loaded(let items) = state, !items.isEmpty {
            noteGrid(items).frame(maxWidth: .infinity, minHeight: 328, alignment: .topLeading)
        } else if isSearching && state == .loaded([]) {
            Text("home_search_empty_state")
                .font(.system(size: 14))
                .foregroundStyle(ThemeColors.textSecondary)
                .accessibilityIdentifier("home_search_empty")
                .frame(maxWidth: .infinity, minHeight: 328, alignment: .topLeading)
        } else if state == .empty || state == .loaded([]) {
            emptyStatus
                .padding([.top, .leading], 12)
                .frame(maxWidth: .infinity, minHeight: 328, alignment: .topLeading)
        }
    }
    private var folderSkeletons: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(0..<4, id: \.self) { _ in
                    RoundedRectangle(cornerRadius: 18)
                        .fill(AppColors.purple)
                        .overlay {
                            if !reduceMotion {
                                LinearGradient(colors: [.clear, .white.opacity(0.5), .clear],
                                               startPoint: .topLeading, endPoint: .bottomTrailing)
                                    .offset(x: shimmer ? 100 : -100)
                                    .clipped()
                            }
                        }
                        .frame(width: 96, height: 103)
                        .clipped()
                }
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
        .onAppear {
            if !reduceMotion {
                withAnimation(.linear(duration: 1.5).repeatForever(autoreverses: false)) { shimmer = true }
            }
        }
    }
    private var folderStrip: some View {
        Group {
            if folders.isEmpty {
                Text("home_no_folders_label")
                    .font(.system(size: 14))
                    .foregroundStyle(ThemeColors.textPrimary)
                    .padding([.top, .leading], 12)
                    .accessibilityIdentifier("home_empty_folders")
            } else {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        // Slot 0 is All Notes; each folder takes the slot after it, which picks its icon and fill.
                        HomeFolderCard(
                            name: String(localized: "folders_all_notes_label"),
                            count: allNotesCount,
                            slot: 0,
                            selected: selectedFolderID == nil,
                            identifier: "home_all_notes_card",
                            action: { onSelectFolder(nil) }
                        )
                        ForEach(Array(folders.enumerated()), id: \.element.id) { index, folder in
                            HomeFolderCard(
                                name: folder.name,
                                count: folder.noteCount,
                                slot: index + 1,
                                selected: selectedFolderID == folder.id,
                                identifier: "home_folder_card",
                                action: { onSelectFolder(folder.id) }
                            )
                        }
                    }
                }
            }
        }
    }
    private static let cardColors = [AppColors.purple, Color.white, AppColors.mint, AppColors.yellow]
    private static let noteCardMinHeights: [CGFloat] = [187, 129, 131, 165]
    private func noteGrid(_ items: [NoteTitleItem]) -> some View {
        let indexed = Array(items.enumerated())
        return HStack(alignment: .top, spacing: 10) {
            noteColumn(indexed.filter { $0.offset.isMultiple(of: 2) })
            noteColumn(indexed.filter { !$0.offset.isMultiple(of: 2) })
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("notes_title_list")
        // The grid marker exposes the grid bounds separately from its accessible cards.
        .background { Color.clear.accessibilityElement().accessibilityIdentifier("notes_title_grid") }
    }
    private func noteColumn(_ entries: [(offset: Int, element: NoteTitleItem)]) -> some View {
        VStack(spacing: 10) {
            ForEach(entries, id: \.element.id) { entry in
                HStack(alignment: .top, spacing: 4) {
                    Button { searchFocused = false; onOpenNote(entry.element.id) } label: {
                    VStack(alignment: .leading, spacing: 8) {
                        Text(entry.element.title)
                            .font(.system(size: 15))
                            .lineSpacing(2)
                            .foregroundStyle(ThemeColors.textPrimary)
                        if let body = entry.element.body,
                           !body.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                            Text(body)
                                .font(.system(size: 13))
                                .lineSpacing(2)
                                .foregroundStyle(ThemeColors.textSecondary)
                                .lineLimit(3)
                                .accessibilityIdentifier("notes_body_excerpt")
                        }
                    }
                    .frame(maxWidth: .infinity, minHeight: 48, alignment: .topLeading)
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("home_note_open")
                    Button {
                        // Opening the item sheet closes the search keyboard first.
                        searchFocused = false
                        onOpenNoteOptions(entry.element.id)
                    } label: {
                        Image(systemName: "ellipsis")
                            .frame(width: 48, height: 48)
                            .foregroundStyle(ThemeColors.textSecondary)
                    }
                    .buttonStyle(.plain)
                    .disabled(localDraftIDs.contains(entry.element.id))
                    .accessibilityLabel(String(localized: "home_note_options_button_label"))
                    .accessibilityIdentifier("home_note_options_button")
                }
                .padding(14)
                .frame(
                    minHeight: Self.noteCardMinHeights[entry.offset % Self.noteCardMinHeights.count],
                    alignment: .topLeading
                )
                .background(
                    Self.cardColors[entry.offset % Self.cardColors.count],
                    in: RoundedRectangle(cornerRadius: 18)
                )
                .accessibilityElement(children: .contain)
                .accessibilityIdentifier("notes_title_item")
            }
        }
        .frame(maxWidth: .infinity)
    }

    private var loadingStatus: some View {
        VStack(spacing: 12) {
            StatusProgressView(diameter: 24, identifier: "notes_load_progress")
            Text("home_loading_status_label")
                .font(.system(size: 14))
                .foregroundStyle(ThemeColors.textPrimary)
                .frame(height: 18)
        }
        .accessibilityElement(children: .contain)
        .accessibilityAddTraits(.updatesFrequently)
    }

    private var emptyStatus: some View {
        Text("home_empty_message_label")
            .font(.system(size: 14))
            .foregroundStyle(ThemeColors.textPrimary)
            .accessibilityIdentifier("notes_empty_message")
    }

    private var errorStatus: some View {
        VStack(spacing: 12) {
            Text("home_error_message_label")
                .font(.system(size: 14))
                .foregroundStyle(ThemeColors.textPrimary)
                .multilineTextAlignment(.center)
                .frame(height: 18)
                .accessibilityIdentifier("notes_load_error")
            Button(action: onRetry) {
                Text("home_retry_button_label")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(ThemeColors.onPrimary)
                    .frame(width: 96, height: 48)
                    .background(ThemeColors.primary, in: RoundedRectangle(cornerRadius: 14))
            }
            .accessibilityIdentifier("home_retry")
        }
    }
}

/// The search field input, the floating add button and the notes heading.
private extension HomeContent {
    var searchInput: SearchInput {
        SearchInput(
            text: Binding(get: { searchQuery }, set: onSearchQueryChange),
            focus: $searchFocused,
            fieldIdentifier: "home_search_field",
            clearIdentifier: "home_search_clear"
        )
    }

    var floatingAdd: some View {
        Button(action: onNewNote) {
        Image(systemName: "plus")
            .font(.system(size: 26))
            .foregroundStyle(.white)
            .frame(width: 56, height: 56)
            .background(ThemeColors.primary, in: RoundedRectangle(cornerRadius: 18))
        }
            .accessibilityLabel(Text("folders_new_note_option_label"))
            .accessibilityIdentifier("home_floating_add")
            .padding(.trailing, 16)
            .padding(.bottom, 19)
    }

    var notesHeading: String {
        guard let selectedFolderName else { return String(localized: "home_notes_heading_label") }
        let format = String(localized: "home_notes_in_folder_heading_label")
        return String.localizedStringWithFormat(format, selectedFolderName)
    }
}

private struct HomeFolderCard: View {
    let name: String
    let count: Int
    /// Position in the strip, which picks the icon and its color.
    let slot: Int
    let selected: Bool
    let identifier: String
    let action: () -> Void

    private static let icons = ["book.closed", "lightbulb", "star", "heart"]
    private static let iconColors = [
        AppColors.iconNotebook, AppColors.iconNote, AppColors.iconStar, AppColors.iconFolder
    ]

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Image(systemName: Self.icons[slot % Self.icons.count])
                .font(.system(size: 16))
                .foregroundStyle(Self.iconColors[slot % Self.iconColors.count])
                .frame(width: 36, height: 36)
                .background(.white, in: RoundedRectangle(cornerRadius: 12))
                .frame(maxWidth: .infinity)
                .padding(.bottom, 6)
            Text(name)
                .font(.system(size: 15))
                .lineLimit(1)
                .truncationMode(.tail)
            FolderPreviewCountLabel(count: count)
        }
        .padding(.horizontal, 16)
        .padding(.top, 12)
        .padding(.bottom, 12)
        .frame(width: 96, height: 103, alignment: .topLeading)
        .background(selected ? AppColors.mint : AppColors.gray, in: RoundedRectangle(cornerRadius: 18))
        .overlay {
            if selected {
                RoundedRectangle(cornerRadius: 18).strokeBorder(AppColors.mintStroke, lineWidth: 2)
            }
        }
        .contentShape(RoundedRectangle(cornerRadius: 18))
        .onTapGesture(perform: action)
        .accessibilityElement(children: .contain)
        .accessibilityAddTraits(selected ? [.isButton, .isSelected] : .isButton)
        .accessibilityIdentifier(identifier)
    }
}

private struct FolderPreviewCountLabel: View {
    @Environment(\.locale) private var locale
    let count: Int

    private var exactLabel: String {
        guard count >= 1_000 else {
            return String.localizedStringWithFormat(String(localized: "home_folder_note_count"), count)
        }
        let exactNumber = count.formatted(.number.locale(locale))
        return String.localizedStringWithFormat(
            String(localized: "home_folder_note_count_accessibility_large"), exactNumber
        )
    }

    private var visibleLabel: String {
        guard count >= 1_000 else { return exactLabel }
        let compact = count.formatted(
            .number.locale(locale).notation(.compactName).precision(.fractionLength(0...1))
        )
        return String.localizedStringWithFormat(String(localized: "home_folder_note_count_compact"), compact)
    }

    var body: some View {
        Text(visibleLabel)
            .font(.system(size: 12))
            .foregroundStyle(ThemeColors.textPrimary)
            .lineLimit(1)
            .truncationMode(.tail)
            .accessibilityIdentifier("home_folder_note_count")
            .accessibilityValue(exactLabel)
    }
}
