/// Autosave, replay of unconfirmed requests, exact-generation cleanup and conflict recovery.
extension EditorViewModel {
    var isDirty: Bool {
        state.title != sync.title || state.body != NoteDocument(content: sync.content)?.styledText
    }

    func scheduleSync(after delay: Duration) {
        syncDelay?.cancel()
        syncDelay = Task {
            try? await Task.sleep(for: delay)
            guard !Task.isCancelled else { return }
            // A request in flight is never cancelled by a newer edit.
            Task { await synchronize() }
        }
    }

    func retrySave() {
        state.saveError = false
        scheduleSync(after: .zero)
    }

    private func synchronize() async {
        guard send != nil, case .editable = note.access, state.phase == .ready,
              !syncing, !sync.conflict, !state.saveError else { return }
        syncing = true
        defer { syncing = false }
        while true {
            // A request kept from an earlier exchange has an unknown outcome and is reconciled before it is resent.
            let replaying = sync.sent != nil
            switch await stage() {
            case .stop: return
            case .again: continue
            case .ready: break
            }
            guard await exchange(replaying: replaying) else { return }
        }
    }

    private enum Staging { case ready, again, stop }

    /// Stores the snapshot to send, unless one is already waiting for its answer.
    private func stage() async -> Staging {
        if sync.sent != nil { return .ready }
        guard isDirty else {
            await settle()
            // An edit made while the draft was being removed is sent in this same run.
            return isDirty ? .again : .stop
        }
        guard SyncEditorNote.canSend(title: state.title) else { return .stop }
        guard let content = try? NoteDocument(content: sync.content)?.saving(state.body) else {
            state.saveError = true
            return .stop
        }
        sync.sent = NoteSnapshot(title: state.title, content: content)
        revision += 1
        return .ready
    }

    /// One exchange with the service; true when the snapshot was saved and another may follow.
    private func exchange(replaying: Bool) async -> Bool {
        // The snapshot is stored before it leaves the device.
        guard await flush(), let sent = sync.sent, let send else { return false }
        do {
            switch try await send(id: note.id, sent, expectedVersion: sync.version, replay: replaying) {
            case .saved(let saved):
                return await adopt(saved, sent)
            case .conflict:
                sync.sent = nil
                sync.conflict = true
                revision += 1
                // After leaving, reopening replays the stored request and reports the conflict.
                if !left {
                    showConflict()
                    await flush()
                }
                return false
            }
        } catch EditorNoteError.sessionEnded {
            onSessionEnded()
        } catch EditorNoteError.sessionChanged {
            return false
        } catch {
            state.saveError = !left
        }
        return false
    }

    private func adopt(_ saved: SavedNote, _ sent: NoteSnapshot) async -> Bool {
        // On failure the request stays unconfirmed, so its replay moves the draft later.
        if sync.kept != nil {
            guard await archiveConflictDraft() else { return false }
        }
        sync.version = saved.version
        sync.title = sent.title
        sync.content = sent.content
        sync.sent = nil
        revision += 1
        return true
    }

    /// The saved note holds the current text.
    private func settle() async {
        // A conflict draft that no later save has moved to history is still unresolved, so it is not discarded.
        guard sync.kept == nil else {
            revision += 1
            if await flush() { state.status = .none }
            onSaved()
            return
        }
        await discardSaved()
    }

    /// The latest version was saved, so the conflict draft becomes history; ordered with the draft writes.
    private func archiveConflictDraft() async -> Bool {
        let previous = writeTail
        let task = Task {
            await previous?.value
            do {
                try await drafts.archiveConflictDraft(id: note.id)
                sync.kept = nil
                state.draftText = nil
                if state.conflict == .draft { state.conflict = nil }
                revision += 1
            } catch {
                state.status = .error
            }
        }
        writeTail = task
        await task.value
        return sync.kept == nil
    }

    /// Removes only the generation that was saved; a newer edit keeps its draft.
    private func discardSaved() async {
        await writeTail?.value
        guard !isDirty, let saved = persistedGeneration else {
            onSaved()
            return
        }
        do {
            if try await drafts.discard(id: note.id, generation: saved), persistedGeneration == saved {
                persistedGeneration = nil
                savedRevision = revision
                state.status = .none
            }
        } catch {
            state.status = .error
        }
        onSaved()
    }

    func showConflict() {
        state.draftText = DraftText(title: state.title, styledBody: state.body)
        state.conflict = .dialog
        state.saveError = false
    }

    func viewDraft() {
        if !sync.conflict { state.draftText = sync.kept }
        state.conflict = .draft
    }

    func viewLatest() {
        // After the user started editing the latest version, it is already on screen.
        guard sync.conflict else { state.conflict = nil; return }
        guard let loader else { return }
        state.conflict = .loadingLatest
        Task {
            do {
                let stored = try await loader(id: note.id)
                latest = stored
                state.title = stored.title ?? ""
                replaceBody(stored.document?.styledText ?? StyledText(text: stored.rawContent ?? ""))
                state.conflict = .latest
            } catch EditorNoteError.sessionEnded {
                onSessionEnded()
            } catch {
                state.conflict = .latestError
            }
        }
    }

    /// The first edit of the latest version bases the draft on it and keeps the losing text for copying.
    func adoptLatest() {
        guard let latest, let draft = state.draftText else { return }
        let kept = sync.kept.map {
            DraftText(
                title: draft.title, styledBody: $0.styledBody.appending(draft.styledBody, separator: "\n\n")
            )
        }
        sync = DraftSync(
            version: latest.version, title: latest.title ?? "", content: latest.rawContent ?? "",
            kept: kept ?? draft
        )
        state.conflict = nil
    }
}
