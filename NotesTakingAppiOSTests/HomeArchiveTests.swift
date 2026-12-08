import Foundation
import Testing
@testable import NotesTakingAppiOS

/// Records each archive request and answers with the scripted `handler`; the default answer is a failed archive.
final class NoteArchiverDouble: NoteArchiving, @unchecked Sendable {
    private let lock = NSLock()
    private var recorded: [String] = []
    var handler: @Sendable (NoteTitle) async throws -> NoteArchiveOutcome = { _ in .failed }

    var calls: [String] { lock.withLock { recorded } }

    func archive(_ note: NoteTitle, for identity: SessionIdentity) async throws -> NoteArchiveOutcome {
        lock.withLock { recorded.append(note.id) }
        return try await handler(note)
    }
}

/// Keeps the session-ended callbacks the model reports.
final class EndedSessionBox: @unchecked Sendable {
    private let lock = NSLock()
    private var identities: [SessionIdentity] = []

    var count: Int { lock.withLock { identities.count } }

    func record(_ identity: SessionIdentity) { lock.withLock { identities.append(identity) } }
}

/// Yields until the archive request has answered, without sleeping.
@MainActor
func settleArchive(_ model: HomeViewModel) async {
    for _ in 0..<10_000 {
        guard case .archiving? = model.noteAction else { return }
        await Task.yield()
    }
}

/// Archive on the Home model: the note leaves Home only after a merged answer, a failure keeps it, and the sheet
/// cannot be dismissed while its request is in flight.
@MainActor
struct HomeArchiveTests {
    let identity = SessionIdentity(subject: "fixture|account-one", generation: UUID())

    private func note(_ id: String, folders: Set<String> = [], editable: Bool = true) throws -> NoteTitle {
        try #require(NoteTitle(
            id: id,
            title: id.capitalized,
            body: "body \(id)",
            folderIds: folders,
            version: 3,
            editable: editable
        ))
    }

    private func loadedModel(
        titles: [NoteTitle],
        folders: [FolderPreview] = [],
        archiver: NoteArchiverDouble,
        ended: EndedSessionBox = EndedSessionBox()
    ) async -> HomeViewModel {
        let repository = NoteTitleRepositoryDouble([.preview(HomePreview(folders: folders, titles: titles))])
        let model = HomeViewModel(
            identity: identity,
            repository: repository,
            archiver: archiver,
            onSessionEnded: { ended.record($0) }
        )
        model.loadIfNeeded()
        await settle(model)
        return model
    }

    @Test func archiveMergedRemovesTheNoteAndLowersFolderCounts() async throws {
        let archiver = NoteArchiverDouble()
        archiver.handler = { .archived(noteID: $0.id) }
        let filed = try note("filed", folders: ["work"])
        let loose = try note("loose")
        let model = await loadedModel(
            titles: [filed, loose],
            folders: [FolderPreview(id: "work", name: "Work", updatedAt: Date(), noteCount: 1)],
            archiver: archiver
        )

        model.openNoteOptions("filed")
        model.archiveNote()
        await settleArchive(model)

        #expect(archiver.calls == ["filed"])
        #expect(model.noteAction == nil)
        let remaining = NoteTitleItem(id: "loose", title: "Loose", body: "body loose", editable: true)
        #expect(model.state == .loaded([remaining]))
        #expect(model.allNotesCount == 1)
        #expect(model.folders.first?.noteCount == 0)
    }

    @Test func archiveFailureKeepsTheNoteAndShowsTheError() async throws {
        let archiver = NoteArchiverDouble()
        archiver.handler = { _ in .failed }
        let model = await loadedModel(titles: [try note("filed"), try note("loose")], archiver: archiver)

        model.openNoteOptions("filed")
        model.archiveNote()
        await settleArchive(model)

        #expect(model.noteAction == .archiveFailed)
        #expect(model.allNotesCount == 2)
        // The sheet closing after a failed answer reports a dismissal; it must not clear the error.
        model.dismissNoteOptions()
        #expect(model.noteAction == .archiveFailed)
        model.dismissArchiveFailure()
        #expect(model.noteAction == nil)
    }

    @Test func unavailableArchiveShowsTheErrorWithoutArchiving() async throws {
        let archiver = NoteArchiverDouble()
        archiver.handler = { _ in throw NoteTitleError.unavailable }
        let model = await loadedModel(titles: [try note("filed")], archiver: archiver)

        model.openNoteOptions("filed")
        model.archiveNote()
        await settleArchive(model)

        #expect(model.noteAction == .archiveFailed)
        #expect(model.allNotesCount == 1)
    }

    @Test func dismissAndSecondArchiveAreIgnoredWhileInFlight() async throws {
        let archiver = NoteArchiverDouble()
        let (answers, release) = AsyncStream<Void>.makeStream()
        archiver.handler = { note in
            for await _ in answers { break }
            return .archived(noteID: note.id)
        }
        let model = await loadedModel(titles: [try note("filed"), try note("loose")], archiver: archiver)

        model.openNoteOptions("filed")
        model.archiveNote()
        let inFlight = NoteTitleItem(id: "filed", title: "Filed", body: "body filed", editable: true)
        #expect(model.noteAction == .archiving(inFlight))

        for _ in 0..<10_000 where archiver.calls.isEmpty {
            await Task.yield()
        }
        model.dismissNoteOptions()
        model.archiveNote()
        #expect(model.noteAction == .archiving(inFlight))
        #expect(archiver.calls == ["filed"])

        release.yield(())
        await settleArchive(model)
        #expect(model.noteAction == nil)
        #expect(model.allNotesCount == 1)
    }

    @Test func dismissingTheOptionsLeavesHomeUnchanged() async throws {
        let archiver = NoteArchiverDouble()
        let model = await loadedModel(titles: [try note("filed")], archiver: archiver)
        let before = model.state

        model.openNoteOptions("filed")
        model.dismissNoteOptions()

        #expect(model.noteAction == nil)
        #expect(model.state == before)
        #expect(archiver.calls.isEmpty)
    }

    @Test func readOnlyNoteOpensItsOptionsButSendsNothing() async throws {
        let archiver = NoteArchiverDouble()
        let model = await loadedModel(titles: [try note("filed", editable: false)], archiver: archiver)

        model.openNoteOptions("filed")
        model.archiveNote()

        #expect(model.noteAction == .options(NoteTitleItem(id: "filed", title: "Filed", body: "body filed")))
        #expect(archiver.calls.isEmpty)
    }

    @Test func endedSessionDropsTheSheetAndReportsTheSession() async throws {
        let archiver = NoteArchiverDouble()
        archiver.handler = { _ in throw NoteTitleError.sessionEnded }
        let ended = EndedSessionBox()
        let model = await loadedModel(titles: [try note("filed")], archiver: archiver, ended: ended)

        model.openNoteOptions("filed")
        model.archiveNote()
        await settleArchive(model)

        #expect(model.noteAction == nil)
        #expect(ended.count == 1)
    }

    @Test func unknownNoteOpensNothing() async throws {
        let model = await loadedModel(titles: [try note("filed")], archiver: NoteArchiverDouble())

        model.openNoteOptions("missing")

        #expect(model.noteAction == nil)
    }
}
