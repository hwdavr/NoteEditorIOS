import SwiftUI
import UIKit

/// The options of one code block: Copy, and Delete where the note can be changed (code-blocks#AC-052, AC-053).
struct CodeOptionsOverlay: View {
    let model: EditorViewModel
    let block: String

    var body: some View {
        let deletes = model.formatEnabled
        // The grabber's room above the rows and the home-indicator band below them.
        BottomSheetOverlay(height: 28 + 52 * (deletes ? 2 : 1) + 34, scrim: ThemeColors.scrim,
                           onDismiss: model.dismissCodeOptions, content: {
            VStack(spacing: 0) {
                let empty = model.codeText(block)?.isEmpty != false
                SheetOptionRow("doc.on.doc", "editor_copy_label", "code_option_copy", action: copy)
                    .disabled(empty)
                    .opacity(empty ? 0.38 : 1)
                if deletes {
                    SheetOptionRow("trash", "editor_code_delete", "code_option_delete", tint: ThemeColors.error) {
                        model.removeCode(block)
                    }
                }
            }
            .padding(.horizontal, 24)
            .padding(.top, 28)
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("code_options_sheet")
        })
    }

    private func copy() {
        guard let text = model.codeText(block), !text.isEmpty else { return }
        UIPasteboard.general.string = text
        model.codeCopied(block)
    }
}

/// The sixteen languages of a code block, with the one it has checked (code-blocks#AC-002, AC-041, AC-056).
struct CodeLanguageOverlay: View {
    let model: EditorViewModel
    let block: String

    var body: some View {
        GeometryReader { screen in
            // The approved frame's height, kept below the top of a shorter screen.
            BottomSheetOverlay(height: min(715, screen.size.height * 0.85), scrim: ThemeColors.scrim,
                               onDismiss: model.dismissCodeLanguages, content: { sheet })
        }
        .ignoresSafeArea()
    }

    private var sheet: some View {
        let chosen = CodeLanguage(stored: model.shownBody.code(id: block)?.language)
        return VStack(spacing: 0) {
            Text("editor_code_language_title")
                .font(.system(size: 17, weight: .semibold))
                .frame(maxWidth: .infinity, minHeight: 48)
                .accessibilityAddTraits(.isHeader)
            ScrollView {
                VStack(spacing: 0) {
                    ForEach(CodeLanguage.allCases, id: \.self) { language in
                        row(language, chosen: language == chosen)
                    }
                }
            }
            SheetCancelButton(identifier: "code_language_cancel", action: model.dismissCodeLanguages)
                .padding(EdgeInsets(top: 10, leading: 16, bottom: 34, trailing: 16))
        }
        .padding(.top, 20)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("code_language_sheet")
    }

    private func row(_ language: CodeLanguage, chosen: Bool) -> some View {
        Button {
            model.chooseLanguage(language, for: block)
        } label: {
            HStack(spacing: 12) {
                Text(language.title)
                    .font(.system(size: 16, weight: chosen ? .semibold : .regular))
                    .frame(maxWidth: .infinity, alignment: .leading)
                if chosen {
                    Image(systemName: "checkmark").font(.system(size: 17, weight: .semibold))
                        .foregroundStyle(ThemeColors.primary)
                        .accessibilityHidden(true)
                }
            }
            .padding(.horizontal, 16)
            .frame(minHeight: 56)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(chosen ? .isSelected : [])
        .accessibilityIdentifier("code_language_option")
    }
}
