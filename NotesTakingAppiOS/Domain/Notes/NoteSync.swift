import Foundation

/// The title and content exactly as one create or save request carries them.
struct NoteSnapshot: Codable, Equatable, Sendable {
    let title: String
    let content: String
}

/// Editor text of a draft that lost a conflict, kept so the user can copy from it.
struct DraftText: Equatable, Sendable, StyledBodyContent {
    let title: String
    let body: String
    /// Marks over `body`; empty for unformatted text.
    var bodyMarks: [MarkSpan] = []
    var bodyFormulas: [FormulaElement] = []
    var bodyLinks: [LinkSpan] = []
    var bodyBlocks: [LineBlock] = []

    /// What Copy draft puts on the pasteboard: plain text, never marks, with each formula as its source.
    var copyText: String {
        let text = NSMutableString(string: body)
        for formula in bodyFormulas.sorted(by: { $0.offset > $1.offset }) {
            text.replaceCharacters(in: NSRange(location: formula.offset, length: 1), with: formula.source)
        }
        return text as String
    }

    init(
        title: String, body: String, bodyMarks: [MarkSpan] = [], bodyFormulas: [FormulaElement] = [],
        bodyLinks: [LinkSpan] = [], bodyBlocks: [LineBlock] = []
    ) {
        self.title = title
        self.body = body
        self.bodyMarks = bodyMarks
        self.bodyFormulas = bodyFormulas
        self.bodyLinks = bodyLinks
        self.bodyBlocks = bodyBlocks
    }

    init(title: String, styledBody: StyledText) {
        self.init(title: title, body: styledBody.text, bodyMarks: styledBody.spans, bodyFormulas: styledBody.formulas,
                  bodyLinks: styledBody.links, bodyBlocks: styledBody.blocks)
    }
}

extension DraftText: Codable {
    private enum CodingKeys: String, CodingKey { case title, body, bodyMarks, bodyFormulas, bodyLinks
        case bodyBlocks = "bodyItems" }

    init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        title = try container.decode(String.self, forKey: .title)
        body = try container.decode(String.self, forKey: .body)
        bodyMarks = DraftMarks.decode(container, .bodyMarks, text: body, decoder: decoder)
        bodyFormulas = container.contains(.bodyFormulas)
            ? try container.decode([FormulaElement].self, forKey: .bodyFormulas) : []
        guard StyledText.formulasAreValid(bodyFormulas, text: body) else {
            throw DecodingError.dataCorruptedError(
                forKey: .bodyFormulas, in: container, debugDescription: "Invalid formula positions"
            )
        }
        // As for formulas, invalid link metadata fails closed, so a link is never silently lost.
        bodyLinks = container.contains(.bodyLinks) ? try container.decode([LinkSpan].self, forKey: .bodyLinks) : []
        let length = body.utf16.count
        guard bodyLinks.allSatisfy({
            $0.start >= 0 && $0.start < $0.end && $0.end <= length && !$0.targetId.isEmpty
        }) else {
            throw DecodingError.dataCorruptedError(
                forKey: .bodyLinks, in: container, debugDescription: "Invalid link positions"
            )
        }
        bodyBlocks = container.contains(.bodyBlocks)
            ? try container.decode([LineBlock].self, forKey: .bodyBlocks) : []
        guard StyledText.blocksAreValid(bodyBlocks, text: body) else {
            throw DecodingError.dataCorruptedError(
                forKey: .bodyBlocks, in: container, debugDescription: "Invalid line type positions"
            )
        }
    }

    /// `bodyMarks` is written only when there are marks, so unformatted text keeps its earlier shape.
    func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(title, forKey: .title)
        try container.encode(body, forKey: .body)
        if !bodyMarks.isEmpty { try container.encode(bodyMarks, forKey: .bodyMarks) }
        if !bodyFormulas.isEmpty { try container.encode(bodyFormulas, forKey: .bodyFormulas) }
        if !bodyLinks.isEmpty { try container.encode(bodyLinks, forKey: .bodyLinks) }
        if !bodyBlocks.isEmpty { try container.encode(bodyBlocks, forKey: .bodyBlocks) }
    }
}

/// Counts stored marks that could not be read, so the store reports them once and without content.
final class DraftMarksDiagnostics: @unchecked Sendable {
    private let lock = NSLock()
    private var count = 0

    func markDropped() { lock.withLock { count += 1 } }
    var dropped: Int { lock.withLock { count } }
}

extension CodingUserInfoKey {
    static let draftMarksDiagnostics = CodingUserInfoKey(rawValue: "notes.draftMarksDiagnostics")!
}

/// Stored marks are untrusted input: an invalid `bodyMarks` never costs the text, it only drops the formatting.
enum DraftMarks {
    static func decode<Key: CodingKey>(
        _ container: KeyedDecodingContainer<Key>, _ key: Key, text: String, decoder: any Decoder
    ) -> [MarkSpan] {
        guard container.contains(key) else { return [] }
        guard let spans = try? container.decode([MarkSpan].self, forKey: key),
              StyledText.isValid(spans, length: text.utf16.count) else {
            (decoder.userInfo[.draftMarksDiagnostics] as? DraftMarksDiagnostics)?.markDropped()
            return []
        }
        return StyledText(text: text, spans: spans).spans
    }
}

/// What a local draft is based on and what has been sent for it, stored with the draft.
struct DraftSync: Codable, Equatable, Sendable {
    /// `nil` while the note has not been created on the service.
    var version: Int64?
    var title = ""
    var content = ""
    /// Sent without a confirmed outcome; it is replayed unchanged before anything newer is sent.
    var sent: NoteSnapshot?
    var conflict = false
    var kept: DraftText?
}

struct SavedNote: Equatable, Sendable {
    let version: Int64
}

enum NoteSaveOutcome: Equatable, Sendable {
    case saved(SavedNote)
    case conflict
}

protocol NoteSyncRepository: Sendable {
    /// Retry-safe for the same `id` and snapshot.
    func create(id: String, _ snapshot: NoteSnapshot, for identity: SessionIdentity) async throws -> NoteSaveOutcome
    /// Writes only while the note is still at `expectedVersion`, or already holds the snapshot.
    func save(
        id: String, _ snapshot: NoteSnapshot, expectedVersion: Int64, for identity: SessionIdentity
    ) async throws -> NoteSaveOutcome
}
