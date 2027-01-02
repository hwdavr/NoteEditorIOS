import Foundation
import Observation

struct EditorInitialNote: Sendable, StyledBodyContent {
    enum Access: Sendable { case editable, readOnly, unsupported }
    let id: String
    let title: String
    let body: String
    let access: Access
    let isNew: Bool
    let isFavorite: Bool
    /// The stored revision and content the body was read from; `nil` and empty for a note not yet created.
    var version: Int64?
    var content = ""
    var parentId: String?
    /// Marks over `body`; empty for plain text.
    var bodyMarks: [MarkSpan] = []
    var bodyFormulas: [FormulaElement] = []
    var bodyLinks: [LinkSpan] = []
    var bodyBlocks: [LineBlock] = []
    var bodyCodes: [CodeRange] = []
}

struct EditorDependencies: Sendable {
    let load: LoadEditorNote
    let formulaService: any FormulaService
    let highlighter: any CodeHighlighting
    let diagrams: DiagramEngines
    let drafts: EditorDraftUseCase
    let sync: SyncEditorNote?
    var linkCandidates: LoadLinkCandidates?
    var pageDetails: LookUpPageDetails?
}

enum FormulaValidation { case empty, checking, valid, invalid }

/// What the formula sheet's Preview section shows.
enum FormulaPreview {
    case empty
    case pending
    case source(String)
    case rendered(AnyObject)
    case unavailable

    init(_ preparation: FormulaRenderPreparation, source: String) {
        if !preparation.isSupported {
            self = .source(source)
        } else if let model = preparation.renderModel {
            self = .rendered(model)
        } else {
            self = .unavailable
        }
    }
}

struct FormulaSheetState {
    var source: String
    let selection: TextSelection
    let editingOffset: Int?
    var validation: FormulaValidation = .empty
    var preview: FormulaPreview = .empty
}

struct EditorState {
    enum Phase { case loading, ready, loadError }
    enum SaveStatus { case none, writing, saved, error }
    /// Steps of conflict recovery; the draft and the latest saved version are never merged automatically.
    enum Conflict { case dialog, draft, loadingLatest, latest, latestError }
    var phase: Phase = .loading
    var title = ""
    /// The editor text with its marks; `replaceToken` changes when the field must reset to it (load, latest version).
    var body = StyledText.empty
    var selection = TextSelection.caret(0)
    /// Marks for the next typing at a cursor, set by a toggle or Body; `nil` follows the text around the cursor.
    var typingOverride: MarkSet?
    var formatRowOpen = false
    /// The blocks panel below the toolbar, as the user left it; see `blocksPanelShown`.
    var blocksPanelOpen = false
    var formulaSheet: FormulaSheetState?
    var linkPicker: LinkPickerViewModel?
    var linkNotice: LinkNotice?
    var formulaRenderRevision = 0
    var replaceToken = 0
    var status: SaveStatus = .none
    var leaveError = false
    var saveError = false
    var conflict: Conflict?
    /// The draft shown for copying.
    var draftText: DraftText?
    var isFavorite = false
    var more = false
    /// The part of a body with code that holds the cursor, and the field to focus.
    var focusedPart: String?
    /// Goes up when the keyboard should open on `focusedPart`.
    var keyboardRequest = 0
    /// The block whose options sheet is open.
    var codeSheet: String?
    /// The block whose language choice is open, and the colors of the shown blocks by identity.
    var languageSheet: String?
    var highlights: [String: CodeHighlight] = [:]
    var copiedBlock: String?
    /// A starter waiting for the user to agree that it replaces their diagram source.
    var pendingTemplate: PendingTemplate?
    var diagrams = DiagramsState()
    /// The address being added or edited, apart from the note until it is saved.
    var bookmarkSession: BookmarkSession?
    var bookmarkPrompt: BookmarkPrompt?
    /// Where the body had the cursor when the blocks panel opened and closed the keyboard; `nil` without focus.
    var heldFocus: Int?
}

struct PendingTemplate: Equatable, Sendable {
    let block: String
    let template: MermaidTemplate
}

/// Writes every edit to the local draft first, then synchronizes it; see `EditorViewModel+Sync`.
@MainActor @Observable
final class EditorViewModel {
    var state = EditorState() {
        didSet {
            presentationChanged()
            highlightShownCode()
            renderShownDiagrams()
        }
    }
    let note: EditorInitialNote
    @ObservationIgnored let drafts: EditorDraftUseCase
    @ObservationIgnored let send: SyncEditorNote?
    @ObservationIgnored let formulaService: any FormulaService
    @ObservationIgnored let highlighter: any CodeHighlighting
    @ObservationIgnored var highlighting: Task<Void, Never>?
    @ObservationIgnored let diagramEngines: DiagramEngines
    @ObservationIgnored var rendering: Task<Void, Never>?
    @ObservationIgnored var sharing: Task<Void, Never>?
    @ObservationIgnored var formulaRenderModels: [String: AnyObject] = [:]
    @ObservationIgnored let loader: LoadEditorNote?
    @ObservationIgnored let linkCandidates: LoadLinkCandidates?
    @ObservationIgnored let onOpenNote: (String) -> Void
    @ObservationIgnored var openingLink = false
    @ObservationIgnored let onSessionEnded: () -> Void
    @ObservationIgnored let onSaved: () -> Void
    @ObservationIgnored let onBack: () -> Void
    /// `nil` where no page is ever looked up, so a bookmark takes its host as title at once.
    @ObservationIgnored let pageDetails: LookUpPageDetails?
    @ObservationIgnored var bookmarkLookup: Task<Void, Never>?
    @ObservationIgnored let items: ItemActionsViewModel?
    @ObservationIgnored var pendingAction: ManageAction?
    @ObservationIgnored var actionStale = false
    @ObservationIgnored var parentId: String?
    var sync = DraftSync() { didSet { presentationChanged() } }
    /// Receives each one-off announcement; set by the screen.
    @ObservationIgnored var onAnnouncement: ((EditorAnnouncement) -> Void)?
    @ObservationIgnored var announced = EditorPresentation()
    @ObservationIgnored var latest: EditorNote?
    @ObservationIgnored var generation: UInt64 = 0
    @ObservationIgnored var persistedGeneration: UInt64?
    @ObservationIgnored var revision: UInt64 = 0
    @ObservationIgnored var savedRevision: UInt64 = 0
    @ObservationIgnored var writeTail: Task<Void, Never>?
    @ObservationIgnored var syncDelay: Task<Void, Never>?
    var history = EditHistory()
    @ObservationIgnored var copiedDelay: Task<Void, Never>?
    var syncing = false
    var formulaValidationGeneration: UInt64 = 0
    @ObservationIgnored var leaving = false
    @ObservationIgnored var left = false

    init(note: EditorInitialNote, drafts: EditorDraftUseCase,
         send: SyncEditorNote? = nil, loader: LoadEditorNote? = nil, items: ItemActionsViewModel? = nil,
         onSessionEnded: @escaping () -> Void = {}, onSaved: @escaping () -> Void = {},
         formulaService: any FormulaService, highlighter: any CodeHighlighting, diagrams: DiagramEngines,
         linkCandidates: LoadLinkCandidates? = nil, pageDetails: LookUpPageDetails? = nil,
         onOpenNote: @escaping (String) -> Void = { _ in }, onBack: @escaping () -> Void) {
        self.note = note
        self.drafts = drafts
        self.send = send
        self.formulaService = formulaService
        self.loader = loader
        self.linkCandidates = linkCandidates
        self.onOpenNote = onOpenNote
        self.onSessionEnded = onSessionEnded
        self.onSaved = onSaved
        self.onBack = onBack
        self.items = items
        parentId = note.parentId
        self.highlighter = highlighter
        diagramEngines = diagrams
        self.pageDetails = pageDetails
        state.isFavorite = note.isFavorite
        items?.onChanged = { [weak self] _ in self?.actionApplied() }
    }

    var editable: Bool {
        guard case .editable = note.access, !actionRunning else { return false }
        guard let conflict = state.conflict else { return true }
        return conflict == .latest && latest?.access == .full && latest?.document != nil
    }

    func load() async {
        state.phase = .loading
        do {
            let draft = try await drafts.load(id: note.id)
            state.title = note.title
            replaceBody(note.styledBody)
            sync = DraftSync(version: note.version, title: note.title, content: note.content)
            if editable, let draft {
                state.title = draft.title
                replaceBody(draft.styledBody)
                generation = draft.generation
                persistedGeneration = draft.generation
                state.status = .saved
                if let stored = draft.sync {
                    sync = stored
                    showSavedNoteBesideKeptDraft()
                } else if note.version != nil && isDirty {
                    // The revision this draft started from is unknown, so it must not overwrite the saved note.
                    sync.conflict = true
                }
            }
            state.phase = .ready
            if sync.conflict {
                showConflict()
            } else if persistedGeneration != nil {
                scheduleSync(after: .zero)
            }
        } catch {
            state.phase = .loadError
        }
    }

    /// A draft that only keeps conflict text holds no edits, so the newer saved note is shown and edited.
    private func showSavedNoteBesideKeptDraft() {
        guard sync.kept != nil, sync.sent == nil, !sync.conflict, !isDirty, note.version != nil else { return }
        sync.version = note.version
        sync.title = note.title
        sync.content = note.content
        state.title = note.title
        replaceBody(note.styledBody)
    }

    func setTitle(_ value: String) { edit(title: value, body: state.body) }

    /// Replaces the title and body as one edit; a change of marks alone counts as an edit.
    func edit(title: String, body: StyledText, change: BodyChange? = nil) {
        guard editable, state.phase == .ready, !leaving, title != state.title || body != state.body else { return }
        if state.conflict == .latest { adoptLatest() }
        let bodyChanged = body != state.body
        state.title = title
        state.body = body
        if bodyChanged { prepareFormulaRendering(body) }
        if let change {
            state.selection = change.selection
            state.typingOverride = change.typingOverride
        }
        revision += 1
        state.status = .writing
        state.saveError = false
        Task {
            if await flush() { scheduleSync(after: .milliseconds(800)) }
        }
    }

    /// Never created and empty: there is nothing to keep.
    private var blankNew: Bool {
        sync.version == nil && sync.sent == nil
            && state.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && state.body.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && state.body.blocks.isEmpty
            && state.body.codes.isEmpty
    }

    /// Writes are serialized; `true` once the current text and sync data are stored.
    @discardableResult
    func flush() async -> Bool {
        let previous = writeTail
        let task = Task {
            await previous?.value
            await drain()
        }
        writeTail = task
        await task.value
        return savedRevision == revision
    }

    private func drain() async {
        // A write queued behind a failed leave write must not retry and depart behind the shown error.
        guard !state.leaveError else { return }
        while savedRevision != revision {
            let target = revision
            do {
                if blankNew {
                    if let persistedGeneration {
                        guard try await drafts.discard(id: note.id, generation: persistedGeneration) else {
                            throw EditorDraftError.staleGeneration
                        }
                        self.persistedGeneration = nil
                    }
                } else {
                    guard generation < UInt64.max else { throw EditorDraftError.staleGeneration }
                    generation += 1
                    let draft = EditorDraft(
                        title: draftTitle, styledBody: draftBody, generation: generation, sync: sync
                    )
                    try await drafts.persist(draft, id: note.id)
                    persistedGeneration = generation
                }
                savedRevision = target
                if target == revision { state.status = blankNew ? .none : .saved }
            } catch {
                state.status = .error
                if leaving { state.leaveError = true }
                return
            }
        }
        if leaving && !left { depart() }
    }

    /// While a conflict is unresolved the stored draft stays the user's text, not the latest one on screen.
    private var draftTitle: String { sync.conflict ? state.draftText?.title ?? state.title : state.title }
    private var draftBody: StyledText { sync.conflict ? state.draftText?.styledBody ?? state.body : state.body }

    private func depart() {
        left = true
        onBack()
        scheduleSync(after: .zero)
    }

    func leave() {
        guard !state.leaveError else { return }
        guard state.phase == .ready, case .editable = note.access else { onBack(); return }
        leaving = true
        if savedRevision == revision { depart() } else { Task { await flush() } }
    }
    func retry() {
        state.leaveError = false
        state.status = .writing
        Task {
            if await flush() { scheduleSync(after: .zero) }
        }
    }
    func discardAndLeave() {
        Task {
            do {
                if let persistedGeneration {
                    guard try await drafts.discard(id: note.id, generation: persistedGeneration) else {
                        throw EditorDraftError.staleGeneration
                    }
                }
                left = true
                onBack()
            } catch { state.leaveError = true }
        }
    }
    func showMore(_ show: Bool) { state.more = show }
}
