import Foundation

struct EditorDraft: Equatable, Sendable, StyledBodyContent {
    let title: String
    let body: String
    let generation: UInt64
    var sync: DraftSync?
    /// Marks over `body` (UTF-16 offsets); empty for an unformatted draft.
    var bodyMarks: [MarkSpan] = []
    var bodyFormulas: [FormulaElement] = []
    var bodyLinks: [LinkSpan] = []
    var bodyItems: [ChecklistItem] = []

    init(
        title: String, body: String, generation: UInt64, sync: DraftSync? = nil,
        bodyMarks: [MarkSpan] = [], bodyFormulas: [FormulaElement] = [], bodyLinks: [LinkSpan] = [],
        bodyItems: [ChecklistItem] = []
    ) {
        self.title = title
        self.body = body
        self.generation = generation
        self.sync = sync
        self.bodyMarks = bodyMarks
        self.bodyFormulas = bodyFormulas
        self.bodyLinks = bodyLinks
        self.bodyItems = bodyItems
    }

    init(title: String, styledBody: StyledText, generation: UInt64, sync: DraftSync? = nil) {
        self.init(title: title, body: styledBody.text, generation: generation, sync: sync,
                  bodyMarks: styledBody.spans, bodyFormulas: styledBody.formulas, bodyLinks: styledBody.links,
                  bodyItems: styledBody.items)
    }
}

struct EditorDraftEntry: Equatable, Sendable {
    let id: String
    let draft: EditorDraft
}

enum EditorDraftError: Error, Equatable, Sendable {
    case sessionChanged
    case invalidIdentity
    case keyUnavailable
    case corrupted
    case storageFailure
    case staleGeneration
}

protocol EditorDraftRepository: Sendable {
    func list(for identity: SessionIdentity) async throws -> [EditorDraftEntry]
    func load(id: String, for identity: SessionIdentity) async throws -> EditorDraft?
    func persist(_ draft: EditorDraft, id: String, for identity: SessionIdentity) async throws
    func discard(id: String, generation: UInt64, for identity: SessionIdentity) async throws -> Bool
    /// Moves the draft's kept conflict text to the account's local history in one write; history is never removed.
    func archiveConflictDraft(id: String, for identity: SessionIdentity) async throws
}

/// A plain-text body and the marks, formulas, links and checklist items over it (UTF-16 offsets).
protocol StyledBodyContent {
    var body: String { get }
    var bodyMarks: [MarkSpan] { get }
    var bodyFormulas: [FormulaElement] { get }
    var bodyLinks: [LinkSpan] { get }
    var bodyItems: [ChecklistItem] { get }
}

extension StyledBodyContent {
    var styledBody: StyledText {
        StyledText(text: body, spans: bodyMarks, formulas: bodyFormulas, links: bodyLinks, items: bodyItems)
    }
}
