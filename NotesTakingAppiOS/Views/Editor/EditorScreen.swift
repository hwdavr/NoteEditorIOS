import SwiftUI

struct EditorScreen: View {
    @State var model: EditorViewModel
    @FocusState private var focused: Field?
    /// The body is a UIKit text view, so its focus is tracked beside the SwiftUI title focus.
    @State private var bodyFocused = false
    fileprivate enum Field { case title, body }

    var body: some View {
        EditorContent(model: model, focused: $focused, bodyFocused: $bodyFocused)
            .modifier(CodeBlockPresentation(model: model, bodyFocused: $bodyFocused,
                                            dismissKeyboard: dismissKeyboard))
            // The panel takes the keyboard's place; a tap on the title or the text closes it.
            .onChange(of: model.blocksPanelShown) { _, shown in
                guard shown else { return }
                model.holdBodyFocus(bodyFocused)
                dismissKeyboard()
            }
            .onChange(of: model.addressSession != nil) { _, shown in if shown { dismissKeyboard() } }
            .onChange(of: model.state.bookmarkPrompt) { _, prompt in if prompt != nil { dismissKeyboard() } }
            .onChange(of: bodyFocused) { _, typing in if typing { model.showBlocksPanel(false) } }
            .onChange(of: focused) { _, field in if field == .title { model.showBlocksPanel(false) } }
            .onChange(of: model.state.saveError) { _, failed in if failed { dismissKeyboard() } }
            .onChange(of: model.state.conflict) { _, step in if step != nil && step != .latest { dismissKeyboard() } }
            .onChange(of: model.state.leaveError) { _, failed in if failed { dismissKeyboard() } }
            .onChange(of: model.state.formulaSheet != nil) { _, shown in if shown { dismissKeyboard() } }
            .onChange(of: model.state.linkPicker != nil) { _, shown in if shown { dismissKeyboard() } }
            .task {
                model.onAnnouncement = EditorAnnouncer.announce
                // Coming back from a linked note keeps what is on screen.
                if model.state.phase == .loading { await model.load() }
            }
            .navigationBarBackButtonHidden()
            // A screen that goes away ends its lookup; the unfinished address stays for when it comes back.
            .onDisappear(perform: model.retireBookmarkLookup)
            .overlay {
                if model.state.more {
                    BottomSheetOverlay(height: 546, scrim: ThemeColors.scrim, onDismiss: dismissMore) {
                        EditorMoreSheet(model: model)
                    }
                }
            }
            .overlay {
                if let sheet = model.state.formulaSheet {
                    FormulaSheetOverlay(model: model, sheet: sheet)
                }
            }
            .overlay { BookmarkOverlays(model: model) }
            .overlay { EditorActionOverlays(model: model) }
            // Over the editor rather than pushed from it, so the editor keeps its text and history.
            .accessibilityHidden(model.state.linkPicker != nil)
            .overlay {
                if let picker = model.state.linkPicker {
                    LinkPickerScreen(model: picker, onBack: model.closeLinkPicker) { note in
                        model.insertLink(
                            targetId: note.id, title: note.title ?? String(localized: "home_untitled_note_label")
                        )
                    }
                }
            }
    }

    private func dismissKeyboard() {
        focused = nil
        bodyFocused = false
    }

    private func dismissMore() {
        if !model.actionRunning { model.showMore(false) }
    }
}

/// The sheets of a code block, and the keyboard around them.
private struct CodeBlockPresentation: ViewModifier {
    let model: EditorViewModel
    var bodyFocused: Binding<Bool>
    let dismissKeyboard: () -> Void

    private var viewerShown: Binding<Bool> {
        Binding(get: { model.state.diagrams.viewer != nil }, set: { if !$0 { model.closeViewer() } })
    }

    func body(content: Content) -> some View {
        content
            .onChange(of: model.state.codeSheet != nil) { _, shown in if shown { dismissKeyboard() } }
            .onChange(of: model.state.languageSheet != nil) { _, shown in if shown { dismissKeyboard() } }
            .onChange(of: model.state.keyboardRequest) { _, _ in bodyFocused.wrappedValue = true }
            .fullScreenCover(isPresented: viewerShown) { DiagramViewer(model: model) }
            .overlay {
                if let block = model.state.codeSheet { CodeOptionsOverlay(model: model, block: block) }
                if let block = model.state.languageSheet { CodeLanguageOverlay(model: model, block: block) }
            }
    }
}

private struct EditorContent: View {
    let model: EditorViewModel
    var focused: FocusState<EditorScreen.Field?>.Binding
    var bodyFocused: Binding<Bool>

    var body: some View {
        VStack(spacing: 0) {
            header
            if model.showsDraftBanner { EditorDraftBanner(retry: model.retry) }
            Group {
                switch model.state.phase {
                case .loading: EditorSkeleton()
                case .loadError: EditorLoadErrorView(retry: model.retryLoad)
                case .ready: ready
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        // The frames place content from their own 62 pt status band down to the screen's bottom edge.
        .padding(.top, DesignChrome.statusBarHeight)
        .ignoresSafeArea(.container, edges: .vertical)
        .background(ThemeColors.background)
        .foregroundStyle(ThemeColors.textPrimary)
        // Outside the header and content, so the scrim covers the whole screen.
        .overlay { dialog }
    }

    private var header: some View {
        HStack(spacing: 0) {
            Button(action: goBack) { headerIcon("chevron.left") }
                .accessibilityLabel(Text("editor_back_label")).accessibilityIdentifier("editor_back")
            EditorStatusSlot(status: model.topBarStatus)
            Button { focused.wrappedValue = nil; bodyFocused.wrappedValue = false; model.showMore(true) } label: {
                headerIcon("ellipsis").contentShape(Rectangle())
            }
                .buttonStyle(UndimmedButtonStyle())
                .frame(width: 48, height: 48)
                .disabled(showsSkeleton)
                .accessibilityLabel(Text("editor_more_label")).accessibilityIdentifier("editor_more")
        }
        .padding(.horizontal, 3)
        .padding(.top, 4)
        .padding(.bottom, 5)
    }

    /// Back closes an open blocks panel before it leaves.
    private func goBack() {
        if model.blocksPanelShown { model.showBlocksPanel(false) } else { model.leave() }
    }

    /// While the skeleton shows, More is visible and inert.
    private var showsSkeleton: Bool { model.state.phase == .loading || model.state.conflict == .loadingLatest }

    private func headerIcon(_ name: String) -> some View {
        Image(systemName: name).font(.system(size: 19, weight: .medium)).frame(width: 48, height: 48)
    }

    /// The header stays usable under the dialogs, so Back leaves with the draft kept.
    @ViewBuilder private var ready: some View {
        switch model.state.conflict {
        case .draft: page(toolbar: false) { ConflictDraftView(model: model) }
        case .loadingLatest: EditorSkeleton()
        default:
            page(toolbar: model.state.conflict != .latestError) {
                EditorPage(model: model, focused: focused, bodyFocused: bodyFocused)
            }
        }
    }

    /// The white page over the bottom band. The band leaves while the keyboard is open.
    private func page(toolbar: Bool, @ViewBuilder content: () -> some View) -> some View {
        VStack(spacing: 0) {
            content()
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                .background(ThemeColors.surface)
            // The toolbar or format row stays above the keyboard while the body is focused; the title hides it.
            if focused.wrappedValue != .title {
                let typing = bodyFocused.wrappedValue
                // With the keyboard or the blocks panel below it, the band is only as tall as the rail.
                let compact = typing || model.blocksPanelShown
                VStack(spacing: 0) {
                    if toolbar {
                        if typing, let link = model.linkAtCursor {
                            EditorLinkBar(open: { Task { await model.openLink(link.targetId) } },
                                          remove: model.removeLink)
                        }
                        EditorToolbar(model: model)
                    }
                }
                .frame(maxWidth: .infinity, minHeight: compact ? 0 : 54, alignment: .top)
                .padding(.top, compact ? 4 : 7)
                .padding(.bottom, compact && toolbar ? 4 : 0)
                if toolbar && model.blocksPanelShown {
                    EditorBlocksPanel(onPick: model.setBlockType, onSource: { model.insertCode(diagram: $0) },
                                      onBookmark: model.addBookmark)
                }
            }
        }
        .accessibilityHidden(hasDialog)
    }

    private var hasDialog: Bool { dialog != nil }

    private var dialog: EditorDialog? {
        if model.state.leaveError {
            return EditorDialog(title: "editor_draft_error_title", message: "editor_draft_error_message", actions: [
                .init("editor_discard_label", "editor_draft_discard", destructive: true, model.discardAndLeave),
                .init("editor_retry_label", "editor_draft_retry", model.retry)
            ])
        }
        guard model.state.phase == .ready else { return nil }
        if model.state.pendingTemplate != nil && model.formatEnabled { return templateDialog }
        if model.state.saveError {
            return EditorDialog(title: "editor_save_error_title", message: "editor_draft_kept", actions: [
                .init("editor_retry_label", "editor_retry", model.retrySave)
            ])
        }
        if let bookmarkDialog { return bookmarkDialog }
        switch model.state.conflict {
        case .dialog:
            return EditorDialog(title: "editor_conflict_title", message: "editor_conflict_message", style: .conflict,
                                actions: [
                                    .init("editor_view_draft", "editor_view_draft", model.viewDraft),
                                    .init("editor_view_latest", "editor_view_latest", model.viewLatest)
                                ])
        case .latestError:
            return EditorDialog(title: "editor_latest_error_title", message: "editor_draft_kept", actions: [
                .init("editor_view_draft", "editor_view_draft", model.viewDraft),
                .init("editor_retry_label", "editor_latest_retry", model.viewLatest)
            ])
        default: return linkDialog
        }
    }

    private var bookmarkDialog: EditorDialog? {
        switch model.state.bookmarkPrompt {
        case .confirmDelete where model.formatEnabled:
            EditorDialog(title: "bookmark_delete_title", message: "bookmark_delete_message",
                         identifier: "bookmark_delete_dialog",
                         actionSpacing: 16, onOutside: model.dismissBookmarkPrompt, actions: [
                .init("bookmark_cancel_button", "bookmark_delete_cancel", secondary: true, model.dismissBookmarkPrompt),
                .init("bookmark_delete_button", "bookmark_delete_confirm", destructive: true, model.confirmDeleteBookmark)
            ])
        case .browserError:
            EditorDialog(title: "bookmark_browser_error_title", message: "bookmark_browser_error",
                         identifier: "bookmark_browser_error", actions: [
                .init("bookmark_ok_button", "bookmark_browser_error_ok", secondary: true, model.dismissBookmarkPrompt)
            ])
        default: nil
        }
    }

    private var templateDialog: EditorDialog {
        EditorDialog(title: "editor_mermaid_replace_title", message: "editor_mermaid_replace_message", actions: [
            .init("editor_mermaid_cancel", "mermaid_template_cancel", secondary: true, model.cancelTemplate),
            .init("editor_mermaid_replace", "mermaid_template_replace", destructive: true, model.confirmTemplate)
        ])
    }

    private var linkDialog: EditorDialog? {
        guard let notice = model.state.linkNotice else { return nil }
        let unavailable = notice == .unavailable
        return EditorDialog(
            title: unavailable ? "editor_link_unavailable_title" : "editor_link_unreachable_title",
            message: unavailable ? "editor_link_unavailable_message" : "editor_link_unreachable_message",
            identifier: "editor_link_unavailable_dialog",
            actions: [
                .init("editor_link_ok_label", "editor_link_unavailable_ok", secondary: true, model.dismissLinkNotice)
            ]
        )
    }
}

private struct EditorLoadErrorView: View {
    let retry: () -> Void

    var body: some View {
        VStack(spacing: 12) {
            Text("editor_load_error").font(.system(size: 16))
            Text("editor_try_again").font(.system(size: 14)).foregroundStyle(ThemeColors.textSecondary)
            EditorButton(label: "editor_retry_label", identifier: "editor_load_retry", primary: true, action: retry)
                .frame(width: 96)
        }
        .padding(.top, 301)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .background(ThemeColors.surface)
        .padding(.bottom, 61)
    }
}

/// The note: the recovery heading, title and body.
private struct EditorPage: View {
    let model: EditorViewModel
    var focused: FocusState<EditorScreen.Field?>.Binding
    var bodyFocused: Binding<Bool>
    @ScaledMetric(relativeTo: .body) private var bodySize: CGFloat = 14
    @ScaledMetric(relativeTo: .title) private var titleSize: CGFloat = 24

    /// The latest saved version shown beside a kept draft, with View draft below the text.
    private var recovering: Bool { model.state.conflict == .latest || model.sync.kept != nil }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if recovering {
                Text("editor_latest_label").font(.system(size: bodySize))
                    .foregroundStyle(ThemeColors.textSecondary)
            }
            TextField("editor_title_placeholder", text: Binding(get: { model.state.title }, set: model.setTitle),
                      prompt: Text("editor_title_placeholder").foregroundStyle(ThemeColors.textSecondary))
                .font(.system(size: titleSize, weight: .bold)).disabled(!model.editable)
                .focused(focused, equals: .title).accessibilityIdentifier("editor_title")
            if !model.state.body.codes.isEmpty {
                EditorSegments(model: model, bodyFocused: bodyFocused, size: bodySize,
                               lineSpacing: recovering ? 7 : 4)
                if recovering {
                    EditorButton(label: "editor_view_draft", identifier: "editor_view_draft", primary: true,
                                   action: model.viewDraft)
                }
            } else if recovering {
                // As tall as its text, so View draft follows it.
                // The recovery frames set the body in 24 pt lines (7 pt spacing, 3.5 pt above and below).
                hiddenBody.hidden()
                    .accessibilityHidden(true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .overlay { editor(lineSpacing: 7).padding(.top, 3.5) }
                EditorButton(label: "editor_view_draft", identifier: "editor_view_draft", primary: true,
                               action: model.viewDraft)
            } else {
                editor(lineSpacing: 4)
            }
        }
        .padding(EdgeInsets(top: 20, leading: 16, bottom: 0, trailing: 16))
    }

    @ViewBuilder private var hiddenBody: some View {
        if model.state.body.blocks.isEmpty {
            Text(model.state.body.text + " ").font(.system(size: bodySize)).lineSpacing(7).padding(.vertical, 3.5)
        } else {
            BlockText(text: model.state.body, style: MarkStyle(size: bodySize, lineSpacing: 7))
        }
    }

    private func editor(lineSpacing: CGFloat) -> some View {
        ZStack(alignment: .topLeading) {
            if model.state.body.isEmpty && model.state.body.blocks.isEmpty {
                Text("editor_body_placeholder").foregroundStyle(ThemeColors.textSecondary)
                    .allowsHitTesting(false)
            }
            FormattedTextView(
                body: model.state.body, selection: model.state.selection, typingMarks: model.activeMarks,
                replaceToken: model.state.replaceToken, editable: model.editable, size: bodySize,
                lineSpacing: lineSpacing, formulaRenderRevision: model.state.formulaRenderRevision,
                formulaModelForSource: model.preparedFormulaRenderModel,
                focused: bodyFocused,
                onEdit: model.bodyChanged, onSelection: model.selectionChanged,
                onFormulaTap: { model.openFormula(editingOffset: $0) },
                canUndo: model.canUndo, canRedo: model.canRedo, onUndo: model.undo, onRedo: model.redo,
                // A note that cannot be changed, or one being recovered, opens a tapped link.
                onLinkTap: model.formatEnabled ? nil : { target in Task { await model.openLink(target) } },
                onTick: model.formatEnabled ? { model.toggleTick(at: $0) } : nil,
                onToggle: { model.toggleOpen(at: $0) },
                onBackspaceAtStart: model.backspaceAtStart
            )
        }
        .font(.system(size: bodySize))
    }
}

/// The space under the formula sheet's buttons (design system, Bottom Buttons).
enum FormulaSheetLayout {
    static func bottomSpace(keyboardShown: Bool, safeArea: CGFloat) -> CGFloat {
        keyboardShown ? 12 : max(safeArea, 12)
    }
}
