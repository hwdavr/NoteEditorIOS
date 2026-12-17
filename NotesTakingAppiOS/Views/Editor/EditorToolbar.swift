import SwiftUI

/// The deferred nine-tool rail: seven scrolling tools and fixed Undo and Redo, all disabled.
struct EditorToolbar: View {
    private enum Tool: String, CaseIterable {
        case add, format, checklist, link, mention, comment, smile, undo, redo

        /// `nil` is drawn as the "Aa" glyph.
        var icon: String? {
            switch self {
            case .add: "plus.circle"
            case .format: nil
            case .checklist: "checkmark.square"
            case .link: "link"
            case .mention: "at"
            case .comment: "bubble"
            case .smile: "face.smiling"
            case .undo: "arrow.uturn.backward"
            case .redo: "arrow.uturn.forward"
            }
        }

        var label: LocalizedStringKey {
            switch self {
            case .add: "editor_tool_add_label"
            case .format: "editor_tool_format_label"
            case .checklist: "editor_checklist_label"
            case .link: "editor_tool_link_label"
            case .mention: "editor_tool_mention_label"
            case .comment: "editor_add_comment"
            case .smile: "editor_tool_smile_label"
            case .undo: "editor_undo_label"
            case .redo: "editor_redo_label"
            }
        }

        var identifier: String { "editor_tool_\(rawValue)" }

        /// Undo and Redo stay put; the others scroll.
        var fixed: Bool { self == .undo || self == .redo }
    }

    var body: some View {
        HStack(spacing: 6) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    ForEach(Tool.allCases.filter { !$0.fixed }, id: \.self) { button($0, width: 36) }
                }
                .padding(.leading, 2)
            }
            ForEach(Tool.allCases.filter(\.fixed), id: \.self) { button($0, width: 28) }
        }
        .frame(height: 48)
        .background(ThemeColors.surface, in: RoundedRectangle(cornerRadius: 16))
        .foregroundStyle(ThemeColors.textPrimary)
        .opacity(0.38)
        .padding(.horizontal, 16)
    }

    private func button(_ tool: Tool, width: CGFloat) -> some View {
        Button {} label: {
            Group {
                if let icon = tool.icon {
                    Image(systemName: icon).font(.system(size: 18))
                } else {
                    Text("editor_tool_format_glyph").font(.system(size: 16))
                }
            }
            .frame(width: width, height: 36)
        }
        .buttonStyle(UndimmedButtonStyle())
        .disabled(true)
        .accessibilityLabel(Text(tool.label))
        .accessibilityIdentifier(tool.identifier)
    }
}
