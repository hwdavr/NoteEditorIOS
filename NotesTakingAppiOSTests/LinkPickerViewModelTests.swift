import Foundation
import Testing
@testable import NotesTakingAppiOS

@MainActor
struct LinkPickerViewModelTests {
    private let identity = SessionIdentity(subject: "fixture|link-picker", generation: UUID())

    private func note(_ id: String, _ title: String?, _ body: String? = nil) -> NoteTitle {
        NoteTitle(id: id, title: title, body: body)!
    }

    private var notes: [NoteTitle] {
        [note("current", "Meeting notes"), note("a", "Release plan", "Freeze on Friday"),
         note("b", "Itinerary", "Plan the café visit"), note("c", nil, "Call the clinic")]
    }

    private func picker(
        _ outcomes: [NoteTitleRepositoryDouble.Outcome], onSessionEnded: @escaping () -> Void = {}
    ) -> LinkPickerViewModel {
        LinkPickerViewModel(
            currentNoteId: "current", currentTitle: "Meeting notes",
            loadCandidates: LoadLinkCandidates(repository: NoteTitleRepositoryDouble(outcomes), identity: identity),
            onSessionEnded: onSessionEnded
        )
    }

    private func matches(_ model: LinkPickerViewModel) -> [String] {
        guard case .ready(let matches, _) = model.candidates else { return [] }
        return matches.map(\.id)
    }

    /// note-editor#AC-006
    @Test func theCurrentNoteIsNotACandidate() async {
        let model = picker([.titles(notes)])
        #expect(model.candidates == .loading)
        await model.load()
        #expect(matches(model) == ["a", "b", "c"])
    }

    /// note-editor#AC-125
    @Test func theQueryMatchesTitleAndTextIgnoringCaseAndAccents() async {
        let model = picker([.titles(notes)])
        await model.load()
        model.search("PLAN")
        #expect(matches(model) == ["a", "b"])
        model.search("cafe")
        #expect(matches(model) == ["b"])
        model.search("zebra")
        #expect(model.candidates == .ready(matches: [], none: false))
        model.search("")
        #expect(matches(model) == ["a", "b", "c"])
    }

    /// note-editor#AC-126
    @Test func anAccountWithNoOtherNoteHasNothingToLinkTo() async {
        let model = picker([.titles([note("current", "Meeting notes")])])
        await model.load()
        #expect(model.candidates == .ready(matches: [], none: true))
    }

    /// note-editor#AC-126
    @Test func aFailedLoadCanBeRetriedAndKeepsTheQuery() async {
        let model = picker([.failure(.unavailable), .titles(notes)])
        await model.load()
        #expect(model.candidates == .failed)
        model.search("release")
        await model.load()
        #expect(matches(model) == ["a"])
        #expect(model.query == "release")
    }

    /// note-editor#AC-126
    @Test func anEndedSessionLeavesTheEditor() async {
        var ended = 0
        let model = picker([.failure(.sessionEnded)], onSessionEnded: { ended += 1 })
        await model.load()
        #expect(ended == 1)
    }
}
