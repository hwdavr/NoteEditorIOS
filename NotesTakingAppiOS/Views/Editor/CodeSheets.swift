import SwiftUI
import UIKit

/// The options of one code block: Copy, and Delete where the note can be changed (code-blocks#AC-052, AC-053).
struct CodeOptionsOverlay: View {
    let model: EditorViewModel
    let block: String

    var body: some View {
        let deletes = model.formatEnabled
        let diagram = model.shownBody.code(id: block)?.diagram == true
        // The grabber and heading above the rows and the home-indicator band below them.
        BottomSheetOverlay(height: 84 + 52 * (deletes ? 2 : 1) + 34, scrim: ThemeColors.scrim,
                           onDismiss: model.dismissCodeOptions, content: {
            VStack(spacing: 0) {
                let empty = model.codeText(block)?.isEmpty != false
                ItemSheetHeading(
                    title: diagram ? Text("editor_mermaid_title")
                        : Text(CodeLanguage(stored: model.shownBody.code(id: block)?.language).title),
                    subtitle: Text(diagram ? "editor_mermaid_options_label" : "editor_code_options_label")
                )
                .accessibilityIdentifier("code_options_heading")
                SheetOptionRow("doc.on.doc", "editor_copy_label", diagram ? "mermaid_option_copy" : "code_option_copy",
                               action: copy)
                    .disabled(empty)
                    .opacity(empty ? 0.38 : 1)
                if deletes {
                    SheetOptionRow("trash", "editor_code_delete", diagram ? "mermaid_option_delete" : "code_option_delete",
                                   tint: ThemeColors.error) {
                        model.removeCode(block)
                    }
                }
            }
            .padding(.horizontal, 16)
            .padding(.top, 26)
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier(diagram ? "mermaid_options_sheet" : "code_options_sheet")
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
        SheetChoiceList(
            content: .init(
                identifiers: .init(sheet: "code_language_sheet", option: "code_language_option",
                                   cancel: "code_language_cancel"),
                title: "editor_code_language_title", entries: CodeLanguage.allCases,
                chosen: CodeLanguage(stored: model.shownBody.code(id: block)?.language),
                name: { String(localized: $0.title) }
            ),
            onChoose: { model.chooseLanguage($0, for: block) },
            onDismiss: model.dismissCodeLanguages
        )
    }
}
