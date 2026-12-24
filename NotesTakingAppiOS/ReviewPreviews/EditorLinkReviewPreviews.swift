#if DEBUG
import SwiftUI

// Review captures for note links (UI_contract.md of note-editor-links, the states without a keyboard). The keyboard
// states are captured by EditorLinkReviewCaptureTests.

/// The notes of the fixture links-all, or a list that never arrives or cannot be loaded.
private struct LinkReviewNotes: NoteTitleRepository {
    enum Mode: Sendable { case all, none, loading, failing }

    let mode: Mode

    private static let notes: [(String?, String)] = [
        ("Hong Kong Itinerary",
         "Day 1: arrive at HKG, check in at Central, evening walk along the Victoria Harbour promenade."),
        ("Quarterly roadmap",
         "Q3 goals: ship note links and search, then offline drafts and sharing before the end of September."),
        ("Release plan",
         "Freeze on Friday. QA sign-off before the store submission, then a staged rollout next week."),
        ("Travel budget",
         "Flights 4,200, hotel for three nights, transit pass and a day trip to Macau if the weather holds."),
        (nil, "Call the clinic about the appointment next week.")
    ]

    func loadTitles(for identity: SessionIdentity) async throws -> [NoteTitle] {
        try await loadHome(for: identity).titles
    }

    func loadHome(for identity: SessionIdentity) async throws -> HomePreview {
        switch mode {
        case .all: break
        case .none: return HomePreview(folders: [], titles: [])
        case .loading: try await Task.sleep(for: .seconds(3600))
        case .failing: throw EditorNoteError.unavailable
        }
        let titles = Self.notes.enumerated().compactMap { index, note in
            NoteTitle(id: "linked-\(index)", title: note.0, body: note.1)
        }
        return HomePreview(folders: [], titles: titles)
    }
}

@MainActor private func linkPickerReview(_ mode: LinkReviewNotes.Mode) -> some View {
    let identity = SessionIdentity(subject: "review", generation: UUID())
    let model = LinkPickerViewModel(
        currentNoteId: "review-note", currentTitle: "Meeting notes",
        loadCandidates: LoadLinkCandidates(repository: LinkReviewNotes(mode: mode), identity: identity)
    )
    return LinkPickerScreen(model: model, onBack: {}, onPick: { _ in })
}

private extension EditorReviewFixture {
    /// A saved note that links to another one.
    static let linked = EditorReviewFixture(
        body: "See Quarterly roadmap for dates.",
        bodyLinks: [LinkSpan(start: 4, end: 21, targetId: "roadmap")],
        loadFailure: .notFound
    )
}

#Preview("link-picker-results") { linkPickerReview(.all) }
#Preview("link-picker-loading") { linkPickerReview(.loading).environment(\.reviewStaticProgress, true) }
#Preview("link-picker-empty") { linkPickerReview(.none) }
#Preview("link-picker-failed") { linkPickerReview(.failing) }
#Preview("editor-link-ready") { editorReview(.linked) }
#Preview("editor-link-unavailable") { editorReview(.linked) { await $0.openLink("roadmap") } }
#endif
