import SwiftUI

/// The body of a note with code: each run of text lines is one field and each block a card, so a selection stays
/// inside one of them (code-blocks#AC-017). A note without code keeps its single field.
struct EditorSegments: View {
    let model: EditorViewModel
    var bodyFocused: Binding<Bool>
    let size: CGFloat
    let lineSpacing: CGFloat
    @Environment(\.openURL) private var openURL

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
                        if let details = code.bookmark {
                            bookmarkCard(code, details)
                        } else if code.diagram {
                            diagramCard(part, code)
                        } else {
                            card(part, code)
                        }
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

    private func bookmarkCard(_ code: CodeRange, _ details: BookmarkDetails) -> some View {
        BookmarkCard(
            details: details, address: model.state.body.codeText(code), open: { open(code.id) },
            showActions: model.formatEnabled ? { model.showBookmarkActions(code.id) } : nil,
            returnsFocus: model.state.bookmarkPrompt == .actions(code.id)
        )
    }

    private func open(_ id: String) {
        bodyFocused.wrappedValue = false
        openBookmark(model, id, with: openURL)
    }

    private func diagramCard(_ part: BodyPart, _ code: CodeRange) -> some View {
        let source = model.state.body.codeText(code)
        let view = MermaidView(
            chart: model.showsChart(code.id), render: model.render(of: code.id),
            sourceEnabled: model.sourceReachable(code.id),
            show: { show(code.id, chart: $0) }, fullScreen: { model.openViewer(code.id) }
        )
        return MermaidCard(source: source, copied: model.state.copiedBlock == code.id,
                           optionsEnabled: !model.chartsOnly,
                           showOptions: { model.showCodeOptions(code.id) }, view: view,
                           chooseTemplate: model.formatEnabled ? { choose($0, for: code.id) } : nil,
                           field: { metrics in
            CodeField(
                text: source, selection: model.selection(in: part), editable: model.editable,
                size: metrics.size, lineHeight: metrics.lineHeight, focused: focus(part.id),
                onEdit: { model.partChanged(part.id, text: $0, selection: $1, pasted: $2) },
                onSelection: { model.partSelectionChanged(part.id, $0) },
                label: String(localized: "editor_mermaid_title"), identifier: "mermaid_source"
            )
            .overlay(alignment: .topLeading) {
                if source.isEmpty {
                    Text("editor_mermaid_source_hint")
                        .font(.system(size: metrics.size, design: .monospaced))
                        .foregroundStyle(ThemeColors.textSecondary)
                        .frame(height: metrics.lineHeight, alignment: .bottom)
                        .allowsHitTesting(false)
                        .accessibilityHidden(true)
                }
            }
        })
    }

    private func show(_ id: String, chart: Bool) {
        if chart {
            // The word being composed joins the source before it is drawn, and the keyboard goes with the field.
            UIApplication.shared.sendAction(#selector(UITextView.unmarkText), to: nil, from: nil, for: nil)
            bodyFocused.wrappedValue = false
        }
        model.showDiagram(id, chart: chart)
    }

    /// A word the input method still holds is part of the source before a starter is.
    private func choose(_ template: MermaidTemplate, for id: String) {
        UIApplication.shared.sendAction(#selector(UITextView.unmarkText), to: nil, from: nil, for: nil)
        model.chooseTemplate(template, for: id)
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
