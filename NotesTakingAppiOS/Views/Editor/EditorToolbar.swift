import SwiftUI

/// The nine-tool rail in equal-width tiles. Only Format acts in this change; the other tools and the history pair
/// stay visible and disabled. While the format row is open it takes the rail's place.
struct EditorToolbar: View {
    let model: EditorViewModel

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

    }

    var body: some View {
        Group {
            if model.state.formatRowOpen { EditorFormatRow(model: model) } else { rail }
        }
        .padding(.horizontal, 16)
    }

    private var rail: some View {
        HStack(spacing: 0) {
            ForEach(Tool.allCases, id: \.self) { tool in
                let enabled = tool == .format && model.formatEnabled
                Button { model.openFormatRow() } label: {
                    Group {
                        if let icon = tool.icon {
                            Image(systemName: icon).font(.system(size: 18))
                        } else {
                            Text("editor_tool_format_glyph").font(.system(size: 16))
                        }
                    }
                    .frame(maxWidth: .infinity, minHeight: 48)
                    .contentShape(Rectangle())
                }
                .buttonStyle(UndimmedButtonStyle())
                .disabled(!enabled)
                .opacity(enabled ? 1 : 0.38)
                .accessibilityLabel(Text(tool.label))
                .accessibilityIdentifier(tool.identifier)
            }
        }
        .frame(height: 48)
        .background(ThemeColors.surface, in: RoundedRectangle(cornerRadius: 16))
        .foregroundStyle(ThemeColors.textPrimary)
    }
}
