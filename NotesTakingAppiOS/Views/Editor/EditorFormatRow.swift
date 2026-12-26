import SwiftUI

/// The text-format row: Body, five marks, link, formula and Collapse. Its controls take
/// no focus, so the keyboard and the selection stay as they are.
struct EditorFormatRow: View {
    let model: EditorViewModel

    private static let controls: [FormatControl] = [
        .glyph("body", "editor_format_body_label", .body, "editor_format_body_label"),
        .glyph("bold", "editor_format_bold_label", .mark(.bold), "editor_format_bold_glyph"),
        .glyph("italic", "editor_format_italic_label", .mark(.italic), "editor_format_italic_glyph"),
        .glyph("underline", "editor_format_underline_label", .mark(.underline), "editor_format_underline_glyph"),
        .glyph("strike", "editor_format_strike_label", .mark(.strikethrough), "editor_format_strike_glyph"),
        .icon("link", "editor_tool_link_label", .link, "link"),
        .icon("code", "editor_format_code_label", .mark(.code), "chevron.left.forwardslash.chevron.right"),
        .glyph("formula", "editor_format_formula_label", .formula, "editor_format_formula_glyph"),
        .icon("collapse", "editor_format_collapse_label", .collapse, "chevron.down")
    ]

    var body: some View {
        EditorScrollableRail(height: 52) {
            ForEach(Self.controls) { button($0) }
        }
        .foregroundStyle(ThemeColors.textPrimary)
        .opacity(model.formatEnabled ? 1 : 0.38)
    }

    private func isActive(_ control: FormatControl) -> Bool {
        guard case .mark(let mark) = control.action else { return false }
        return model.activeMarks.contains(mark)
    }

    private func enabled(_ control: FormatControl) -> Bool {
        switch control.action {
        case .link: model.linkEnabled
        case .collapse: model.formatEnabled
        default: model.textToolsEnabled
        }
    }

    /// A control that is off on its own, while the row is not: Link where no link can go, and all but Collapse in code.
    private func isDimmed(_ control: FormatControl) -> Bool {
        guard model.formatEnabled else { return false }
        if case .collapse = control.action { return false }
        return control.action.isLink ? !model.linkEnabled : model.selectionInCode
    }

    private func perform(_ control: FormatControl) {
        switch control.action {
        case .body: model.clearFormatting()
        case .mark(let mark): model.toggle(mark)
        case .collapse: model.collapseFormatRow()
        case .formula: model.openFormula()
        case .link: model.openLinkPicker()
        }
    }

    @ViewBuilder private func button(_ control: FormatControl) -> some View {
        let active = isActive(control)
        Button { perform(control) } label: {
            ZStack {
                if active { ActiveToolTile() }
                glyph(control, active: active)
            }
            .frame(maxWidth: .infinity, minHeight: 48)
            .contentShape(Rectangle())
        }
        .buttonStyle(UndimmedButtonStyle())
        .disabled(!enabled(control))
        // The whole row is already dimmed when nothing can be formatted.
        .opacity(isDimmed(control) ? 0.38 : 1)
        .accessibilityLabel(Text(control.label))
        .accessibilityValue(stateText(control, active: active))
        .selectedTrait(active)
        .accessibilityIdentifier(control.id)
    }

    /// Mark controls announce whether they are active; the others have no state to give.
    private func stateText(_ control: FormatControl, active: Bool) -> Text {
        guard control.action.isMark else { return Text(verbatim: "") }
        return activeStateText(active)
    }

    @ViewBuilder private func glyph(_ control: FormatControl, active: Bool) -> some View {
        let tint = active ? ThemeColors.textPrimary : ThemeColors.textSecondary
        if let icon = control.icon {
            Image(systemName: icon).font(.system(size: 15, weight: .medium)).foregroundStyle(tint)
        } else if let text = control.glyph {
            Text(text).font(.system(size: 14, weight: .medium)).lineLimit(1).minimumScaleFactor(0.6)
                .foregroundStyle(tint)
        }
    }
}

enum FormatAction {
    case body, mark(Mark), formula, link, collapse

    var isLink: Bool { if case .link = self { true } else { false } }
    var isMark: Bool { if case .mark = self { true } else { false } }
}

/// One control of the row; its identifier follows its name.
struct FormatControl: Identifiable {
    let name: String
    let label: LocalizedStringKey
    let action: FormatAction
    var glyph: LocalizedStringKey?
    var icon: String?

    static func glyph(
        _ name: String, _ label: LocalizedStringKey, _ action: FormatAction, _ glyph: LocalizedStringKey
    ) -> FormatControl {
        FormatControl(name: name, label: label, action: action, glyph: glyph)
    }

    static func icon(
        _ name: String, _ label: LocalizedStringKey, _ action: FormatAction, _ icon: String
    ) -> FormatControl {
        FormatControl(name: name, label: label, action: action, icon: icon)
    }

    var id: String { "editor_format_\(name)" }
}
