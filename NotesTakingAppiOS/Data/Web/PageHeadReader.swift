import Foundation

/// Reads the title and description from the head of an HTML document: the Open Graph values first, then the title
/// element and the description meta tag. Only text is taken; nothing is run or rendered. Feed it the whole document
/// read so far: it resumes where the last unfinished tag or comment began.
struct PageHeadReader {
    private static let titleLimit = 300
    private static let descriptionLimit = 1_000
    private static let rawTextTags: Set<String> = ["script", "style", "title"]

    private var position = 0
    private var openGraphTitle: String?
    private var openGraphDescription: String?
    private var plainTitle: String?
    private var plainDescription: String?
    /// The head has ended, so nothing later can change the details.
    private(set) var ended = false

    var details: PageDetails {
        PageDetails(title: openGraphTitle ?? plainTitle, description: openGraphDescription ?? plainDescription)
    }

    mutating func read(_ html: [Unicode.Scalar]) {
        while !ended, position < html.count {
            guard html[position] == "<" else {
                position += 1
                continue
            }
            // An unfinished construct is left for the next read.
            guard let next = step(html, from: position) else { return }
            position = next
        }
    }

    /// Consumes what starts with the "<" at `start`; `nil` when it is not complete yet.
    private mutating func step(_ html: [Unicode.Scalar], from start: Int) -> Int? {
        let first = start + 1
        guard first < html.count else { return nil }
        if matches("!--", in: html, at: first) {
            return find("-->", in: html, from: first + 3).map { $0 + 3 }
        }
        if html[first] == "!" || html[first] == "?" {
            return find(">", in: html, from: first).map { $0 + 1 }
        }
        if html[first] == "/" {
            guard let close = find(">", in: html, from: first) else { return nil }
            if tagName(html, at: first + 1) == "head" { ended = true }
            return close + 1
        }
        guard Self.isLetter(html[first]) else { return first }
        return startTag(html, at: first)
    }

    private mutating func startTag(_ html: [Unicode.Scalar], at first: Int) -> Int? {
        let name = tagName(html, at: first)
        var index = first + name.unicodeScalars.count
        var attributes: [String: String] = [:]
        while true {
            index = skip(html, from: index) { Self.isSpace($0) || $0 == "/" }
            guard index < html.count else { return nil }
            if html[index] == ">" { break }
            guard let attribute = attribute(html, at: index) else { return nil }
            if attributes[attribute.name] == nil { attributes[attribute.name] = attribute.value }
            index = attribute.end
        }
        index += 1
        if name == "body" { ended = true }
        if name == "meta" { takeMeta(attributes) }
        guard Self.rawTextTags.contains(name) else { return index }
        guard let close = find("</" + name, in: html, from: index),
              let end = find(">", in: html, from: close) else { return nil }
        if name == "title", plainTitle == nil {
            plainTitle = Self.cleaned(String(String.UnicodeScalarView(html[index..<close])), limit: Self.titleLimit)
        }
        return end + 1
    }

    private struct Attribute {
        let name: String
        let value: String
        let end: Int
    }

    private func attribute(_ html: [Unicode.Scalar], at start: Int) -> Attribute? {
        var index = skip(html, from: start + 1) { !Self.isSpace($0) && $0 != "=" && $0 != ">" && $0 != "/" }
        let name = String(String.UnicodeScalarView(html[start..<index])).lowercased()
        index = skip(html, from: index, while: Self.isSpace)
        guard index < html.count else { return nil }
        guard html[index] == "=" else { return Attribute(name: name, value: "", end: index) }
        index = skip(html, from: index + 1, while: Self.isSpace)
        guard index < html.count else { return nil }
        let quote = html[index]
        if quote == "\"" || quote == "'" {
            guard let close = html[(index + 1)...].firstIndex(of: quote) else { return nil }
            return Attribute(name: name, value: String(String.UnicodeScalarView(html[(index + 1)..<close])),
                             end: close + 1)
        }
        let end = skip(html, from: index) { !Self.isSpace($0) && $0 != ">" }
        guard end < html.count else { return nil }
        return Attribute(name: name, value: String(String.UnicodeScalarView(html[index..<end])), end: end)
    }

    private mutating func takeMeta(_ attributes: [String: String]) {
        guard let content = attributes["content"] else { return }
        let property = attributes["property"]?.lowercased()
        if property == "og:title", openGraphTitle == nil {
            openGraphTitle = Self.cleaned(content, limit: Self.titleLimit)
        }
        if property == "og:description", openGraphDescription == nil {
            openGraphDescription = Self.cleaned(content, limit: Self.descriptionLimit)
        }
        if attributes["name"]?.lowercased() == "description", plainDescription == nil {
            plainDescription = Self.cleaned(content, limit: Self.descriptionLimit)
        }
    }

    private func tagName(_ html: [Unicode.Scalar], at start: Int) -> String {
        let end = skip(html, from: start) { !Self.isSpace($0) && $0 != "/" && $0 != ">" }
        return String(String.UnicodeScalarView(html[min(start, end)..<end])).lowercased()
    }

    private func skip(_ html: [Unicode.Scalar], from: Int, while included: (Unicode.Scalar) -> Bool) -> Int {
        var index = from
        while index < html.count, included(html[index]) { index += 1 }
        return index
    }

    private func matches(_ text: String, in html: [Unicode.Scalar], at start: Int) -> Bool {
        var index = start
        for expected in text.unicodeScalars {
            guard index < html.count, Self.lowercased(html[index]) == expected else { return false }
            index += 1
        }
        return true
    }

    /// The first place from `start` where the lower-case `text` stands, whatever the case of the document.
    private func find(_ text: String, in html: [Unicode.Scalar], from start: Int) -> Int? {
        var index = start
        while index < html.count {
            if matches(text, in: html, at: index) { return index }
            index += 1
        }
        return nil
    }

    private static func lowercased(_ scalar: Unicode.Scalar) -> Unicode.Scalar {
        ("A"..."Z").contains(scalar) ? Unicode.Scalar(scalar.value + 32) ?? scalar : scalar
    }

    private static func isLetter(_ scalar: Unicode.Scalar) -> Bool { ("a"..."z").contains(lowercased(scalar)) }

    private static func isSpace(_ scalar: Unicode.Scalar) -> Bool {
        scalar == " " || scalar == "\t" || scalar == "\n" || scalar == "\r" || scalar == "\u{0C}"
    }
}

/// Page text as it may be shown and stored.
extension PageHeadReader {
    /// Removed whatever their category: marks that change the direction of the text around them.
    private static let directionControls: [ClosedRange<UInt32>] = [
        0x061C...0x061C, 0x200E...0x200F, 0x202A...0x202E, 0x2066...0x2069
    ]
    private static let namedReferences: [String: Unicode.Scalar] = [
        "amp": "&", "lt": "<", "gt": ">", "quot": "\"", "apos": "'", "nbsp": "\u{00A0}"
    ]

    /// References decoded once, runs of whitespace made one space, controls removed, cut to `limit` code points and
    /// trimmed; `nil` when nothing is left.
    static func cleaned(_ text: String, limit: Int) -> String? {
        var result: [Unicode.Scalar] = []
        var spaced = false
        for scalar in decoded(Array(text.unicodeScalars)) {
            if scalar.properties.isWhitespace {
                spaced = !result.isEmpty
            } else if scalar.properties.generalCategory != .control,
                      !directionControls.contains(where: { $0.contains(scalar.value) }) {
                if spaced { result.append(" ") }
                spaced = false
                result.append(scalar)
            }
        }
        result = Array(result.prefix(limit))
        if result.last == " " { result.removeLast() }
        return result.isEmpty ? nil : String(String.UnicodeScalarView(result))
    }

    private static func decoded(_ text: [Unicode.Scalar]) -> [Unicode.Scalar] {
        var result: [Unicode.Scalar] = []
        var index = 0
        while index < text.count {
            if text[index] == "&",
               let end = text[index...].prefix(12).firstIndex(of: ";"),
               let scalar = referenced(String(String.UnicodeScalarView(text[(index + 1)..<end]))) {
                result.append(scalar)
                index = end + 1
            } else {
                result.append(text[index])
                index += 1
            }
        }
        return result
    }

    /// The character of "amp", "#39" or "#x1F600"; `nil` for a reference that is kept as written.
    private static func referenced(_ name: String) -> Unicode.Scalar? {
        guard name.hasPrefix("#") else { return namedReferences[name] }
        let number = name.dropFirst()
        let hexadecimal = number.first == "x" || number.first == "X"
        let digits = hexadecimal ? number.dropFirst() : number
        guard !digits.isEmpty, digits.allSatisfy({ hexadecimal ? $0.isHexDigit : ("0"..."9").contains($0) }) else {
            return nil
        }
        // Zero, a surrogate or a number past the last code point is replaced.
        let value = UInt32(digits, radix: hexadecimal ? 16 : 10) ?? 0
        return value == 0 ? "\u{FFFD}" : Unicode.Scalar(value) ?? "\u{FFFD}"
    }
}
