#if DEBUG
import SwiftUI

// Review captures for the note editor conformance review (UI_contract.md states UI-01 to UI-30). Each preview renders
// the production EditorScreen over deterministic doubles, pushed as in the shipped app, and reaches its state through
// the view model's own methods.

private enum ReviewText {
    static let title = "Meeting notes"
    static let shortBody = "Discuss roadmap for the next release."
    static let body = "\(shortBody) Confirm priorities and share the updated timeline."
    /// The body drawn behind the sheets and dialogs.
    static let sheetBody = "Discuss roadmap"
    /// The one note with all five marks, as in the formatting frames.
    static let formattedBody = """
        Discuss roadmap for the next release. Confirm priorities and share the updated timeline.
        Run release-check before shipping.
        """
    static let formattedMarks: [MarkSpan] = [
        ("roadmap", .bold), ("priorities", .italic), ("updated", .underline), ("timeline", .strikethrough),
        ("release-check", .code)
    ].compactMap { word, marks in
        guard let range = formattedBody.range(of: word) else { return nil }
        let start = formattedBody[..<range.lowerBound].utf16.count
        return MarkSpan(start: start, end: start + word.utf16.count, marks: marks)
    }
    static let draftBody = """
        Discuss launch timeline for the next release. Confirm priorities and share the updated plan.
        """
}

/// The one local draft of a preview, or a store that cannot read or write.
struct EditorReviewDrafts: EditorDraftRepository {
    enum Mode: Sendable { case ready, loadFails, writeFails }

    var mode = Mode.ready
    var draft: EditorDraft?

    func list(for identity: SessionIdentity) async throws -> [EditorDraftEntry] { [] }

    func load(id: String, for identity: SessionIdentity) async throws -> EditorDraft? {
        if mode == .loadFails { throw EditorDraftError.storageFailure }
        return draft
    }

    func persist(_ draft: EditorDraft, id: String, for identity: SessionIdentity) async throws {
        if mode == .writeFails { throw EditorDraftError.storageFailure }
    }

    func discard(id: String, generation: UInt64, for identity: SessionIdentity) async throws -> Bool { true }

    func archiveConflictDraft(id: String, for identity: SessionIdentity) async throws {}
}

/// The latest saved version of a conflicted note; `nil` fails to load.
private struct EditorReviewNotes: EditorNoteRepository {
    let latest: EditorNote?
    var failure = EditorNoteError.unavailable

    func load(id: String, for identity: SessionIdentity) async throws -> EditorNote {
        guard let latest else { throw failure }
        return latest
    }
}

/// Every save fails.
private struct EditorReviewSync: NoteSyncRepository {
    func create(id: String, _ snapshot: NoteSnapshot, for identity: SessionIdentity) async throws -> NoteSaveOutcome {
        throw EditorNoteError.unavailable
    }

    func save(
        id: String, _ snapshot: NoteSnapshot, expectedVersion: Int64, for identity: SessionIdentity
    ) async throws -> NoteSaveOutcome {
        throw EditorNoteError.unavailable
    }
}

struct EditorReviewFixture {
    var title = ReviewText.title
    var body = ReviewText.body
    var bodyMarks: [MarkSpan] = []
    var bodyFormulas: [FormulaElement] = []
    var bodyLinks: [LinkSpan] = []
    var bodyBlocks: [LineBlock] = []
    var loadFailure = EditorNoteError.unavailable
    var access = EditorInitialNote.Access.editable
    var isNew = false
    var isFavorite = false
    var parentId: String? = "personal"
    var drafts = EditorReviewDrafts()
    var latest: EditorNote?
    var savesFail = false
    var changes = ReviewMode.ready
    var folders = ReviewMode.ready
    var formulaService: any FormulaService = NativeFormulaService()

    var note: EditorInitialNote {
        EditorInitialNote(
            id: "review-note", title: title, body: body, access: access, isNew: isNew, isFavorite: isFavorite,
            version: isNew ? nil : 1, content: body, parentId: parentId, bodyMarks: bodyMarks,
            bodyFormulas: bodyFormulas, bodyLinks: bodyLinks, bodyBlocks: bodyBlocks
        )
    }

    /// An unsaved edit of the stored note; `conflict` marks it as refused by a newer saved version.
    static func draft(body: String, conflict: Bool = false) -> EditorReviewDrafts {
        let sync = DraftSync(version: 1, title: ReviewText.title, content: ReviewText.shortBody, conflict: conflict)
        return EditorReviewDrafts(draft: EditorDraft(title: ReviewText.title, body: body, generation: 1, sync: sync))
    }

    /// A new note whose first edit is stored on this device.
    static let newPending = EditorReviewFixture(
        title: "", body: "", isNew: true, parentId: nil,
        drafts: EditorReviewDrafts(draft: EditorDraft(title: "", body: ReviewText.shortBody, generation: 1))
    )

    /// A saved note carrying all five marks.
    static let formatted = EditorReviewFixture(body: ReviewText.formattedBody, bodyMarks: ReviewText.formattedMarks)

    /// A conflicted note whose kept draft carries the marks.
    static func conflictedFormatted() -> EditorReviewFixture {
        var fixture = conflicted()
        let sync = DraftSync(version: 1, title: ReviewText.title, content: ReviewText.shortBody, conflict: true)
        fixture.drafts = EditorReviewDrafts(draft: EditorDraft(
            title: ReviewText.title, styledBody: StyledText(text: ReviewText.formattedBody,
                                                            spans: ReviewText.formattedMarks),
            generation: 1, sync: sync
        ))
        return fixture
    }

    static func conflicted(latestLoads: Bool = true) -> EditorReviewFixture {
        var fixture = EditorReviewFixture(drafts: draft(body: ReviewText.draftBody, conflict: true))
        if latestLoads {
            fixture.latest = EditorNote(
                id: "review-note", title: ReviewText.title, rawContent: ReviewText.body, access: .full, version: 2
            )
        }
        return fixture
    }

    static func behindSheet(changes: ReviewMode = .ready) -> EditorReviewFixture {
        EditorReviewFixture(body: ReviewText.sheetBody, changes: changes)
    }

    @MainActor func model() -> EditorViewModel {
        let identity = SessionIdentity(subject: "review", generation: UUID())
        let notes = EditorReviewNotes(latest: latest, failure: loadFailure)
        let loader = LoadEditorNote(repository: notes, identity: identity)
        return EditorViewModel(
            note: note,
            drafts: EditorDraftUseCase(repository: drafts, identity: identity),
            send: savesFail
                ? SyncEditorNote(repository: EditorReviewSync(), load: loader, identity: identity) : nil,
            loader: loader,
            items: ItemActionsViewModel(
                identity: identity,
                changer: SheetReviewChanger(mode: changes),
                collections: SheetReviewCollections(mode: folders),
                onSessionEnded: { _ in }
            ),
            formulaService: formulaService, highlighter: JavaScriptCodeHighlighter(), onBack: {}
        )
    }
}

/// The screen as the shipped app presents it: pushed on a stack whose root hides its navigation bar.
private struct EditorReviewStack: View {
    let model: EditorViewModel

    var body: some View {
        NavigationStack {
            Color.clear
                .toolbar(.hidden, for: .navigationBar)
                .navigationDestination(isPresented: .constant(true)) { EditorScreen(model: model) }
        }
    }
}

/// `drive` runs once the screen has loaded the note.
@MainActor func editorReview(
    _ fixture: EditorReviewFixture = EditorReviewFixture(),
    drive: (@MainActor (EditorViewModel) async -> Void)? = nil
) -> some View {
    let model = fixture.model()
    if let drive {
        Task { @MainActor in
            while model.state.phase == .loading { await Task.yield() }
            await drive(model)
        }
    }
    return EditorReviewStack(model: model)
}

@MainActor private func editorPendingMoreReview(_ action: EditorViewModel.ManageAction) -> some View {
    editorReview(.behindSheet(changes: .pending)) {
        $0.showMore(true)
        $0.perform(action)
    }
}

@MainActor private func editorMoveReview(
    title: String = "Hong Kong Itinerary",
    parentId: String? = "personal",
    changes: ReviewMode = .ready,
    folders: ReviewMode = .ready,
    confirms: Bool = false
) -> some View {
    editorReview(EditorReviewFixture(title: title, parentId: parentId, changes: changes, folders: folders)) {
        $0.perform(.move)
        guard folders == .ready, let items = $0.items else { return }
        while items.move?.loading == true { await Task.yield() }
        items.select("work")
        if confirms { items.confirmMove() }
    }
}

@MainActor private func editorRenameReview(
    title: String = ReviewText.title,
    value: String? = nil,
    changes: ReviewMode = .ready,
    saves: Bool = false
) -> some View {
    editorReview(EditorReviewFixture(title: title, body: ReviewText.sheetBody, changes: changes)) {
        $0.perform(.rename)
        if let value { $0.items?.changeValue(value) }
        if saves { $0.items?.save() }
    }
}

// Set after the load: a draft store that never answers keeps Swiftshot from settling.
#Preview("editor-loading") { editorReview(EditorReviewFixture()) { $0.state.phase = .loading } }
#Preview("editor-ready") { editorReview() }
#Preview("editor-new") { editorReview(EditorReviewFixture(title: "", body: "", isNew: true, parentId: nil)) }
#Preview("editor-load-error") {
    editorReview(EditorReviewFixture(drafts: EditorReviewDrafts(mode: .loadFails)))
}
#Preview("editor-save-error") {
    editorReview(EditorReviewFixture(drafts: EditorReviewFixture.draft(body: ReviewText.body), savesFail: true))
}
#Preview("editor-readonly") { editorReview(EditorReviewFixture(access: .readOnly)) }
#Preview("editor-unsupported") {
    editorReview(EditorReviewFixture(access: .unsupported))
}
#Preview("editor-conflict") { editorReview(.conflicted()) }
#Preview("editor-conflict-draft") { editorReview(.conflicted()) { $0.viewDraft() } }
#Preview("editor-conflict-latest") { editorReview(.conflicted()) { $0.viewLatest() } }
#Preview("editor-conflict-error") { editorReview(.conflicted(latestLoads: false)) { $0.viewLatest() } }
#Preview("editor-more-sheet") { editorReview(.behindSheet()) { $0.showMore(true) } }
#Preview("editor-more-favorite") {
    editorReview(EditorReviewFixture(body: ReviewText.sheetBody, isFavorite: true)) { $0.showMore(true) }
}
#Preview("editor-more-guarded") {
    editorReview(EditorReviewFixture(drafts: EditorReviewFixture.draft(body: ReviewText.sheetBody))) {
        $0.showMore(true)
    }
}
#Preview("editor-more-favorite-pending") { editorPendingMoreReview(.favorite) }
#Preview("editor-more-archive-pending") { editorPendingMoreReview(.archive) }
#Preview("editor-more-favorite-error") {
    editorReview(.behindSheet(changes: .failing)) { $0.perform(.favorite) }
}
#Preview("editor-more-archive-error") {
    editorReview(.behindSheet(changes: .failing)) { $0.perform(.archive) }
}
#Preview("editor-rename") { editorRenameReview(title: "Nested") }
#Preview("editor-rename-changed") { editorRenameReview(value: "Project notes") }
#Preview("editor-rename-pending") {
    editorRenameReview(value: "Project notes", changes: .pending, saves: true)
}
#Preview("editor-rename-error") {
    editorRenameReview(title: "Personal", value: "Personal Trips", changes: .failing, saves: true)
}
#Preview("editor-move-ready") { editorMoveReview() }
#Preview("editor-move-loading") { editorMoveReview(folders: .loading) }
#Preview("editor-move-empty") { editorMoveReview(parentId: nil, folders: .empty) }
#Preview("editor-move-pending") {
    editorMoveReview(title: ReviewText.title, changes: .pending, confirms: true)
}
#Preview("editor-move-error") { editorMoveReview(changes: .failing, confirms: true) }
#Preview("editor-draft-write-error") {
    editorReview(EditorReviewFixture(body: ReviewText.shortBody, drafts: EditorReviewDrafts(mode: .writeFails))) {
        $0.setBody(ReviewText.body)
        $0.leave()
    }
}
#Preview("editor-pending-sync") {
    editorReview(EditorReviewFixture(drafts: EditorReviewFixture.draft(body: ReviewText.body)))
}
#Preview("editor-new-pending-sync") {
    editorReview(EditorReviewFixture.newPending)
}

// US-1 states: loading skeleton, top-bar statuses and the draft banner (UI-01 to UI-10).
#Preview("editor-skeleton-shimmer") { editorReview { $0.state.phase = .loading } }
#Preview("editor-skeleton-static") {
    editorReview { $0.state.phase = .loading }.environment(\.shimmerPreviewStatic, true)
}
#Preview("editor-status-saving") { editorReview { $0.state.status = .writing } }
#Preview("editor-status-pending") {
    editorReview(EditorReviewFixture(drafts: EditorReviewFixture.draft(body: ReviewText.body)))
}
#Preview("editor-status-none") { editorReview() }
// The largest text size makes the status longer than the space between Back and More.
#Preview("editor-status-truncated") {
    editorReview(EditorReviewFixture(access: .unsupported)).dynamicTypeSize(.accessibility5)
}
#Preview("editor-new-status-pending") {
    editorReview(EditorReviewFixture(
        title: "", body: "", isNew: true, parentId: nil,
        drafts: EditorReviewDrafts(draft: EditorDraft(title: "", body: "", generation: 1))
    ))
}
#Preview("editor-status-readonly") { editorReview(EditorReviewFixture(access: .readOnly)) }
#Preview("editor-status-unsupported") { editorReview(EditorReviewFixture(access: .unsupported)) }
#Preview("editor-draft-banner") {
    editorReview(EditorReviewFixture(body: ReviewText.shortBody, drafts: EditorReviewDrafts(mode: .writeFails))) {
        $0.setBody(ReviewText.body)
    }
}

// US-2 states: nine-tool rail with Format, the format row, formatted body and formatted conflict draft
// (UI-14 to UI-20). The keyboard states UI-21 to UI-23 are verified on the device.
private func caret(inWord word: String, offset: Int = 0) -> TextSelection {
    let start = ReviewText.formattedBody.range(of: word).map {
        ReviewText.formattedBody[..<$0.lowerBound].utf16.count
    } ?? 0
    return .caret(start + offset)
}

private func selection(ofWord word: String) -> TextSelection {
    let start = caret(inWord: word).start
    return TextSelection(start: start, end: start + word.utf16.count)
}

@MainActor private func waitForSaved(_ model: EditorViewModel) async {
    for _ in 0..<2000 {
        if case .saved = model.state.status { return }
        if case .error = model.state.status { return }
        await Task.yield()
    }
}

/// Stores an edit so the top bar shows Pending sync; the trailing space changes the text without changing its layout.
@MainActor private func markPending(_ model: EditorViewModel, text: String = ReviewText.formattedBody) async {
    model.setBody(text + " ")
    await waitForSaved(model)
}

#Preview("editor-toolbar-format") {
    editorReview { await markPending($0, text: ReviewText.body) }
}
#Preview("editor-format-row-cursor") {
    editorReview(.formatted) {
        await markPending($0)
        $0.selectionChanged(caret(inWord: "roadmap"))
        $0.openFormatRow()
    }
}
#Preview("editor-format-row-bold-cursor") {
    editorReview(.formatted) {
        await markPending($0)
        $0.selectionChanged(caret(inWord: "roadmap", offset: 3))
        $0.openFormatRow()
    }
}
#Preview("editor-format-row-selection") {
    editorReview(.formatted) {
        await markPending($0)
        $0.selectionChanged(selection(ofWord: "updated"))
        $0.openFormatRow()
    }
}
#Preview("editor-format-row-disabled") {
    editorReview(EditorReviewFixture(
        body: ReviewText.formattedBody, bodyMarks: ReviewText.formattedMarks, access: .readOnly
    )) { $0.state.formatRowOpen = true }
}
#Preview("editor-formatted-body") {
    editorReview(.formatted) { await markPending($0) }
}
#Preview("editor-conflict-draft-formatted") { editorReview(.conflictedFormatted()) { $0.viewDraft() } }

// US-3 states: history on the formatted note (UI-24 to UI-25). The keyboard state UI-26 is verified on the device.
#Preview("editor-history-undo") {
    editorReview(.formatted) { await markPending($0) }
}
#Preview("editor-history-undo-redo") {
    editorReview(.formatted) {
        await markPending($0)
        $0.selectionChanged(.caret(ReviewText.formattedBody.utf16.count))
        $0.setBody(ReviewText.formattedBody + "  ")
        $0.undo()
        await waitForSaved($0)
    }
}

#endif
