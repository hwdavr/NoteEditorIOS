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
    var bodyBlocks: [LineBlock] = []
    var bodyCodes: [CodeRange] = []
}

extension EditorDraft {
    init(title: String, styledBody: StyledText, generation: UInt64, sync: DraftSync? = nil) {
        self.init(title: title, body: styledBody.text, generation: generation, sync: sync,
                  bodyMarks: styledBody.spans, bodyFormulas: styledBody.formulas, bodyLinks: styledBody.links,
                  bodyBlocks: styledBody.blocks, bodyCodes: styledBody.codes)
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
    var bodyBlocks: [LineBlock] { get }
    var bodyCodes: [CodeRange] { get }
}

extension StyledBodyContent {
    var styledBody: StyledText {
        StyledText(text: body, spans: bodyMarks, formulas: bodyFormulas, links: bodyLinks, blocks: bodyBlocks,
                   codes: bodyCodes)
    }
}
