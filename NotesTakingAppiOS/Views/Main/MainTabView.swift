import SwiftUI

/// Authenticated root: the navigation stack that hosts the Home, Folders and Settings tab shell.
struct MainTabView: View {
    let homeModel: HomeViewModel
    let editorDependencies: (LoadEditorNote, EditorDraftUseCase)?
    let onEditorSessionEnded: () -> Void
    @State private var route: EditorRoute?
    let foldersModel: FoldersViewModel
    let itemsModel: ItemActionsViewModel
    let account: AccountDisplayModel
    let signOutStatus: SignOutStatus
    let onSignOut: () -> Void

    var body: some View {
        NavigationStack {
            MainTabsScreen(
                homeModel: homeModel,
                foldersModel: foldersModel,
                itemsModel: itemsModel,
                account: account,
                signOutStatus: signOutStatus,
                onSignOut: onSignOut,
                onOpenNote: { id in route = .existing(id, homeModel.localDraftIDs.contains(id)) },
                onNewNote: { route = .new(UUID().uuidString) }
            )
                .toolbar(.hidden, for: .navigationBar)
                .navigationDestination(item: $route) { route in
                    if let dependencies = editorDependencies {
                        EditorDestination(route: route, loader: dependencies.0, drafts: dependencies.1,
                                          onSessionEnded: onEditorSessionEnded) {
                            self.route = nil
                            homeModel.refresh()
                        }
                    }
                }
        }
    }
}

private enum EditorRoute: Hashable {
    case new(String)
    case existing(String, Bool)
}

private struct EditorDestination: View {
    let route: EditorRoute
    let loader: LoadEditorNote
    let drafts: EditorDraftUseCase
    let onSessionEnded: () -> Void
    let onBack: () -> Void
    @State private var model: EditorViewModel?
    @State private var failed = false
    @State private var attempt = 0

    var body: some View {
        Group {
            if let model {
                EditorScreen(model: model)
            } else {
                VStack {
                    HStack {
                        Button(action: onBack) { Image(systemName: "chevron.left").frame(width: 48, height: 48) }
                            .accessibilityLabel(Text("editor_back_label"))
                            .accessibilityIdentifier("editor_back")
                        Spacer()
                    }
                    Spacer()
                    if failed {
                        Text("editor_load_error").font(.headline)
                        Text("editor_try_again").foregroundStyle(ThemeColors.textSecondary)
                        Button("editor_retry_label") { attempt += 1 }
                            .frame(minHeight: 48).accessibilityIdentifier("editor_load_retry")
                    } else {
                        ProgressView("editor_loading_label")
                    }
                    Spacer()
                }.background(ThemeColors.background)
            }
        }
        .navigationBarBackButtonHidden()
        .task(id: attempt) { await load() }
    }

    private func load() async {
        failed = false
        let note: EditorInitialNote
        switch route {
        case .new(let id), .existing(let id, true):
            note = EditorInitialNote(id: id, title: "", body: "", access: .editable,
                                     isNew: true, isFavorite: false)
        case .existing(let id, false):
            do {
                let remote = try await loader(id: id)
                guard !Task.isCancelled else { return }
                note = EditorInitialNote(id: id, title: remote.title ?? "", body: remote.rawContent ?? "",
                                         access: remote.access == .readOnly ? .readOnly : .unsupported,
                                         isNew: false, isFavorite: false)
            } catch EditorNoteError.sessionEnded {
                onSessionEnded()
                return
            } catch {
                if !Task.isCancelled { failed = true }
                return
            }
        }
        model = EditorViewModel(note: note, drafts: drafts, onBack: onBack)
    }
}
