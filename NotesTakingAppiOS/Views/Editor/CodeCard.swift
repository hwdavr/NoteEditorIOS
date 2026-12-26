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
                numbers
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
            if copied {
                Label("editor_code_copied", systemImage: "checkmark")
                    .font(.system(size: size)).foregroundStyle(ThemeColors.textSecondary)
                    .accessibilityIdentifier("code_copied")
            }
            Button(action: showOptions) {
                Image(systemName: "ellipsis").font(.system(size: 17, weight: .medium))
                    .frame(width: 48, height: 48).contentShape(Rectangle())
            }
            .buttonStyle(UndimmedButtonStyle())
            .accessibilityLabel(Text("editor_code_options_label"))
            .accessibilityIdentifier("code_more")
        }
    }

    /// Read with the code itself, so they are not offered on their own.
    private var numbers: some View {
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
