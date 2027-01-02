import Foundation
import Testing
@testable import NotesTakingAppiOS

/// A lookup the test answers when it likes, even after the app has stopped waiting.
private final class ControlledLookup: PageDetailsLookup, @unchecked Sendable {
    private let lock = NSLock()
    private var asked: [String] = []
    private let answer = FirstAnswer<PageDetails?>()
    private var returned = false

    var addresses: [String] { lock.withLock { asked } }
    var hasReturned: Bool { lock.withLock { returned } }

    func give(_ details: PageDetails?) { answer.give(details) }

    func details(for address: String) async -> PageDetails? {
        lock.withLock { asked.append(address) }
        let details = await answer.value()
        lock.withLock { returned = true }
        return details
    }
}

/// A lookup that answers at once with what the shipped reader finds in `html`, or with nothing.
private struct ReadingLookup: PageDetailsLookup {
    let html: String?

    func details(for address: String) async -> PageDetails? {
        guard let html else { return nil }
        var reader = PageHeadReader()
        reader.read(Array(html.unicodeScalars))
        return reader.details
    }
}

/// Stands in for the clock: the deadline passes when the test says so.
private final class VirtualClock: @unchecked Sendable {
    private let lock = NSLock()
    private var waits: [Duration] = []
    private let passed = FirstAnswer<Bool>()

    var requested: [Duration] { lock.withLock { waits } }

    func pass() { passed.give(true) }

    func wait(_ duration: Duration) async {
        lock.withLock { waits.append(duration) }
        _ = await passed.value()
    }
}

/// Save with a page lookup behind it: what is committed, once, and when nothing is.
@MainActor
struct NoteEditorBookmarkLookupTests {
    private static let line = #"{"id":"p1","type":"paragraph","children":[{"text":"one","marks":[]}],"checked":false}"#
    private static let bookmark = #"{"id":"b1","type":"web_bookmark","url":"https://guide.example/a","#
        + #""description":"A short guide","children":[{"text":"Guide"}],"checked":false}"#
    private static let address = "https://guide.example/a"

    private func useCase(_ lookup: any PageDetailsLookup, _ clock: VirtualClock) -> LookUpPageDetails {
        LookUpPageDetails(lookup: lookup, wait: { await clock.wait($0) })
    }

    private func submit(_ model: EditorViewModel, _ address: String = address) {
        model.addBookmark()
        model.setBookmarkDraft(address)
        model.saveBookmark()
    }

    private func cards(_ model: EditorViewModel) -> [String] {
        model.state.body.codes.compactMap { range in
            range.bookmark.map { "\($0.title)|\($0.description ?? "-")|\(model.state.body.codeText(range))" }
        }
    }

    private struct PageCase {
        let name: String
        let html: String?
        let title: String?
        let description: String?
    }

    /// TC-US-2-01. web-bookmarks#AC-003
    @Test func aPageWithNothingUsableSavesTheHostAndUsableTextIsKept() async throws {
        let scenario = try SharedScenario.load("web-bookmarks-page-details.json")
        var cases = try #require(scenario.json["cases"] as? [[String: Any]]).map {
            PageCase(name: $0["name"] as? String ?? "", html: $0["html"] as? String,
                     title: $0["title"] as? String, description: $0["description"] as? String)
        }
        cases.append(PageCase(name: "the lookup failed", html: nil, title: nil, description: nil))
        #expect(cases.count > 40)

        for item in cases {
            let model = try await makeBookmarkEditor(
                [Self.line], pageDetails: LookUpPageDetails(lookup: ReadingLookup(html: item.html))
            )
            submit(model)
            try await eventually { model.state.bookmarkSession == nil }

            let expected = "\(item.title ?? "guide.example")|\(item.description ?? "")|\(Self.address)"
            #expect(cards(model) == [expected], "\(item.name)")
        }
    }

    /// TC-US-2-02. web-bookmarks#AC-004
    @Test func anUnchangedAddressKeepsItsDetailsWithoutALookupOrAStep() async throws {
        let lookup = ControlledLookup()
        let model = try await makeBookmarkEditor(
            [Self.bookmark], pageDetails: useCase(lookup, VirtualClock())
        )

        model.editBookmark("b1")
        model.setBookmarkDraft("  \(Self.address) ")
        model.saveBookmark()

        #expect(model.state.bookmarkSession == nil && !model.canUndo)
        #expect(cards(model) == ["Guide|A short guide|\(Self.address)"])
        #expect(lookup.addresses.isEmpty)
    }

    /// An HTTP address is never looked up, and is committed at once. web-bookmarks#AC-014
    /// web-bookmarks-destinations.json lists the other destinations that are never contacted.
    @Test func anHTTPAddressIsSavedAtOnce() async throws {
        _ = try SharedScenario.load("web-bookmarks-destinations.json")
        let lookup = ControlledLookup()
        let model = try await makeBookmarkEditor([Self.line], pageDetails: useCase(lookup, VirtualClock()))

        submit(model, "http://guide.example/a")

        #expect(cards(model) == ["guide.example||http://guide.example/a"] && lookup.addresses.isEmpty)
    }

    /// TC-US-2-03. web-bookmarks#AC-015
    @Test func theWaitEndsAtThreeSecondsAndSavesTheHost() async throws {
        let lookup = ControlledLookup()
        let clock = VirtualClock()
        let model = try await makeBookmarkEditor([Self.line], pageDetails: useCase(lookup, clock))

        submit(model)
        try await eventually { !clock.requested.isEmpty && !lookup.addresses.isEmpty }
        #expect(clock.requested == [.seconds(3)])
        #expect(model.addressSession?.isLookingUp == true && cards(model).isEmpty)

        clock.pass()
        try await eventually { model.state.bookmarkSession == nil }

        #expect(cards(model) == ["guide.example||\(Self.address)"])
        lookup.give(nil)
    }

    /// TC-US-2-04. web-bookmarks#AC-017
    @Test func aResultAfterTheDeadlineCancelOrEndOfTheSessionChangesNothing() async throws {
        let late = PageDetails(title: "Late", description: "Late")

        let timedOut = ControlledLookup()
        let clock = VirtualClock()
        let first = try await makeBookmarkEditor([Self.line], pageDetails: useCase(timedOut, clock))
        submit(first)
        clock.pass()
        try await eventually { first.state.bookmarkSession == nil }
        timedOut.give(late)
        try await eventually { timedOut.hasReturned }
        #expect(cards(first) == ["guide.example||\(Self.address)"])

        let cancelled = ControlledLookup()
        let second = try await makeBookmarkEditor([Self.bookmark], pageDetails: useCase(cancelled, VirtualClock()))
        second.editBookmark("b1")
        second.setBookmarkDraft("https://guide.example/changed")
        second.saveBookmark()
        try await eventually { !cancelled.addresses.isEmpty }
        second.cancelBookmark()
        cancelled.give(late)
        try await eventually { cancelled.hasReturned }
        await Task.yield()
        #expect(cards(second) == ["Guide|A short guide|\(Self.address)"] && !second.canUndo)
        #expect(second.state.bookmarkSession == nil)

        let lost = ControlledLookup()
        var ended = 0
        let third = try await makeBookmarkEditor(
            [Self.line], pageDetails: useCase(lost, VirtualClock()), onSessionEnded: { ended += 1 }
        )
        submit(third)
        try await eventually { !lost.addresses.isEmpty }
        third.endSession()
        lost.give(late)
        try await eventually { lost.hasReturned }
        await Task.yield()
        #expect(ended == 1 && cards(third).isEmpty && !third.canUndo)
        // The screen that comes back shows the unfinished address and does not start the lookup again.
        #expect(third.addressSession?.draft == Self.address && third.addressSession?.isLookingUp == false)
        #expect(lost.addresses.count == 1)
    }

    /// TC-US-2-05. web-bookmarks#AC-025
    @Test func savingAgainDuringTheWaitMakesOneLookupAndOneEdit() async throws {
        let lookup = ControlledLookup()
        let model = try await makeBookmarkEditor([Self.line], pageDetails: useCase(lookup, VirtualClock()))

        submit(model)
        model.saveBookmark()
        model.setBookmarkDraft("https://other.example/b")
        model.saveBookmark()
        try await eventually { !lookup.addresses.isEmpty }
        #expect(model.addressSession?.draft == Self.address)
        lookup.give(PageDetails(title: "Field notes", description: "A short guide"))
        try await eventually { model.state.bookmarkSession == nil }

        #expect(lookup.addresses == [Self.address])
        #expect(cards(model) == ["Field notes|A short guide|\(Self.address)"])
        model.undo()
        #expect(cards(model).isEmpty && !model.canUndo)
    }

    /// TC-US-2-06. web-bookmarks#AC-032
    @Test func accessLostDuringTheWaitCommitsNothing() async throws {
        let lookup = ControlledLookup()
        let drafts = NECovDraftRepository()
        let model = try await makeBookmarkEditor(
            [Self.line], drafts: drafts, pageDetails: useCase(lookup, VirtualClock())
        )
        submit(model)
        try await eventually { !lookup.addresses.isEmpty }

        model.showConflict()
        lookup.give(PageDetails(title: "Field notes", description: nil))
        try await eventually { lookup.hasReturned }
        await Task.yield()
        await model.flush()

        #expect(cards(model).isEmpty && !model.canUndo && model.addressSession == nil)
        #expect(await drafts.persistCount == 0)

        // A screen that is leaving takes no result either.
        let other = ControlledLookup()
        let leaving = try await makeBookmarkEditor([Self.line], pageDetails: useCase(other, VirtualClock()))
        submit(leaving)
        try await eventually { !other.addresses.isEmpty }
        leaving.leave()
        other.give(PageDetails(title: "Field notes", description: nil))
        try await eventually { leaving.state.bookmarkSession?.isLookingUp != true }
        #expect(cards(leaving).isEmpty)
    }

    /// The use case itself: a caller that gives up is answered at once. web-bookmarks#AC-017
    /// web-bookmarks-page-details.json covers what a finished lookup returns.
    @Test func givingUpDoesNotWaitForTheLookup() async throws {
        _ = try SharedScenario.load("web-bookmarks-page-details.json")
        let lookup = ControlledLookup()
        let search = useCase(lookup, VirtualClock())
        let waiting = Task { await search(Self.address) }
        try await eventually { !lookup.addresses.isEmpty }

        waiting.cancel()

        #expect(await waiting.value == nil && !lookup.hasReturned)
        #expect(await search("http://guide.example") == nil)
        lookup.give(nil)
    }
}
