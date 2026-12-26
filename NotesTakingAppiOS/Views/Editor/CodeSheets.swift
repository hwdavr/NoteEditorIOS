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
