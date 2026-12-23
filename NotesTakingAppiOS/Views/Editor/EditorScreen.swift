import SwiftUI

struct EditorScreen: View {
    @State var model: EditorViewModel
    @FocusState private var focused: Field?
    /// The body is a UIKit text view, so its focus is tracked beside the SwiftUI title focus.
    @State private var bodyFocused = false
    fileprivate enum Field { case title, body }

    var body: some View {
        EditorContent(model: model, focused: $focused, bodyFocused: $bodyFocused)
            .onChange(of: model.state.saveError) { _, failed in if failed { dismissKeyboard() } }
            .onChange(of: model.state.conflict) { _, step in if step != nil && step != .latest { dismissKeyboard() } }
            .onChange(of: model.state.leaveError) { _, failed in if failed { dismissKeyboard() } }
            .onChange(of: model.state.formulaSheet != nil) { _, shown in if shown { dismissKeyboard() } }
            .task {
                model.onAnnouncement = EditorAnnouncer.announce
                await model.load()
            }
            .navigationBarBackButtonHidden()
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
            .overlay { EditorActionOverlays(model: model) }
    }

    private func dismissKeyboard() {
        focused = nil
        bodyFocused = false
    }

    private func dismissMore() {
        if !model.actionRunning { model.showMore(false) }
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
            Button(action: model.leave) { headerIcon("chevron.left") }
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
                VStack(spacing: 0) {
                    if toolbar { EditorToolbar(model: model) }
                }
                .frame(maxWidth: .infinity, minHeight: typing ? 0 : 54, alignment: .top)
                .padding(.top, typing ? 4 : 7)
                .padding(.bottom, typing && toolbar ? 4 : 0)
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
        if model.state.saveError {
            return EditorDialog(title: "editor_save_error_title", message: "editor_draft_kept", centered: true,
                                actions: [
                .init("editor_retry_label", "editor_retry", model.retrySave)
            ])
        }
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
        default: return nil
        }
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
            if recovering {
                // As tall as its text, so View draft follows it.
                // The recovery frames set the body in 24 pt lines (7 pt spacing, 3.5 pt above and below).
                Text(model.state.body.text + " ").font(.system(size: bodySize)).lineSpacing(7).hidden()
                    .padding(.vertical, 3.5)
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

    private func editor(lineSpacing: CGFloat) -> some View {
        ZStack(alignment: .topLeading) {
            if model.state.body.isEmpty {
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
                canUndo: model.canUndo, canRedo: model.canRedo, onUndo: model.undo, onRedo: model.redo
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

/// The formula sheet ends just above the keyboard; without one its buttons end at the bottom safe area.
private struct FormulaSheetOverlay: View {
    let model: EditorViewModel
    let sheet: FormulaSheetState
    @State private var contentHeight: CGFloat = 230
    @State private var keyboardShown = false

    var body: some View {
        GeometryReader { screen in
            let bottomSpace = FormulaSheetLayout.bottomSpace(
                keyboardShown: keyboardShown, safeArea: screen.safeAreaInsets.bottom
            )
            BottomSheetOverlay(height: contentHeight + bottomSpace, scrim: ThemeColors.scrim,
                               topCornerRadius: 16, onDismiss: model.cancelFormula) {
                FormulaSheet(model: model, sheet: sheet) { contentHeight = $0 }
            }
        }
        .onKeyboardVisibilityChange { keyboardShown = $0 }
    }
}

private struct FormulaSheet: View {
    let model: EditorViewModel
    let sheet: FormulaSheetState
    let onHeightChange: (CGFloat) -> Void

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                Text("editor_formula_title").font(.system(size: 18, weight: .semibold)).padding(.top, 26)
                Text("editor_formula_source_label").font(.system(size: 14, weight: .semibold))
                    .padding(.top, 12).padding(.bottom, 14)
                TextField("editor_formula_source_hint", text: Binding(
                    get: { model.state.formulaSheet?.source ?? "" }, set: model.formulaSourceChanged
                ), axis: .vertical)
                .font(.system(size: 14)).lineLimit(1...4)
                .textInputAutocapitalization(.never).autocorrectionDisabled()
                .padding(.horizontal, 12).padding(.vertical, 14)
                .frame(maxWidth: .infinity, minHeight: 48, alignment: .leading)
                .overlay(RoundedRectangle(cornerRadius: 14)
                    .stroke(sheet.validation == .invalid ? ThemeColors.error : AppColors.border))
                .accessibilityLabel(Text("editor_formula_source_label"))
                .accessibilityHint(sheet.validation == .invalid ? Text("editor_formula_invalid") : Text(verbatim: ""))
                .accessibilityIdentifier("formula_source")
                if sheet.validation == .invalid {
                    Text("editor_formula_invalid").font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(ThemeColors.error).padding(.top, 8).accessibilityIdentifier("formula_error")
                }
                HStack(spacing: 16) {
                    SheetCancelButton(identifier: "formula_cancel", action: model.cancelFormula)
                    Button(action: model.confirmFormula) {
                        Text(sheet.editingOffset == nil
                             ? LocalizedStringKey("editor_formula_insert") : LocalizedStringKey("item_save_label"))
                            .fontWeight(.semibold).frame(maxWidth: .infinity, minHeight: 50)
                    }
                    .buttonStyle(PrimaryFillButtonStyle(faded: sheet.validation != .valid))
                    .disabled(sheet.validation != .valid)
                    .accessibilityIdentifier("formula_confirm")
                }
                .padding(.top, sheet.validation == .invalid ? 22 : 42)
            }
            .padding(.horizontal, 16)
            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { onHeightChange($0) }
        }
        .accessibilityIdentifier("formula_sheet")
    }
}
