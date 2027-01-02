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

struct EditorReviewFixture {
    var title = ReviewText.title
    var body = ReviewText.body
    var bodyMarks: [MarkSpan] = []
    var bodyFormulas: [FormulaElement] = []
    var bodyLinks: [LinkSpan] = []
    var bodyBlocks: [LineBlock] = []
    var bodyCodes: [CodeRange] = []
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
    var pageDetails: LookUpPageDetails?

    var note: EditorInitialNote {
        EditorInitialNote(
            id: "review-note", title: title, body: body, access: access, isNew: isNew, isFavorite: isFavorite,
            version: isNew ? nil : 1, content: body, parentId: parentId, bodyMarks: bodyMarks,
            bodyFormulas: bodyFormulas, bodyLinks: bodyLinks, bodyBlocks: bodyBlocks, bodyCodes: bodyCodes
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
            formulaService: formulaService, highlighter: JavaScriptCodeHighlighter(),
            diagrams: DiagramEngines(renderer: JavaScriptDiagramRenderer(), files: TemporaryDiagramFiles()),
            pageDetails: pageDetails,
            onBack: {}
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

// US-1 states: loading skeleton, top-bar statuses and the draft banner (UI-01 to UI-10).
// The largest text size makes the status longer than the space between Back and More.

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

// US-3 states: history on the formatted note (UI-24 to UI-25). The keyboard state UI-26 is verified on the device.

/// The states this file draws, by UI_contract State ID, for its previews and the layout tests.
@MainActor private func editorReviewStates() -> ReviewStateTable {
    editorReviewStatesPart1().merging(editorReviewStatesPart2()) { first, _ in first }.merging(editorReviewStatesPart3()) { first, _ in first }
}

@MainActor private func editorReviewStatesPart1() -> ReviewStateTable {
    [
        "editor-loading": { AnyView(editorReview(EditorReviewFixture()) { $0.state.phase = .loading }) },
        "editor-ready": { AnyView(editorReview()) },
        "editor-new": {
            AnyView(
                editorReview(EditorReviewFixture(title: "", body: "", isNew: true, parentId: nil))
            )
        },
        "editor-load-error": {
            AnyView(
                editorReview(EditorReviewFixture(drafts: EditorReviewDrafts(mode: .loadFails)))
            )
        },
        "editor-save-error": {
            AnyView(
                editorReview(EditorReviewFixture(drafts: EditorReviewFixture.draft(body: ReviewText.body),
                    savesFail: true))
            )
        },
        "editor-readonly": { AnyView(editorReview(EditorReviewFixture(access: .readOnly))) },
        "editor-unsupported": { AnyView(editorReview(EditorReviewFixture(access: .unsupported))) },
        "editor-conflict": { AnyView(editorReview(.conflicted())) },
        "editor-conflict-draft": { AnyView(editorReview(.conflicted()) { $0.viewDraft() }) },
        "editor-conflict-latest": { AnyView(editorReview(.conflicted()) { $0.viewLatest() }) },
        "editor-conflict-error": { AnyView(editorReview(.conflicted(latestLoads: false)) { $0.viewLatest() }) },
        "editor-more-sheet": { AnyView(editorReview(.behindSheet()) { $0.showMore(true) }) },
        "editor-more-favorite": {
            AnyView(
                editorReview(EditorReviewFixture(body: ReviewText.sheetBody, isFavorite: true)) { $0.showMore(true) }
            )
        },
        "editor-more-guarded": {
            AnyView(
                editorReview(EditorReviewFixture(drafts: EditorReviewFixture.draft(body: ReviewText.sheetBody))) {
                    $0.showMore(true)
                }
            )
        },
        "editor-more-favorite-pending": { AnyView(editorPendingMoreReview(.favorite)) },
        "editor-more-archive-pending": { AnyView(editorPendingMoreReview(.archive)) },
        "editor-more-favorite-error": {
            AnyView(
                editorReview(.behindSheet(changes: .failing)) { $0.perform(.favorite) }
            )
        },
        "editor-more-archive-error": {
            AnyView(
                editorReview(.behindSheet(changes: .failing)) { $0.perform(.archive) }
            )
        },
        "editor-rename": { AnyView(editorRenameReview(title: "Nested")) },
        "editor-rename-changed": { AnyView(editorRenameReview(value: "Project notes")) },
        "editor-rename-pending": {
            AnyView(
                editorRenameReview(value: "Project notes", changes: .pending, saves: true)
            )
        },
        "editor-rename-error": {
            AnyView(
                editorRenameReview(title: "Personal", value: "Personal Trips", changes: .failing, saves: true)
            )
        },
        "editor-move-ready": { AnyView(editorMoveReview()) },
        "editor-move-loading": { AnyView(editorMoveReview(folders: .loading)) },
        "editor-move-empty": { AnyView(editorMoveReview(parentId: nil, folders: .empty)) },
        "editor-move-pending": {
            AnyView(
                editorMoveReview(title: ReviewText.title, changes: .pending, confirms: true)
            )
        },
        "editor-move-error": { AnyView(editorMoveReview(changes: .failing, confirms: true)) },
        "editor-draft-write-error": {
            AnyView(
                editorReview(EditorReviewFixture(body: ReviewText.shortBody,
                    drafts: EditorReviewDrafts(mode: .writeFails))) {
                    $0.setBody(ReviewText.body)
                    $0.leave()
                }
            )
        }
    ]
}

@MainActor private func editorReviewStatesPart2() -> ReviewStateTable {
    [
        "editor-pending-sync": {
            AnyView(
                editorReview(EditorReviewFixture(drafts: EditorReviewFixture.draft(body: ReviewText.body)))
            )
        },
        "editor-new-pending-sync": { AnyView(editorReview(EditorReviewFixture.newPending)) },
        "editor-skeleton-shimmer": { AnyView(editorReview { $0.state.phase = .loading }) },
        "editor-skeleton-static": {
            AnyView(
                editorReview { $0.state.phase = .loading }.environment(\.shimmerPreviewStatic, true)
            )
        },
        "editor-status-saving": { AnyView(editorReview { $0.state.status = .writing }) },
        "editor-status-pending": {
            AnyView(
                editorReview(EditorReviewFixture(drafts: EditorReviewFixture.draft(body: ReviewText.body)))
            )
        },
        "editor-status-none": { AnyView(editorReview()) },
        "editor-status-truncated": {
            AnyView(
                editorReview(EditorReviewFixture(access: .unsupported)).dynamicTypeSize(.accessibility5)
            )
        },
        "editor-new-status-pending": {
            AnyView(
                editorReview(EditorReviewFixture(
                    title: "", body: "", isNew: true, parentId: nil,
                    drafts: EditorReviewDrafts(draft: EditorDraft(title: "", body: "", generation: 1))
                ))
            )
        },
        "editor-status-readonly": { AnyView(editorReview(EditorReviewFixture(access: .readOnly))) },
        "editor-status-unsupported": { AnyView(editorReview(EditorReviewFixture(access: .unsupported))) },
        "editor-draft-banner": {
            AnyView(
                editorReview(EditorReviewFixture(body: ReviewText.shortBody,
                    drafts: EditorReviewDrafts(mode: .writeFails))) {
                    $0.setBody(ReviewText.body)
                }
            )
        },
        "editor-toolbar-format": { AnyView(editorReview { await markPending($0, text: ReviewText.body) }) },
        "editor-format-row-cursor": {
            AnyView(
                editorReview(.formatted) {
                    await markPending($0)
                    $0.selectionChanged(caret(inWord: "roadmap"))
                    $0.openFormatRow()
                }
            )
        },
        "editor-format-row-bold-cursor": {
            AnyView(
                editorReview(.formatted) {
                    await markPending($0)
                    $0.selectionChanged(caret(inWord: "roadmap", offset: 3))
                    $0.openFormatRow()
                }
            )
        },
        "editor-format-row-selection": {
            AnyView(
                editorReview(.formatted) {
                    await markPending($0)
                    $0.selectionChanged(selection(ofWord: "updated"))
                    $0.openFormatRow()
                }
            )
        },
        "editor-format-row-disabled": {
            AnyView(
                editorReview(EditorReviewFixture(
                    body: ReviewText.formattedBody, bodyMarks: ReviewText.formattedMarks, access: .readOnly
                )) { $0.state.formatRowOpen = true }
            )
        },
        "editor-formatted-body": { AnyView(editorReview(.formatted) { await markPending($0) }) },
        "editor-conflict-draft-formatted": { AnyView(editorReview(.conflictedFormatted()) { $0.viewDraft() }) },
        "editor-history-undo": { AnyView(editorReview(.formatted) { await markPending($0) }) }
    ]
}

@MainActor private func editorReviewStatesPart3() -> ReviewStateTable {
    [
        "editor-history-undo-redo": {
            AnyView(
                editorReview(.formatted) {
                    await markPending($0)
                    $0.selectionChanged(.caret(ReviewText.formattedBody.utf16.count))
                    $0.setBody(ReviewText.formattedBody + "  ")
                    $0.undo()
                    await waitForSaved($0)
                }
            )
        }
    ]
}

@MainActor func editorReviewState(_ id: String) -> AnyView? { editorReviewStates()[id]?() }
#endif
