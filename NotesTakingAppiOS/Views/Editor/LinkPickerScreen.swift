import SwiftUI

struct LinkPickerCallbacks {
    let back: () -> Void
    let search: (String) -> Void
    let retry: () -> Void
    let pick: (NoteTitle) -> Void
}

/// Loads the candidates while the picker is on screen.
struct LinkPickerScreen: View {
    let model: LinkPickerViewModel
    let onBack: () -> Void
    let onPick: (NoteTitle) -> Void
    @State private var attempt = 0

    var body: some View {
        LinkPickerContent(
            candidates: model.candidates,
            query: model.query,
            currentTitle: model.currentTitle,
            callbacks: LinkPickerCallbacks(
                back: onBack, search: model.search, retry: { attempt += 1 }, pick: onPick
            )
        )
        .task(id: attempt) { await model.load() }
    }
}

/// The full-screen choice of a note to link to: the header of the Move to picker, the search field and the All
/// Notes cards.
struct LinkPickerContent: View {
    let candidates: LinkCandidates
    let query: String
    let currentTitle: String
    let callbacks: LinkPickerCallbacks
    @FocusState private var searchFocused: Bool

    var body: some View {
        VStack(spacing: 0) {
            header
            SearchField(input: searchInput, minHeight: 37, placeholder: "link_picker_search_placeholder")
                .padding(.horizontal, 16)
            content.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            if candidates == .failed { retryButton }
        }
        .padding(.top, DesignChrome.statusBarHeight)
        .ignoresSafeArea(.container, edges: .vertical)
        .background(ThemeColors.background)
        .foregroundStyle(ThemeColors.textPrimary)
        // The picker is not a navigation push, so the system back gestures are provided here.
        .gesture(DragGesture(minimumDistance: 24).onEnded { value in
            if value.startLocation.x < 24, value.translation.width > 60 { callbacks.back() }
        })
        .accessibilityAction(.escape, callbacks.back)
    }

    private var header: some View {
        HStack(spacing: 4) {
            Button(action: callbacks.back) {
                Image(systemName: "chevron.left").font(.system(size: 19, weight: .medium))
                    .frame(width: 48, height: 48)
                    .contentShape(Rectangle())
            }
            .accessibilityLabel(Text("link_picker_back_label"))
            .accessibilityIdentifier("link_picker_back")
            VStack(alignment: .leading, spacing: 0) {
                Text("link_picker_title").font(.system(size: 18, weight: .semibold))
                    .accessibilityAddTraits(.isHeader)
                Text(currentTitle.isEmpty ? String(localized: "home_untitled_note_label") : currentTitle)
                    .font(.system(size: 13)).foregroundStyle(AppColors.secondary).lineLimit(1)
            }
            Spacer(minLength: 0)
        }
        .padding(.leading, 4)
        .padding(.trailing, 16)
        .padding(.top, 8)
        .padding(.bottom, 12)
    }

    private var searchInput: SearchInput {
        SearchInput(
            text: Binding(get: { query }, set: callbacks.search),
            focus: $searchFocused,
            fieldIdentifier: "link_picker_search",
            clearIdentifier: "link_picker_search_clear"
        )
    }

    @ViewBuilder private var content: some View {
        switch candidates {
        case .loading:
            centered {
                VStack(spacing: 12) {
                    StatusProgressView(diameter: 18, identifier: "link_picker_loading",
                                       label: "link_picker_loading_label")
                    message("link_picker_loading_label", color: AppColors.secondary)
                }
            }
        case .failed:
            centered { message("link_picker_error_message", color: ThemeColors.error) }
        case .ready(_, true):
            centered { message("link_picker_empty_message", color: AppColors.secondary) }
        case .ready(let matches, false) where matches.isEmpty:
            centered { message("link_picker_no_matches_message", color: AppColors.secondary) }
        case .ready(let matches, false):
            list(matches)
        }
    }

    /// A state message sits in the middle of the space left below the search field and above Retry or the keyboard.
    private func centered(@ViewBuilder _ state: () -> some View) -> some View {
        state().frame(maxHeight: .infinity)
    }

    private func list(_ notes: [NoteTitle]) -> some View {
        ScrollView {
            LazyVStack(spacing: 8) {
                ForEach(notes) { note in
                    Button { callbacks.pick(note) } label: {
                        NoteCard(title: note.title, preview: preview(note),
                                 previewIdentifier: "link_picker_note_preview")
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("link_picker_note")
                }
            }
            .padding(EdgeInsets(top: 12, leading: 16, bottom: 16, trailing: 16))
        }
        .scrollDismissesKeyboard(.immediately)
    }

    private func preview(_ note: NoteTitle) -> String? {
        guard let body = note.body, !body.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return nil }
        return body
    }

    private func message(_ key: LocalizedStringKey, color: Color) -> some View {
        Text(key)
            .font(.system(size: 12))
            .foregroundStyle(color)
            .multilineTextAlignment(.center)
            .padding(.horizontal, 20)
            .accessibilityIdentifier("link_picker_message")
    }

    private var retryButton: some View {
        Button(action: callbacks.retry) {
            Text("link_picker_retry_label")
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(ThemeColors.onPrimary)
                .frame(maxWidth: .infinity, minHeight: 50)
                .background(ThemeColors.primary, in: RoundedRectangle(cornerRadius: 14))
        }
        .accessibilityIdentifier("link_picker_retry")
        .padding(EdgeInsets(top: 0, leading: 16, bottom: 24, trailing: 16))
    }
}
