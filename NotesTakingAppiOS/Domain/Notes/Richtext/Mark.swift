import Foundation

/// The five inline marks a note can carry; the declaration order is the canonical order they are stored in.
enum Mark: String, CaseIterable, Sendable {
    case bold, italic, underline, strikethrough, code
}

/// A set of marks; `names` lists them in canonical order.
struct MarkSet: OptionSet, Hashable, Sendable {
    let rawValue: UInt8

    static let bold = MarkSet(.bold)
    static let italic = MarkSet(.italic)
    static let underline = MarkSet(.underline)
    static let strikethrough = MarkSet(.strikethrough)
    static let code = MarkSet(.code)

    init(rawValue: UInt8) { self.rawValue = rawValue }

    init(_ mark: Mark) {
        rawValue = 1 << UInt8(Mark.allCases.firstIndex(of: mark) ?? 0)
    }

    /// `nil` for an unknown or case-different name or a repeated one, so stored content fails closed.
    init?(names: [String]) {
        var set = MarkSet()
        for name in names {
            guard let mark = Mark(rawValue: name), !set.contains(MarkSet(mark)) else { return nil }
            set.insert(MarkSet(mark))
        }
        self = set
    }

    func contains(_ mark: Mark) -> Bool { contains(MarkSet(mark)) }

    /// The marks in canonical order.
    var marks: [Mark] { Mark.allCases.filter { contains($0) } }
    var names: [String] { marks.map(\.rawValue) }
}

/// Half-open range of UTF-16 code units carrying `marks`.
struct MarkSpan: Equatable, Hashable, Sendable {
    var start: Int
    var end: Int
    var marks: MarkSet
}

extension MarkSpan: Codable {
    private enum CodingKeys: String, CodingKey { case start, end, marks }

    /// Strict: an unknown or repeated mark name is a decoding error.
    init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        start = try container.decode(Int.self, forKey: .start)
        end = try container.decode(Int.self, forKey: .end)
        guard let set = MarkSet(names: try container.decode([String].self, forKey: .marks)) else {
            throw DecodingError.dataCorruptedError(forKey: .marks, in: container, debugDescription: "invalid marks")
        }
        marks = set
    }

    func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(start, forKey: .start)
        try container.encode(end, forKey: .end)
        try container.encode(marks.names, forKey: .marks)
    }
}

/// A selection in UTF-16 code units of the editor text; a framework-free stand-in for the text view's range.
struct TextSelection: Equatable, Sendable {
    var start: Int
    var end: Int

    init(start: Int, end: Int) {
        self.start = start
        self.end = end
    }

    static func caret(_ offset: Int) -> TextSelection { TextSelection(start: offset, end: offset) }

    var isCollapsed: Bool { start == end }

    /// Ordered and inside `0...length`.
    func clamped(to length: Int) -> TextSelection {
        let low = min(max(min(start, end), 0), length)
        let high = min(max(max(start, end), 0), length)
        return TextSelection(start: low, end: high)
    }
}
