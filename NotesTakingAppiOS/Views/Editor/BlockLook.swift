import SwiftUI
import UIKit

/// How a block type's lines look: the text's size and weight, how far it is set in and the height of a one-line block.
struct BlockLook {
    let fontSize: CGFloat
    let weight: UIFont.Weight?
    let indent: CGFloat
    let row: CGFloat
    var endInset: CGFloat = 0
    /// The room that keeps a callout or a quote apart from a different line.
    var margin: CGFloat = 0

    /// The body text size the approved sizes go with.
    static let bodySize: CGFloat = 14
    static let marker: CGFloat = 20
    static let calloutInset: CGFloat = 8
    static let calloutIconTop: CGFloat = 5
    static let calloutCorner: CGFloat = 8
    static let barWidth: CGFloat = 3
    static let barX: CGFloat = 2
}

extension BlockType {
    var look: BlockLook {
        let list = ChecklistBox.indent
        return switch self {
        case .heading1: BlockLook(fontSize: 22, weight: .bold, indent: 0, row: 40)
        case .heading2: BlockLook(fontSize: 19, weight: .bold, indent: 0, row: 36)
        case .heading3: BlockLook(fontSize: 16, weight: .semibold, indent: 0, row: 32)
        case .heading4: BlockLook(fontSize: 14, weight: .semibold, indent: 0, row: 32)
        case .bulleted, .numbered, .todo: BlockLook(fontSize: 14, weight: nil, indent: list, row: 32)
        case .toggle: BlockLook(fontSize: 14, weight: .semibold, indent: list, row: 32)
        case .callout: BlockLook(fontSize: 14, weight: nil, indent: 36, row: 31, endInset: 8, margin: 8)
        case .quote: BlockLook(fontSize: 14, weight: nil, indent: list, row: 29, margin: 8)
        }
    }

    var label: String {
        switch self {
        case .heading1: String(localized: "editor_block_heading_1")
        case .heading2: String(localized: "editor_block_heading_2")
        case .heading3: String(localized: "editor_block_heading_3")
        case .heading4: String(localized: "editor_block_heading_4")
        case .bulleted: String(localized: "editor_block_bulleted")
        case .numbered: String(localized: "editor_block_numbered")
        case .todo: String(localized: "editor_block_todo")
        case .toggle: String(localized: "editor_block_toggle")
        case .callout: String(localized: "editor_block_callout")
        case .quote: String(localized: "editor_block_quote")
        }
    }

    var identifier: String { "editor_line_\(rawValue)" }

    /// A line as a screen reader reads it: its type, then its text.
    func spoken(_ text: String) -> String {
        String(format: String(localized: "editor_block_line_description"), label, text)
    }

    func symbol(number: Int) -> String? {
        switch self {
        case .bulleted: String(localized: "editor_bullet_marker")
        case .numbered: String(format: String(localized: "editor_number_marker"), number)
        default: nil
        }
    }

    func iconName(isOpen: Bool, startsRun: Bool) -> String? {
        switch self {
        case .toggle: isOpen ? "chevron.down" : "chevron.forward"
        case .callout: startsRun ? "info.circle" : nil
        default: nil
        }
    }
}
