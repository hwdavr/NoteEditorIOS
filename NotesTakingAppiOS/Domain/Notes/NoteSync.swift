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
    var bodyCodes: [CodeRange] = []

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
        bodyLinks: [LinkSpan] = [], bodyBlocks: [LineBlock] = [], bodyCodes: [CodeRange] = []
    ) {
        self.title = title
        self.body = body
        self.bodyMarks = bodyMarks
        self.bodyFormulas = bodyFormulas
        self.bodyLinks = bodyLinks
        self.bodyBlocks = bodyBlocks
        self.bodyCodes = bodyCodes
    }

    init(title: String, styledBody: StyledText) {
        self.init(title: title, body: styledBody.text, bodyMarks: styledBody.spans, bodyFormulas: styledBody.formulas,
                  bodyLinks: styledBody.links, bodyBlocks: styledBody.blocks, bodyCodes: styledBody.codes)
    }
}

extension DraftText: Codable {
    private enum CodingKeys: String, CodingKey { case title, body, bodyMarks, bodyFormulas, bodyLinks
        case bodyBlocks = "bodyItems", bodyCodes, bodyMermaids, bodyBookmarks }

    init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        title = try container.decode(String.self, forKey: .title)
        body = try container.decode(String.self, forKey: .body)
        bodyMarks = DraftMarks.decode(container, .bodyMarks, text: body, decoder: decoder)
        bodyFormulas = try Self.positioned(container, .bodyFormulas, "Invalid formula positions") {
            StyledText.formulasAreValid($0, text: body)
        }
        // As for formulas, invalid link metadata fails closed, so a link is never silently lost.
        let length = body.utf16.count
        bodyLinks = try Self.positioned(container, .bodyLinks, "Invalid link positions") {
            $0.allSatisfy { $0.start >= 0 && $0.start < $0.end && $0.end <= length && !$0.targetId.isEmpty }
        }
        bodyBlocks = try Self.positioned(container, .bodyBlocks, "Invalid line type positions") {
            StyledText.blocksAreValid($0, text: body)
        }
        // As for links, invalid ranges fail closed, so a code block is never silently turned into text.
        let codes: [CodeRange] = try Self.positioned(container, .bodyCodes, "Invalid code positions") { _ in true }
        let mermaids: [CodeRange] = try Self.positioned(container, .bodyMermaids, "Invalid diagram positions") {
            $0.allSatisfy { $0.language == nil }
        }
        let bookmarks: [DraftBookmark] = try Self.positioned(container, .bodyBookmarks, "Invalid bookmark positions") {
            $0.allSatisfy { $0.holdsAddress(in: body) }
        }
        bodyCodes = (codes + mermaids.map { range in
            var range = range
            range.diagram = true
            return range
        } + bookmarks.map(\.range)).sorted { $0.start < $1.start }
        guard StyledText.codesAreValid(bodyCodes, text: body) else {
            throw DecodingError.dataCorruptedError(forKey: .bodyCodes, in: container,
                                                   debugDescription: "Invalid code positions")
        }
    }

    /// The metadata under `key`, empty when absent; metadata that does not fit the text fails the decode.
    private static func positioned<Element: Decodable>(
        _ container: KeyedDecodingContainer<CodingKeys>, _ key: CodingKeys, _ problem: String,
        isValid: ([Element]) -> Bool
    ) throws -> [Element] {
        let values = container.contains(key) ? try container.decode([Element].self, forKey: key) : []
        guard isValid(values) else {
            throw DecodingError.dataCorruptedError(forKey: key, in: container, debugDescription: problem)
        }
        return values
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
        let codes = bodyCodes.filter(\.isCode)
        let mermaids = bodyCodes.filter(\.diagram)
        if !codes.isEmpty { try container.encode(codes, forKey: .bodyCodes) }
        if !mermaids.isEmpty { try container.encode(mermaids, forKey: .bodyMermaids) }
        let bookmarks = bodyCodes.compactMap(DraftBookmark.init)
        if !bookmarks.isEmpty { try container.encode(bookmarks, forKey: .bodyBookmarks) }
    }
}

/// A bookmark of a stored draft: its range's text is the address. A draft written before bookmarks has none.
private struct DraftBookmark: Codable {
    let id: String
    let start: Int
    let end: Int
    let title: String
    let description: String?

    init?(_ range: CodeRange) {
        guard let details = range.bookmark else { return nil }
        id = range.id
        start = range.start
        end = range.end
        title = details.title
        description = details.description
    }

    func holdsAddress(in text: String) -> Bool {
        guard start >= 0, start <= end, end <= text.utf16.count else { return false }
        let address = (text as NSString).substring(with: NSRange(location: start, length: end - start))
        return BookmarkAddress.accepted(address)?.utf16.elementsEqual(address.utf16) == true
    }

    var range: CodeRange {
        CodeRange(id: id, start: start, end: end, language: nil,
                  bookmark: BookmarkDetails(title: title, description: description))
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
