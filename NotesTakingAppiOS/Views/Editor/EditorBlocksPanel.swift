import SwiftUI

private struct BlockTile: Identifiable {
    let identifier: String
    let label: LocalizedStringKey
    let icon: String
    var type: BlockType?

    var id: String { identifier }
}

/// Drawn, as the symbol set has no lone "T".
private let headingIcon = ""

private let basicTiles = [
    BlockTile(identifier: "editor_block_text", label: "editor_block_text", icon: "text.alignleft"),
    BlockTile(identifier: "editor_block_heading_1", label: "editor_block_heading_1", icon: headingIcon,
              type: .heading1),
    BlockTile(identifier: "editor_block_heading_2", label: "editor_block_heading_2", icon: headingIcon,
              type: .heading2),
    BlockTile(identifier: "editor_block_heading_3", label: "editor_block_heading_3", icon: headingIcon,
              type: .heading3),
    BlockTile(identifier: "editor_block_heading_4", label: "editor_block_heading_4", icon: headingIcon,
              type: .heading4),
    BlockTile(identifier: "editor_block_bulleted", label: "editor_block_bulleted", icon: "list.bullet",
              type: .bulleted),
    BlockTile(identifier: "editor_block_numbered", label: "editor_block_numbered", icon: "list.number",
              type: .numbered),
    BlockTile(identifier: "editor_block_todo", label: "editor_block_todo", icon: "square", type: .todo),
    BlockTile(identifier: "editor_block_toggle", label: "editor_block_toggle", icon: "chevron.forward",
              type: .toggle),
    BlockTile(identifier: "editor_block_callout", label: "editor_block_callout", icon: "info.circle",
              type: .callout),
    BlockTile(identifier: "editor_block_quote", label: "editor_block_quote", icon: "quote.opening", type: .quote)
]

private let codeTile = "editor_block_code"
private let mermaidTile = "editor_block_mermaid"

private let bookmarkTile = "editor_block_web_bookmark"

/// Code, Web bookmark and Mermaid can be used; the charts are shown so the user knows of them.
private let advancedTiles = [
    BlockTile(identifier: "editor_block_code", label: "editor_block_code",
              icon: "chevron.left.forwardslash.chevron.right"),
    BlockTile(identifier: "editor_block_web_bookmark", label: "editor_block_web_bookmark", icon: "globe"),
    BlockTile(identifier: "editor_block_mermaid", label: "editor_block_mermaid", icon: "square.grid.2x2"),
    BlockTile(identifier: "editor_block_bar_chart", label: "editor_block_bar_chart", icon: "chart.bar"),
    BlockTile(identifier: "editor_block_line_chart", label: "editor_block_line_chart", icon: "chart.xyaxis.line"),
    BlockTile(identifier: "editor_block_pie_chart", label: "editor_block_pie_chart", icon: "chart.pie")
]

/// The block types the Add tool offers, below the toolbar in the keyboard's place.
struct EditorBlocksPanel: View {
    let onPick: (BlockType?) -> Void
    /// `true` asks for a diagram.
    let onSource: (Bool) -> Void
    let onBookmark: () -> Void

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 8) {
                heading("editor_basic_blocks")
                rows(basicTiles) { _ in true }
                heading("editor_advanced_blocks")
                rows(advancedTiles) { [codeTile, bookmarkTile, mermaidTile].contains($0.identifier) }
            }
            .padding(EdgeInsets(top: 4, leading: 16, bottom: 8, trailing: 16))
        }
        .frame(height: 304)
        .background(ThemeColors.surface)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("basic_blocks_panel")
    }

    private func heading(_ title: LocalizedStringKey) -> some View {
        Text(title).font(.system(size: 14, weight: .semibold)).frame(height: 29)
            .accessibilityAddTraits(.isHeader)
    }

    /// Two tiles a row; a tile left alone at the end spans both columns.
    private func rows(_ tiles: [BlockTile], enabled: @escaping (BlockTile) -> Bool) -> some View {
        ForEach(Array(stride(from: 0, to: tiles.count, by: 2)), id: \.self) { first in
            HStack(spacing: 8) {
                ForEach(tiles[first..<min(first + 2, tiles.count)]) { tile in
                    button(tile, enabled: enabled(tile))
                }
            }
        }
    }

    @ViewBuilder private func icon(_ name: String) -> some View {
        if name == headingIcon {
            LetterT().stroke(style: StrokeStyle(lineWidth: 1.6, lineCap: .round, lineJoin: .round))
        } else {
            Image(systemName: name).font(.system(size: 16))
        }
    }

    private func button(_ tile: BlockTile, enabled: Bool) -> some View {
        Button {
            if tile.identifier == codeTile || tile.identifier == mermaidTile {
                onSource(tile.identifier == mermaidTile)
            } else if tile.identifier == bookmarkTile {
                onBookmark()
            } else {
                onPick(tile.type)
            }
        } label: {
            HStack(spacing: 8) {
                icon(tile.icon).frame(width: 20, height: 20)
                    .foregroundStyle(ThemeColors.textSecondary).accessibilityHidden(true)
                Text(tile.label).font(.system(size: 14, weight: .semibold)).lineLimit(1)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 12)
            .frame(maxWidth: .infinity, minHeight: 48)
            .overlay { RoundedRectangle(cornerRadius: 8).strokeBorder(ThemeColors.border, lineWidth: 1) }
            .contentShape(Rectangle())
        }
        .buttonStyle(UndimmedButtonStyle())
        .disabled(!enabled)
        .opacity(enabled ? 1 : 0.38)
        .accessibilityIdentifier(tile.identifier)
    }
}

/// The design's heading glyph, on its 24 grid.
private struct LetterT: Shape {
    func path(in rect: CGRect) -> Path {
        let unit = rect.width / 24
        var path = Path()
        path.addLines([CGPoint(x: 4, y: 7), CGPoint(x: 4, y: 4), CGPoint(x: 20, y: 4), CGPoint(x: 20, y: 7)]
            .map { CGPoint(x: $0.x * unit, y: $0.y * unit) })
        path.move(to: CGPoint(x: 12 * unit, y: 4 * unit))
        path.addLine(to: CGPoint(x: 12 * unit, y: 20 * unit))
        path.move(to: CGPoint(x: 9 * unit, y: 20 * unit))
        path.addLine(to: CGPoint(x: 15 * unit, y: 20 * unit))
        return path
    }
}
