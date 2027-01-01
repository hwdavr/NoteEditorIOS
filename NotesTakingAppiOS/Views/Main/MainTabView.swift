import SwiftUI

/// Authenticated root: the navigation stack that hosts the Home, Folders and Settings tab shell.
struct MainTabView: View {
    let homeModel: HomeViewModel
    let editorDependencies: EditorDependencies?
    /// A separate item-actions model for one editor, so its changes do not run through the tabs' sheets.
    let makeEditorItems: () -> ItemActionsViewModel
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
                onOpenNote: { id in
                    foldersModel.openingNote()
                    route = .existing(id, homeModel.localDraftIDs.contains(id))
                },
                onNewNote: { route = .new(UUID().uuidString) }
            )
                .toolbar(.hidden, for: .navigationBar)
                .onAppear {
                    foldersModel.onNoteCreated = { id in
                        foldersModel.openingNote()
                        route = .existing(id, false)
                    }
                }
                .navigationDestination(item: $route) { route in
                    if let dependencies = editorDependencies {
                        EditorDestination(route: route, dependencies: dependencies, makeItems: makeEditorItems,
                                          onSessionEnded: onEditorSessionEnded,
                                          onSaved: {
                                              homeModel.refresh()
                                              foldersModel.refresh(expanding: nil)
                                          },
                                          onBack: {
                                              self.route = nil
                                              homeModel.refresh()
                                          })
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
    let dependencies: EditorDependencies
    let makeItems: () -> ItemActionsViewModel
    let onSessionEnded: () -> Void
    let onSaved: () -> Void
    let onBack: () -> Void
    @State private var model: EditorViewModel?
    @State private var failed = false
    @State private var attempt = 0
    @State private var moreShown = false
    /// A note opened from a link; Back returns here.
    @State private var linked: EditorRoute?

    var body: some View {
        Group {
            if let model {
                EditorScreen(model: model)
            } else {
                VStack(spacing: 0) {
                    HStack(spacing: 0) {
                        Button(action: onBack) {
                            Image(systemName: "chevron.left").font(.system(size: 19, weight: .medium))
                                .foregroundStyle(ThemeColors.textPrimary).frame(width: 48, height: 48)
                        }
                            .accessibilityLabel(Text("editor_back_label"))
                            .accessibilityIdentifier("editor_back")
                        Spacer()
                        // Loading (UI-01) shows More inert; a failed load (UI-04) opens the sheet with every row
                        // disabled, as on Android, because no note is eligible for management.
                        Button { moreShown = true } label: {
                            Image(systemName: "ellipsis").font(.system(size: 19, weight: .medium))
                                .foregroundStyle(ThemeColors.textPrimary).frame(width: 48, height: 48)
                        }
                        .disabled(!failed)
                        .buttonStyle(UndimmedButtonStyle())
                        .frame(width: 48, height: 48)
                        .accessibilityLabel(Text("editor_more_label"))
                        .accessibilityIdentifier("editor_more")
                    }
                    .padding(.horizontal, 3).padding(.top, 4).padding(.bottom, 5)
                    if failed {
                        Spacer()
                        Text("editor_load_error").font(.headline)
                        Text("editor_try_again").foregroundStyle(ThemeColors.textSecondary)
                        Button { attempt += 1 } label: {
                            Text("editor_retry_label").frame(minWidth: 48, minHeight: 48).contentShape(Rectangle())
                        }
                        .accessibilityIdentifier("editor_load_retry")
                        Spacer()
                    } else {
                        EditorSkeleton()
                    }
                }
                    // The same chrome as the editor, so the top bar does not move when the note appears.
                    .padding(.top, DesignChrome.statusBarHeight)
                    .ignoresSafeArea(.container, edges: .vertical)
                    .background(ThemeColors.background)
                    .overlay {
                        if moreShown && failed {
                            BottomSheetOverlay(height: 546, scrim: ThemeColors.scrim,
                                               onDismiss: { moreShown = false },
                                               content: { EditorMoreSheet(model: nil) })
                        }
                    }
            }
        }
        .navigationBarBackButtonHidden()
        // Coming back from a linked note keeps the editor already on screen.
        .task(id: attempt) { if model == nil { await load() } }
        .navigationDestination(item: $linked) { route in
            EditorDestination(route: route, dependencies: dependencies, makeItems: makeItems,
                              onSessionEnded: onSessionEnded, onSaved: onSaved, onBack: { linked = nil })
        }
    }

    private func load() async {
        failed = false
        moreShown = false
        let note: EditorInitialNote
        switch route {
        case .new(let id), .existing(let id, true):
            note = EditorInitialNote(id: id, title: "", body: "", access: .editable,
                                     isNew: true, isFavorite: false)
        case .existing(let id, false):
            do {
                let remote = try await dependencies.load(id: id)
                guard !Task.isCancelled else { return }
                let document = remote.document
                let access: EditorInitialNote.Access = remote.access == .readOnly
                    ? .readOnly : document == nil ? .unsupported : .editable
                note = EditorInitialNote(id: id, title: remote.title ?? "",
                                         body: document?.text ?? remote.rawContent ?? "",
                                         access: access, isNew: false, isFavorite: remote.isFavorite,
                                         version: remote.version, content: remote.rawContent ?? "",
                                         parentId: remote.parentId,
                                         bodyMarks: document?.styledText.spans ?? [],
                                         bodyFormulas: document?.styledText.formulas ?? [],
                                         bodyLinks: document?.styledText.links ?? [],
                                         bodyBlocks: document?.styledText.blocks ?? [],
                                         bodyCodes: document?.styledText.codes ?? [])
            } catch EditorNoteError.sessionEnded {
                onSessionEnded()
                return
            } catch {
                if !Task.isCancelled { failed = true }
                return
            }
        }
        model = EditorViewModel(
            note: note, drafts: dependencies.drafts, send: dependencies.sync, loader: dependencies.load,
            items: makeItems(),
            onSessionEnded: onSessionEnded, onSaved: onSaved,
            formulaService: dependencies.formulaService, highlighter: dependencies.highlighter,
            diagrams: dependencies.diagrams,
            linkCandidates: dependencies.linkCandidates,
            onOpenNote: { linked = .existing($0, false) }, onBack: onBack
        )
    }
}
