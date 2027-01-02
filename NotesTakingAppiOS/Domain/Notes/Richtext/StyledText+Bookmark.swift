import Foundation

/// Bookmarks are the third kind of protected block: the range's text is the saved address, and no field edits it.
extension StyledText {
    /// The bookmark with this identity that can be opened and changed.
    func bookmark(id: String) -> CodeRange? {
        code(id: id).flatMap { $0.bookmark?.isAvailable == true ? $0 : nil }
    }

    /// `offset` or, inside a bookmark, the nearest place in the text before it, else after it. A note of bookmarks
    /// alone has no such place and keeps `offset`.
    func textPosition(_ offset: Int) -> Int {
        guard code(containing: offset)?.bookmark != nil else { return offset }
        let text = parts.filter { $0.code == nil }
        return text.last { $0.end < offset }?.end ?? text.first { $0.start > offset }?.start ?? offset
    }

    /// Both ends of a selection moved to where a field can hold them.
    func textSelection(_ selection: TextSelection) -> TextSelection {
        TextSelection(start: textPosition(selection.start), end: textPosition(selection.end))
    }

    /// A bookmark after the block that holds `focus`, opening it first when it is a closed toggle, or at the end of the
    /// note when no block had focus. A blank focused line is kept and the cursor stays where it was
    /// (web-bookmarks#AC-005, AC-006).
    func insertingBookmark(at focus: Int?, id: String, address: String, details: BookmarkDetails) -> BodyEdit {
        let cursor = focus.map { min(max($0, 0), length) }
        let inside = cursor.flatMap { code(containing: $0) }
        let end = cursor.map { inside?.end ?? lineRange(from: lineStart(of: $0)).upperBound } ?? length
        let closed = cursor.map { offset in
            inside == nil && blocks.contains { $0.start == lineStart(of: offset) && $0.type == .toggle && !$0.isOpen }
        } ?? false
        let open = closed ? togglingOpen(at: lineStart(of: cursor ?? 0)) : self
        let size = address.utf16.count
        let added = CodeRange(id: id, start: end + 1, end: end + 1 + size, language: nil, bookmark: details)
        let moved = codes.map { $0.start > end ? $0.shifted(by: size + 1) : $0 }
        let body = open.splicing(at: end, removing: 0, inserting: "\n" + address, codes: moved + [added])
        return BodyEdit(text: body, selection: .caret(body.textPosition(cursor ?? end)))
    }

    /// The bookmark with another address and its details, in place; `nil` when it is gone or the address is the same.
    func settingBookmark(_ id: String, address: String, details: BookmarkDetails) -> BodyEdit? {
        guard let block = code(id: id), block.bookmark != nil,
              let edit = replacingBlockSource(id, with: address) else { return nil }
        let changed = edit.text.codes.map { range in
            var range = range
            if range.id == id { range.bookmark = details }
            return range
        }
        let body = edit.text.splicing(at: block.start, removing: 0, inserting: "", codes: changed)
        return BodyEdit(text: body, selection: .caret(body.textPosition(block.start)))
    }
}
