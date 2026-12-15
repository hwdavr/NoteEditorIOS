import SwiftUI

struct EditorScreen: View {
    @State var model: EditorViewModel
    @FocusState private var focused: Field?
    fileprivate enum Field { case title, body }

    var body: some View {
        EditorContent(model: model, focused: $focused)
            .task { await model.load() }
            .navigationBarBackButtonHidden()
            .sheet(isPresented: Binding(get: { model.state.more }, set: { model.showMore($0) })) {
                EditorMoreSheet(isFavorite: model.note.isFavorite)
                    .presentationDetents([.medium, .large])
            }
            .alert("editor_draft_error_title", isPresented: Binding(
                get: { model.state.leaveError }, set: { _ in }
            )) {
                Button("editor_retry_label", action: model.retry).accessibilityIdentifier("editor_draft_retry")
                Button("editor_discard_label", role: .destructive, action: model.discardAndLeave)
                    .accessibilityIdentifier("editor_draft_discard")
            } message: { Text("editor_draft_error_message") }
    }
}

private struct EditorContent: View {
    let model: EditorViewModel
    var focused: FocusState<EditorScreen.Field?>.Binding

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Button(action: model.leave) { Image(systemName: "chevron.left").frame(width: 48, height: 48) }
                    .accessibilityLabel(Text("editor_back_label")).accessibilityIdentifier("editor_back")
                Spacer()
                Button { focused.wrappedValue = nil; model.showMore(true) } label: {
                    Image(systemName: "ellipsis").frame(width: 48, height: 48)
                }.accessibilityLabel(Text("editor_more_label")).accessibilityIdentifier("editor_more")
            }.foregroundStyle(ThemeColors.textPrimary)
            switch model.state.phase {
            case .loading:
                Spacer(); ProgressView("editor_loading_label"); Spacer()
            case .loadError:
                Spacer()
                Text("editor_load_error").font(.headline)
                Text("editor_try_again").foregroundStyle(ThemeColors.textSecondary)
                Button("editor_retry_label") { Task { await model.load() } }
                    .frame(minHeight: 48).accessibilityIdentifier("editor_load_retry")
                Spacer()
            case .ready:
                content
                if focused.wrappedValue == nil { EditorToolbar() }
            }
        }
        .background(ThemeColors.background)
    }

    private var content: some View {
        VStack(alignment: .leading, spacing: 12) {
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
            switch model.note.access {
            case .readOnly: status("editor_read_only")
            case .unsupported: status("editor_unsupported_label")
            case .editable: EmptyView()
            }
            TextField("editor_title_placeholder", text: Binding(get: { model.state.title }, set: model.setTitle))
                .font(.system(size: 24, weight: .bold)).disabled(!model.editable)
                .focused(focused, equals: .title).accessibilityIdentifier("editor_title")
            ZStack(alignment: .topLeading) {
                if model.state.body.isEmpty {
                    Text("editor_body_placeholder").foregroundStyle(ThemeColors.textSecondary).padding(.top, 8)
                        .allowsHitTesting(false)
                }
                TextEditor(text: Binding(get: { model.state.body }, set: model.setBody))
                    .scrollContentBackground(.hidden).disabled(!model.editable)
                    .focused(focused, equals: .body).accessibilityIdentifier("editor_body")
            }
        }.padding(.horizontal, 16).frame(maxHeight: .infinity, alignment: .top)
    }
    private func status(_ key: LocalizedStringKey) -> some View {
        Text(key).font(.caption).foregroundStyle(ThemeColors.textSecondary)
            .accessibilityIdentifier("editor_sync_status")
    }
}

private struct EditorAction {
    let icon: String
    let label: String
    let identifier: String

    init(_ icon: String, _ label: String, _ identifier: String) {
        self.icon = icon
        self.label = label
        self.identifier = identifier
    }
}

private struct EditorToolbar: View {
    private let tools = zip(
        ["bold", "italic", "underline", "strikethrough", "list.bullet", "checklist", "photo",
         "arrow.uturn.backward", "arrow.uturn.forward"],
        ["bold", "italic", "underline", "strikethrough", "list", "checklist", "image", "undo", "redo"]
    ).map { EditorAction($0.0, "editor_\($0.1)_label", "editor_\($0.1)") }
    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 0) {
                ForEach(tools.indices, id: \.self) { index in
                    let tool = tools[index]
                    Button {} label: { Image(systemName: tool.icon).frame(width: 48, height: 48) }
                        .accessibilityLabel(Text(LocalizedStringKey(tool.label)))
                        .accessibilityIdentifier(tool.identifier).disabled(true)
                }
            }
        }.foregroundStyle(ThemeColors.textSecondary).opacity(0.38)
    }
}

private struct EditorMoreSheet: View {
    let isFavorite: Bool
    private var rows: [EditorAction] {
        let icons = ["star", "square.and.arrow.up", "text.bubble", "bubble.left", "folder", "pencil",
                     "square.and.arrow.up", "archivebox"]
        let names = [isFavorite ? "remove_favorite" : "favorite", "share", "add_comment", "view_comments",
                     "move", "rename", "export", "archive"]
        return zip(icons, names).enumerated().map { index, pair in
            EditorAction(pair.0, "editor_\(pair.1)\(pair.1.contains("_") ? "" : "_label")", "editor_more_\(index == 0 ? "favorite" : pair.1)")
        }
    }
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                ForEach(rows.indices, id: \.self) { index in
                    let row = rows[index]
                    Button {} label: {
                        Label(LocalizedStringKey(row.label), systemImage: row.icon)
                            .frame(maxWidth: .infinity, minHeight: 56, alignment: .leading)
                    }.disabled(true).accessibilityIdentifier(row.identifier)
                }
            }.padding(.horizontal, 24)
        }.foregroundStyle(ThemeColors.textPrimary).accessibilityIdentifier("editor_more_sheet")
    }
}
