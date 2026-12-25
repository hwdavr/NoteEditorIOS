import SwiftUI
import UIKit

/// Read-only note text with its block types, for the recovery views. Consecutive plain lines stay one text.
struct BlockText: View {
    let text: StyledText
    let style: MarkStyle
    var supported: Set<String> = []
    var identifier = ""

    /// Toggles open and close here too, on screen only, so that hidden lines can be read and copied.
    @State private var shown: StyledText?

    private var current: StyledText { shown ?? text }

    private struct Part: Identifiable {
        let id: Int
        let block: LineBlock?
        let text: StyledText
    }

    /// Adjacent callout lines, or adjacent quote lines, are one run; any other part is a run of its own.
    private struct Run: Identifiable {
        let id: Int
        let type: BlockType?
        var parts: [Part]
    }

    private var parts: [Part] {
        guard !current.blocks.isEmpty else { return [Part(id: 0, block: nil, text: current)] }
        var result: [Part] = []
        var plainStart: Int?
        var start = 0
        let hidden = current.hiddenLines
        func endPlain(at end: Int) {
            if let from = plainStart { result.append(Part(id: from, block: nil, text: current.slice(from..<end))) }
            plainStart = nil
        }
        while start <= current.length {
            if let skipped = hidden.first(where: { $0.holds(start) }) {
                endPlain(at: skipped.start)
                start = skipped.end + 1
                continue
            }
            let line = current.lineRange(from: start)
            if let block = current.block(containing: start) {
                endPlain(at: max(start - 1, 0))
                result.append(Part(id: start, block: block, text: current.slice(line)))
            } else if plainStart == nil {
                plainStart = start
            }
            start = line.upperBound + 1
        }
        endPlain(at: current.length)
        return result
    }

    private var runs: [Run] {
        parts.reduce(into: []) { runs, part in
            let type = part.block?.type
            if type?.look.margin ?? 0 > 0, runs.last?.type == type {
                runs[runs.count - 1].parts.append(part)
            } else {
                runs.append(Run(id: part.id, type: type, parts: [part]))
            }
        }
    }

    var body: some View {
        let numbers = current.lineNumbers()
        VStack(alignment: .leading, spacing: 0) {
            ForEach(runs) { run in
                VStack(alignment: .leading, spacing: 0) {
                    ForEach(run.parts) { part in
                        if let block = part.block {
                            typedLine(part.text, block: block, number: numbers[block.start] ?? 1,
                                      first: part.id == run.id)
                        } else {
                            // 24 pt lines as in the recovery frames: 7 pt spacing, 3.5 pt above and below.
                            drawn(part.text).padding(.vertical, 3.5)
                        }
                    }
                }
                .frame(maxWidth: run.type == .callout ? .infinity : nil, alignment: .leading)
                .background(alignment: .leading) { decoration(run.type) }
                .padding(.vertical, run.type?.look.margin ?? 0)
            }
        }
        .onChange(of: text) { shown = nil }
    }

    @ViewBuilder private func decoration(_ type: BlockType?) -> some View {
        if type == .callout {
            RoundedRectangle(cornerRadius: BlockLook.calloutCorner).fill(ThemeColors.calloutFill)
        } else if type == .quote {
            Rectangle().fill(ThemeColors.textSecondary).frame(width: BlockLook.barWidth)
                .padding(.leading, BlockLook.barX)
        }
    }

    private func typedLine(_ line: StyledText, block: LineBlock, number: Int, first: Bool) -> some View {
        let type = block.type
        let look = type.look
        let inset = type == .callout ? BlockLook.calloutInset : 0
        let row = HStack(alignment: .top, spacing: 0) {
            if look.indent > 0 {
                marker(line, block: block, number: number, first: first)
                    .frame(width: BlockLook.marker, height: look.row)
                    .padding(.leading, inset)
                    .frame(width: look.indent, alignment: .leading)
            }
            drawn(line, type: type).padding(.vertical, style.padding(for: type)).padding(.trailing, look.endInset)
        }
        return Group {
            if type == .todo {
                row
            } else {
                row.accessibilityElement(children: .ignore)
                    .accessibilityLabel(Text(verbatim: type.spoken(line.spokenLine(from: 0))))
                    .accessibilityIdentifier(type.identifier)
            }
        }
    }

    @ViewBuilder private func marker(_ line: StyledText, block: LineBlock, number: Int, first: Bool) -> some View {
        if block.type == .todo {
            Image(uiImage: ChecklistBox.image(checked: block.checked))
                .opacity(ChecklistBox.disabledOpacity)
                .accessibilityLabel(Text(verbatim: line.spokenLine(from: 0)))
                .accessibilityValue(Text(verbatim: ChecklistBox.accessibilityValue(checked: block.checked)))
                .accessibilityRemoveTraits(.isImage)
                .accessibilityIdentifier("editor_checkbox")
        } else if let symbol = block.type.symbol(number: number) {
            Text(verbatim: symbol).font(.system(size: block.type == .bulleted ? 18 : style.size))
        } else if block.type == .toggle, let name = block.type.iconName(isOpen: block.isOpen, startsRun: first) {
            Button { shown = current.togglingOpen(at: block.start) } label: {
                Image(systemName: name).foregroundStyle(ThemeColors.textPrimary)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(Text(verbatim: line.spokenLine(from: 0)))
            .accessibilityValue(Text(block.isOpen ? "editor_toggle_open" : "editor_toggle_closed"))
            .accessibilityIdentifier("editor_toggle")
        } else if let name = block.type.iconName(isOpen: block.isOpen, startsRun: first) {
            Image(systemName: name)
                .foregroundStyle(block.type == .callout ? ThemeColors.primary : ThemeColors.textPrimary)
        }
    }

    private func drawn(_ part: StyledText, type: BlockType? = nil) -> some View {
        // A blank line keeps its height.
        Text(part.isEmpty ? AttributedString(" ") : style.swiftUIText(part, supported: supported))
            .font(Font(style.font(for: [], in: type))).lineSpacing(style.lineSpacing)
            .accessibilityIdentifier(identifier)
    }
}
