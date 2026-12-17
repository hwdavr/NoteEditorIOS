import SwiftUI

struct EditorScreen: View {
    @State var model: EditorViewModel
    @FocusState private var focused: Field?
    fileprivate enum Field { case title, body }

    var body: some View {
        EditorContent(model: model, focused: $focused)
            .onChange(of: model.state.saveError) { _, failed in if failed { focused = nil } }
            .onChange(of: model.state.conflict) { _, step in if step != nil && step != .latest { focused = nil } }
            .onChange(of: model.state.leaveError) { _, failed in if failed { focused = nil } }
            .task { await model.load() }
            .navigationBarBackButtonHidden()
            .overlay {
                if model.state.more {
                    BottomSheetOverlay(height: 546, scrim: ThemeColors.scrim, onDismiss: dismissMore) {
                        EditorMoreSheet(model: model)
                    }
                }
            }
            .overlay { EditorActionOverlays(model: model) }
    }

    private func dismissMore() {
        if !model.actionRunning { model.showMore(false) }
    }
}

private struct EditorContent: View {
    let model: EditorViewModel
    var focused: FocusState<EditorScreen.Field?>.Binding

    var body: some View {
        VStack(spacing: 0) {
            header
            Group {
                switch model.state.phase {
                case .loading: EditorLoadingView()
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
        HStack {
            Button(action: model.leave) { headerIcon("chevron.left") }
                .accessibilityLabel(Text("editor_back_label")).accessibilityIdentifier("editor_back")
            Spacer()
            Button { focused.wrappedValue = nil; model.showMore(true) } label: { headerIcon("ellipsis") }
                .accessibilityLabel(Text("editor_more_label")).accessibilityIdentifier("editor_more")
        }
        .padding(.horizontal, 3)
        .padding(.top, 4)
        .padding(.bottom, 5)
    }

    private func headerIcon(_ name: String) -> some View {
        Image(systemName: name).font(.system(size: 19, weight: .medium)).frame(width: 48, height: 48)
    }

    /// The header stays usable under the dialogs, so Back leaves with the draft kept.
    @ViewBuilder private var ready: some View {
        switch model.state.conflict {
        case .draft: page(toolbar: false) { ConflictDraftView(model: model) }
        case .loadingLatest: EditorLoadingView()
        default:
            page(toolbar: model.state.conflict != .latestError) {
                EditorPage(model: model, focused: focused)
            }
        }
    }

    /// The white page over the bottom band. The band leaves while the keyboard is open.
    private func page(toolbar: Bool, @ViewBuilder content: () -> some View) -> some View {
        VStack(spacing: 0) {
            content()
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                .background(ThemeColors.surface)
            if focused.wrappedValue == nil {
                VStack(spacing: 0) {
                    if toolbar { EditorToolbar() }
                }
                .frame(maxWidth: .infinity, minHeight: 54, alignment: .top)
                .padding(.top, 7)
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

private struct EditorLoadingView: View {
    var body: some View {
        VStack(spacing: 16) {
            ItemProgressArc(color: ThemeColors.primary).frame(width: 24, height: 24)
            Text("editor_loading_label").font(.system(size: 14)).foregroundStyle(ThemeColors.textSecondary)
        }
        .accessibilityElement(children: .combine)
        .padding(.top, 323)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .background(ThemeColors.surface)
        .padding(.bottom, 61)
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

/// The note: access or draft status, the recovery heading, title and body.
private struct EditorPage: View {
    let model: EditorViewModel
    var focused: FocusState<EditorScreen.Field?>.Binding
    @ScaledMetric(relativeTo: .body) private var bodySize: CGFloat = 14
    @ScaledMetric(relativeTo: .title) private var titleSize: CGFloat = 24

    /// The latest saved version shown beside a kept draft, with View draft below the text.
    private var recovering: Bool { model.state.conflict == .latest || model.sync.kept != nil }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            access
            // The dialog and recovery frames show no draft status; a dialog already says what failed.
            // The More frames show the note without a status line, so it leaves while the sheet is open.
            if !recovering && model.state.conflict == nil && !model.state.saveError && !model.state.leaveError
                && !model.state.more {
                draftStatus
            }
            if recovering {
                Text("editor_latest_label").font(.system(size: bodySize))
                    .foregroundStyle(ThemeColors.textSecondary)
            }
            TextField("editor_title_placeholder", text: Binding(get: { model.state.title }, set: model.setTitle),
                      prompt: Text("editor_title_placeholder").foregroundStyle(ThemeColors.textSecondary))
                .font(.system(size: titleSize, weight: .bold)).disabled(!model.editable)
                .focused(focused, equals: .title).accessibilityIdentifier("editor_title")
            if model.note.access == .unsupported { outline }
            if recovering {
                // As tall as its text, so View draft follows it.
                // The recovery frames set the body in 24 pt lines (7 pt spacing, 3.5 pt above and below).
                Text(model.state.body + " ").font(.system(size: bodySize)).lineSpacing(7).hidden()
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
            TextEditor(text: Binding(get: { model.state.body }, set: model.setBody))
                .lineSpacing(lineSpacing)
                .scrollContentBackground(.hidden).disabled(!model.editable)
                // Dragging down into the keyboard closes it; Return stays a newline.
                .scrollDismissesKeyboard(.interactively)
                .focused(focused, equals: .body).accessibilityIdentifier("editor_body")
                // Cancels the text view's own insets, so the text starts where the title does.
                .padding(.horizontal, -5)
                .padding(.top, -8)
        }
        .font(.system(size: bodySize))
    }

    @ViewBuilder private var access: some View {
        switch model.note.access {
        case .readOnly:
            status("editor_read_only")
                .padding(.horizontal, 12).frame(minHeight: 28)
                .background(AppColors.gray, in: RoundedRectangle(cornerRadius: 8))
        case .unsupported:
            VStack(alignment: .leading, spacing: 8) {
                Text("editor_read_only").font(.system(size: 14))
                status("editor_unsupported_label", size: 13)
            }
            .padding(.horizontal, 16).padding(.vertical, 12)
            .frame(maxWidth: .infinity, minHeight: 82, alignment: .topLeading)
            .background(ThemeColors.background, in: RoundedRectangle(cornerRadius: 8))
        case .editable: EmptyView()
        }
    }

    /// Disabled context only; there is no outline action.
    private var outline: some View {
        HStack(spacing: 12) {
            Image(systemName: "list.bullet.indent").font(.system(size: 14)).frame(width: 16)
                .accessibilityHidden(true)
            Text("editor_document_outline").font(.system(size: 13))
        }
        .padding(.horizontal, 12)
        .frame(maxWidth: .infinity, minHeight: 36, alignment: .leading)
        .background(ThemeColors.background, in: RoundedRectangle(cornerRadius: 8))
        .opacity(0.38)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
        .accessibilityRespondsToUserInteraction(false)
        .disabled(true)
        .accessibilityIdentifier("editor_document_outline")
    }

    @ViewBuilder private var draftStatus: some View {
        switch model.state.status {
        case .writing: status("editor_saving_label")
        case .saved: status("editor_pending_sync")
        case .error:
            HStack {
                status("editor_write_error")
                Button("editor_retry_label", action: model.retry).accessibilityIdentifier("editor_retry")
            }
        case .none: EmptyView()
        }
    }

    private func status(_ key: LocalizedStringKey, size: CGFloat = 12) -> some View {
        Text(key).font(.system(size: size)).foregroundStyle(ThemeColors.textSecondary)
            .accessibilityIdentifier("editor_sync_status")
    }
}
