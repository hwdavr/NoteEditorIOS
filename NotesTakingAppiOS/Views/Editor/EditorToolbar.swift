import SwiftUI

/// The nine-tool rail. While the format row is open it takes the rail's place.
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
            if model.state.formatRowOpen || showsReadOnlyFormulaRow { EditorFormatRow(model: model) } else { rail }
        }
        .padding(.horizontal, 16)
    }

    private var showsReadOnlyFormulaRow: Bool {
        guard case .readOnly = model.note.access else { return false }
        return !model.state.body.formulas.isEmpty
    }

    private func isEnabled(_ tool: Tool) -> Bool {
        switch tool {
        case .add, .format: model.formatEnabled
        case .checklist: model.formatEnabled
        case .link: model.linkEnabled
        case .undo: model.canUndo
        case .redo: model.canRedo
        default: false
        }
    }

    private func perform(_ tool: Tool) {
        // Any other tool closes the blocks panel and then acts.
        if tool != .add { model.showBlocksPanel(false) }
        switch tool {
        case .add: model.showBlocksPanel(!model.blocksPanelShown)
        case .format: model.openFormatRow()
        case .checklist: model.toggleChecklist()
        case .link: model.openLinkPicker()
        case .undo: model.undo()
        case .redo: model.redo()
        default: break
        }
    }

    private func stateText(_ tool: Tool, active: Bool, open: Bool) -> Text {
        switch tool {
        case .checklist: activeStateText(active)
        case .add: activeStateText(open)
        default: Text(verbatim: "")
        }
    }

    private var rail: some View {
        EditorScrollableRail(height: 48) {
            ForEach(Tool.allCases, id: \.self) { tool in
                let enabled = isEnabled(tool)
                let open = tool == .add && model.blocksPanelShown
                let active = tool == .checklist && model.checklistActive
                Button { perform(tool) } label: {
                    ZStack {
                        if active { ActiveToolTile() }
                        if open {
                            OpenAddGlyph()
                        } else if let icon = tool.icon {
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
                .accessibilityValue(stateText(tool, active: active, open: open))
                .selectedTrait(active || open)
                .accessibilityIdentifier(tool.identifier)
            }
        }
        .foregroundStyle(ThemeColors.textPrimary)
    }
}

/// Add while its panel is open: a white plus on a disc.
private struct OpenAddGlyph: View {
    var body: some View {
        Image(systemName: "plus").font(.system(size: 14, weight: .semibold)).foregroundStyle(ThemeColors.onPrimary)
            .frame(width: 24, height: 24).background(ThemeColors.primary, in: Circle())
    }
}

/// The active tile behind a glyph: a fill, so the state is not told by colour alone.
struct ActiveToolTile: View {
    var body: some View { RoundedRectangle(cornerRadius: 8).fill(AppColors.purple).frame(width: 36, height: 36) }
}

extension View {
    /// An added trait stays on the element after the state is over, unless it is removed.
    func selectedTrait(_ selected: Bool) -> some View {
        accessibilityAddTraits(selected ? .isSelected : []).accessibilityRemoveTraits(selected ? [] : .isSelected)
    }
}

func activeStateText(_ active: Bool) -> Text {
    Text(active ? "editor_format_active" : "editor_format_inactive")
}

struct EditorScrollableRail<Content: View>: View {
    let height: CGFloat
    @ViewBuilder let content: Content

    var body: some View {
        GeometryReader { geometry in
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 0) { content }
                    .frame(width: max(geometry.size.width, 358), height: height)
            }
        }
        .frame(height: height)
        .background(ThemeColors.surface, in: RoundedRectangle(cornerRadius: 16))
    }
}
