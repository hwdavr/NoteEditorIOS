import SwiftUI

/// The body of a note with code: each run of text lines is one field and each block a card, so a selection stays
/// inside one of them (code-blocks#AC-017). A note without code keeps its single field.
struct EditorSegments: View {
    let model: EditorViewModel
    var bodyFocused: Binding<Bool>
    let size: CGFloat
    let lineSpacing: CGFloat

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                let parts = model.state.body.parts
                ForEach(Array(parts.enumerated()), id: \.element.id) { index, part in
                    if let code = part.code {
                        // Where no text line is, the empty space starts one.
                        if index == 0 || parts[index - 1].code != nil {
                            gap(height: 24) { model.startBodyLine(before: code.id) }
                        }
                        card(part, code)
                        if index == parts.count - 1 {
                            gap(height: 160) { model.startBodyLine(after: code.id) }
                        }
                    } else {
                        text(part)
                    }
                }
            }
            .padding(EdgeInsets(top: 0, leading: 16, bottom: 16, trailing: 16))
        }
        // The checkboxes reach into the screen's margin, so the margin is inside the scrolled area.
        .padding(.horizontal, -16)
        .scrollDismissesKeyboard(.interactively)
    }

    @ViewBuilder private func gap(height: CGFloat, start: @escaping () -> Void) -> some View {
        if model.formatEnabled {
            Color.clear
                .frame(height: height)
                .contentShape(Rectangle())
                .onTapGesture(perform: start)
                .accessibilityElement()
                .accessibilityLabel(Text("editor_code_add_line_label"))
                .accessibilityAddTraits(.isButton)
                .accessibilityAction(.default, start)
                .accessibilityIdentifier("editor_body_gap")
        }
    }

    private func focus(_ partID: String) -> Binding<Bool> {
        Binding(
            get: { bodyFocused.wrappedValue && model.state.focusedPart == partID },
            set: { focused in
                if focused {
                    model.state.focusedPart = partID
                    bodyFocused.wrappedValue = true
                } else if model.state.focusedPart == partID {
                    bodyFocused.wrappedValue = false
                }
            }
        )
    }

    private func card(_ part: BodyPart, _ code: CodeRange) -> some View {
        let text = model.state.body.codeText(code)
        let language = CodeLanguage(stored: code.language)
        return CodeCard(code: text, language: language, copied: model.state.copiedBlock == code.id,
                        chooseLanguage: model.formatEnabled ? { model.showCodeLanguages(code.id) } : nil,
                        showOptions: { model.showCodeOptions(code.id) }, field: { metrics in
            CodeField(
                text: text, selection: model.selection(in: part), editable: model.editable,
                size: metrics.size, lineHeight: metrics.lineHeight, focused: focus(part.id),
                onEdit: { model.partChanged(part.id, text: $0, selection: $1, pasted: $2) },
                onSelection: { model.partSelectionChanged(part.id, $0) },
                label: CodeCardText.name(language), tokens: model.codeTokens(code.id, over: text)
            )
        })
    }

    private func text(_ part: BodyPart) -> some View {
        let text = model.state.body.slice(part.range)
        let selection = model.selection(in: part)
        return FormattedTextView(
            body: text, selection: selection ?? .caret(0), typingMarks: model.activeMarks,
            replaceToken: model.state.replaceToken, editable: model.editable, size: size,
            lineSpacing: lineSpacing, formulaRenderRevision: model.state.formulaRenderRevision,
            formulaModelForSource: model.preparedFormulaRenderModel,
            focused: focus(part.id),
            onEdit: { model.partChanged(part.id, text: $0, selection: $1, pasted: $2) },
            onSelection: { model.partSelectionChanged(part.id, $0) },
            onFormulaTap: { model.openFormula(editingOffset: part.start + $0) },
            canUndo: model.canUndo, canRedo: model.canRedo, onUndo: model.undo, onRedo: model.redo,
            onLinkTap: model.formatEnabled ? nil : { target in Task { await model.openLink(target) } },
            onTick: model.formatEnabled ? { model.toggleTick(at: part.start + $0) } : nil,
            onToggle: { model.toggleOpen(at: part.start + $0) },
            onBackspaceAtStart: { model.backspaceAtPartStart(part.id) },
            onDeleteForwardAtEnd: { model.deleteForwardAtPartEnd(part.id) },
            holdsSelection: selection != nil, isPart: true
        )
        .font(.system(size: size))
    }
}
