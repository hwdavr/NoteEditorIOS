import SwiftUI

/// One code block: its language, its options and its numbered lines, which do not wrap (code-blocks#AC-011, AC-012).
struct CodeCard<Field: View>: View {
    let code: String
    let language: CodeLanguage
    let copied: Bool
    /// `nil` where the language cannot be changed; the header then only names it.
    var chooseLanguage: (() -> Void)?
    let showOptions: () -> Void
    @ViewBuilder let field: (CodeMetrics) -> Field

    @ScaledMetric(relativeTo: .body) private var size: CGFloat = 13
    @ScaledMetric(relativeTo: .body) private var lineHeight: CGFloat = 20
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            header
            Rectangle().fill(ThemeColors.border).frame(height: 1)
            HStack(alignment: .top, spacing: 12) {
                CodeLineNumbers(code: code, size: size, lineHeight: lineHeight)
                field(CodeMetrics(size: size, lineHeight: lineHeight))
            }
            .padding(EdgeInsets(top: 8, leading: 12, bottom: 8, trailing: 12))
        }
        .background(ThemeColors.background, in: RoundedRectangle(cornerRadius: 18))
        .overlay { RoundedRectangle(cornerRadius: 18).strokeBorder(ThemeColors.border, lineWidth: 1) }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(Text(verbatim: CodeCardText.name(language)))
        .accessibilityIdentifier("code_block")
    }

    /// With large text the controls wrap below the language name rather than clip.
    private var header: some View {
        let layout = typeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 0)) : AnyLayout(HStackLayout(spacing: 8))
        return layout {
            languageName
            controls
        }
        .padding(.leading, 16)
    }

    @ViewBuilder private var languageName: some View {
        if let chooseLanguage {
            Button(action: chooseLanguage) {
                HStack(spacing: 4) {
                    name
                    Image(systemName: "chevron.down").font(.system(size: 13, weight: .semibold))
                        .accessibilityHidden(true)
                }
                .frame(minWidth: 48, minHeight: 48, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(UndimmedButtonStyle())
            .accessibilityIdentifier("code_language")
            .frame(maxWidth: .infinity, alignment: .leading)
        } else {
            name
                .frame(maxWidth: .infinity, minHeight: 48, alignment: .leading)
                .accessibilityIdentifier("code_language")
        }
    }

    private var name: some View {
        Text(language.title).font(.system(size: 14, weight: .semibold))
    }

    private var controls: some View {
        HStack(spacing: 4) {
            if copied { CopiedNote(size: size) }
            CardOptionsButton(label: "editor_code_options_label", identifier: "code_more", action: showOptions)
        }
    }
}

/// The numbers beside a block's lines. Read with the code itself, so they are not offered on their own.
private struct CodeLineNumbers: View {
    let code: String
    let size: CGFloat
    let lineHeight: CGFloat

    var body: some View {
        VStack(alignment: .trailing, spacing: 0) {
            ForEach(Array(1...code.components(separatedBy: "\n").count), id: \.self) { number in
                Text(verbatim: String(number))
                    .font(.system(size: size, design: .monospaced))
                    .foregroundStyle(ThemeColors.textSecondary)
                    // The code's text sits at the bottom of its line.
                    .frame(height: lineHeight, alignment: .bottom)
            }
        }
        .accessibilityHidden(true)
    }
}

/// The scaled text size and line height that the numbers and the code share.
struct CodeMetrics {
    let size: CGFloat
    let lineHeight: CGFloat
}

enum CodeCardText {
    /// "Code, Plain Text": what a screen reader calls a block and its field.
    static func name(_ language: CodeLanguage) -> String {
        String(format: String(localized: "editor_code_block_label"), String(localized: language.title))
    }
}

extension CodeLanguage {
    var title: LocalizedStringResource {
        let key = "editor_code_language_" + (self == .plaintext ? "plain" : rawValue)
        return LocalizedStringResource(String.LocalizationValue(key))
    }
}

/// One Mermaid block: its numbered source, its options and, where the note can be changed, the four starters
/// (mermaid-diagrams#AC-002).
struct MermaidCard<Field: View>: View {
    let source: String
    let copied: Bool
    let showOptions: () -> Void
    /// `nil` where the source cannot be changed.
    var chooseTemplate: ((MermaidTemplate) -> Void)?
    @ViewBuilder let field: (CodeMetrics) -> Field

    var body: some View {
        MermaidFrame {
            HStack(spacing: 8) {
                Label("editor_block_mermaid", systemImage: "point.3.connected.trianglepath.dotted")
                    .font(.system(size: 14, weight: .semibold))
                    .frame(maxWidth: .infinity, minHeight: 48, alignment: .leading)
                if copied { CopiedNote() }
                CardOptionsButton(label: "editor_mermaid_options_label", identifier: "mermaid_more",
                                  action: showOptions)
            }
            .padding(.leading, 16)
            // The source view is the selected one; its filled shape says so without relying on color.
            Text("editor_mermaid_edit_code")
                .font(.system(size: 14, weight: .semibold))
                .padding(.horizontal, 24)
                .frame(minHeight: 40)
                .background(ThemeColors.primary.opacity(0.12), in: RoundedRectangle(cornerRadius: 8))
                .accessibilityAddTraits(.isSelected)
                .accessibilityIdentifier("mermaid_edit_code")
                .padding(.horizontal, 8)
            MermaidSource(source: source, field: field)
            if let chooseTemplate { MermaidTemplateRow(choose: chooseTemplate) }
        }
    }
}

/// A diagram of a kept draft: its source can be selected and copied, never edited (mermaid-diagrams#AC-022).
struct MermaidDraftCard<Field: View>: View {
    let source: String
    let copied: Bool
    let copy: () -> Void
    @ViewBuilder let field: (CodeMetrics) -> Field

    var body: some View {
        MermaidFrame {
            HStack(spacing: 8) {
                Text("editor_mermaid_draft_source")
                    .font(.system(size: 14, weight: .semibold))
                    .frame(maxWidth: .infinity, minHeight: 48, alignment: .leading)
                    .accessibilityAddTraits(.isHeader)
                if copied { CopiedNote() }
                Button(action: copy) {
                    Text("editor_copy_label").font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(ThemeColors.primary)
                        .frame(minWidth: 48, minHeight: 48).contentShape(Rectangle())
                }
                .buttonStyle(UndimmedButtonStyle())
                .accessibilityIdentifier("mermaid_draft_copy")
            }
            .padding(EdgeInsets(top: 0, leading: 16, bottom: 0, trailing: 8))
            MermaidSource(source: source, field: field)
        }
    }
}

private struct MermaidFrame<Content: View>: View {
    @ViewBuilder let content: () -> Content

    var body: some View {
        VStack(alignment: .leading, spacing: 0, content: content)
            .background(ThemeColors.surface, in: RoundedRectangle(cornerRadius: 18))
            .overlay { RoundedRectangle(cornerRadius: 18).strokeBorder(ThemeColors.border, lineWidth: 1) }
            .accessibilityElement(children: .contain)
            .accessibilityLabel(Text("editor_mermaid_title"))
            .accessibilityIdentifier("mermaid_block")
    }
}

private struct CopiedNote: View {
    var size: CGFloat = 13

    var body: some View {
        Label("editor_code_copied", systemImage: "checkmark")
            .font(.system(size: size)).foregroundStyle(ThemeColors.textSecondary)
            .accessibilityIdentifier("code_copied")
    }
}

private struct CardOptionsButton: View {
    let label: LocalizedStringKey
    let identifier: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: "ellipsis").font(.system(size: 17, weight: .medium))
                .frame(width: 48, height: 48).contentShape(Rectangle())
        }
        .buttonStyle(UndimmedButtonStyle())
        .accessibilityLabel(Text(label))
        .accessibilityIdentifier(identifier)
    }
}

private struct MermaidSource<Field: View>: View {
    let source: String
    let field: (CodeMetrics) -> Field

    @ScaledMetric(relativeTo: .body) private var size: CGFloat = 13
    @ScaledMetric(relativeTo: .body) private var lineHeight: CGFloat = 20

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            CodeLineNumbers(code: source, size: size, lineHeight: lineHeight)
            field(CodeMetrics(size: size, lineHeight: lineHeight))
        }
        .padding(EdgeInsets(top: 8, leading: 12, bottom: 8, trailing: 12))
        .background(ThemeColors.background, in: RoundedRectangle(cornerRadius: 12))
        .overlay { RoundedRectangle(cornerRadius: 12).strokeBorder(ThemeColors.border, lineWidth: 1) }
        .padding(8)
    }
}

/// The four wrap where they do not fit, each with a full touch target.
private struct MermaidTemplateRow: View {
    let choose: (MermaidTemplate) -> Void

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 8) { buttons(MermaidTemplate.allCases) }
            VStack(spacing: 8) {
                HStack(spacing: 8) { buttons(Array(MermaidTemplate.allCases.prefix(2))) }
                HStack(spacing: 8) { buttons(Array(MermaidTemplate.allCases.suffix(2))) }
            }
        }
        .padding(EdgeInsets(top: 0, leading: 8, bottom: 8, trailing: 8))
    }

    private func buttons(_ templates: [MermaidTemplate]) -> some View {
        ForEach(templates, id: \.self) { template in
            Button { choose(template) } label: {
                Text(template.label).font(.system(size: 14, weight: .semibold)).lineLimit(1).fixedSize()
                    .padding(.horizontal, 10)
                    .frame(maxWidth: .infinity, minHeight: 48)
                    .background(AppColors.gray, in: RoundedRectangle(cornerRadius: 8))
            }
            .buttonStyle(UndimmedButtonStyle())
            .accessibilityIdentifier(template.identifier)
        }
    }
}

private extension MermaidTemplate {
    var label: LocalizedStringKey {
        switch self {
        case .flowchart: "editor_mermaid_template_flowchart"
        case .sequence: "editor_mermaid_template_sequence"
        case .classDiagram: "editor_mermaid_template_class"
        case .state: "editor_mermaid_template_state"
        }
    }

    var identifier: String {
        switch self {
        case .flowchart: "mermaid_template_flowchart"
        case .sequence: "mermaid_template_sequence"
        case .classDiagram: "mermaid_template_class"
        case .state: "mermaid_template_state"
        }
    }
}
