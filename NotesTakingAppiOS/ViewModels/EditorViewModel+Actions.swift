/// The More actions of a saved note, run by the shared item-actions model so they behave as on Home.
extension EditorViewModel {
    enum ManageAction { case favorite, move, rename, archive }

    var actionRunning: Bool { items?.sheet != nil || items?.move != nil }

    /// Only a saved, editable note with nothing pending, failed, conflicting or unresolved may change.
    var canManage: Bool {
        guard case .editable = note.access, items != nil, state.phase == .ready else { return false }
        return sync.version != nil && sync.sent == nil && !sync.conflict && sync.kept == nil && !isDirty
            && state.status == .none && !state.saveError && !syncing && !actionRunning
    }

    func perform(_ action: ManageAction) {
        guard canManage, let items else { return }
        // Nothing is scheduled for a clean note; this keeps the action and autosave from overlapping.
        syncDelay?.cancel()
        pendingAction = action
        items.open(ItemTarget(
            id: note.id, isFolder: false, name: state.title, version: sync.version,
            isFavorite: state.isFavorite, parentId: parentId
        ))
        switch action {
        case .favorite: items.toggleFavorite()
        case .archive: items.archive()
        case .move:
            state.more = false
            items.openMove()
        case .rename:
            state.more = false
            items.startRename()
        }
    }

    /// A merged change: an archived note is left, any other one is read again for its new revision.
    func actionApplied() {
        state.more = false
        onSaved()
        if pendingAction == .archive {
            left = true
            onBack()
        } else {
            Task { await reload() }
        }
    }

    func reload() async {
        guard let loader else { return }
        state.phase = .loading
        do {
            let stored = try await loader(id: note.id)
            sync = DraftSync(
                version: stored.version, title: stored.title ?? "", content: stored.rawContent ?? ""
            )
            state.title = sync.title
            replaceBody(stored.document?.styledText ?? StyledText(text: sync.content))
            state.isFavorite = stored.isFavorite
            parentId = stored.parentId
            actionStale = false
            state.phase = .ready
        } catch EditorNoteError.sessionEnded {
            onSessionEnded()
        } catch {
            actionStale = true
            state.phase = .loadError
        }
    }

    func retryLoad() {
        Task {
            if actionStale { await reload() } else { await load() }
        }
    }
}
