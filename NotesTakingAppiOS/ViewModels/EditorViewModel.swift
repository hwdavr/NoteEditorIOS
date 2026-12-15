import Foundation
import Observation

struct EditorInitialNote: Sendable {
    enum Access: Sendable { case editable, readOnly, unsupported }
    let id: String
    let title: String
    let body: String
    let access: Access
    let isNew: Bool
    let isFavorite: Bool
}

struct EditorState {
    enum Phase { case loading, ready, loadError }
    enum SaveStatus { case none, writing, saved, error }
    var phase: Phase = .loading
    var title = ""
    var body = ""
    var status: SaveStatus = .none
    var leaveError = false
    var more = false
}

/// Coordinates serialized local draft writes; it never contacts the remote service.
@MainActor @Observable
final class EditorViewModel {
    private(set) var state = EditorState()
    let note: EditorInitialNote
    @ObservationIgnored private let drafts: EditorDraftUseCase
    @ObservationIgnored private let onBack: () -> Void
    @ObservationIgnored private var generation: UInt64 = 0
    @ObservationIgnored private var persistedGeneration: UInt64?
    @ObservationIgnored private var revision: UInt64 = 0
    @ObservationIgnored private var savedRevision: UInt64 = 0
    @ObservationIgnored private var writing = false
    @ObservationIgnored private var leaving = false

    init(note: EditorInitialNote, drafts: EditorDraftUseCase,
         onBack: @escaping () -> Void) {
        self.note = note
        self.drafts = drafts
        self.onBack = onBack
    }

    var editable: Bool { if case .editable = note.access { return true }; return false }

    func load() async {
        state.phase = .loading
        do {
            let draft = try await drafts.load(id: note.id)
            state.title = note.title
            state.body = note.body
            if editable, let draft {
                state.title = draft.title
                state.body = draft.body
                generation = draft.generation
                persistedGeneration = draft.generation
                state.status = .saved
            }
            state.phase = .ready
        } catch {
            state.phase = .loadError
        }
    }

    func setTitle(_ value: String) { edit(title: value, body: state.body) }
    func setBody(_ value: String) { edit(title: state.title, body: value) }
    private func edit(title: String, body: String) {
        guard editable, state.phase == .ready, !leaving else { return }
        state.title = title
        state.body = body
        revision += 1
        state.status = .writing
        Task { await flush() }
    }

    private var blankNew: Bool {
        note.isNew && state.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && state.body.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private func flush() async {
        guard !writing else { return }
        writing = true
        defer { writing = false }
        while savedRevision != revision {
            let target = revision
            do {
                if blankNew {
                    if let persistedGeneration {
                        guard try await drafts.discard(id: note.id, generation: persistedGeneration) else {
                            throw EditorDraftError.staleGeneration
                        }
                        self.persistedGeneration = nil
                    }
                } else {
                    guard generation < UInt64.max else { throw EditorDraftError.staleGeneration }
                    generation += 1
                    let draft = EditorDraft(title: state.title, body: state.body, generation: generation)
                    try await drafts.persist(draft, id: note.id)
                    persistedGeneration = generation
                }
                savedRevision = target
                if target == revision { state.status = blankNew ? .none : .saved }
            } catch {
                state.status = .error
                if leaving { state.leaveError = true }
                return
            }
        }
        if leaving { onBack() }
    }

    func leave() {
        guard !state.leaveError else { return }
        guard state.phase == .ready, editable else { onBack(); return }
        leaving = true
        if savedRevision == revision && !writing { onBack() } else { Task { await flush() } }
    }
    func retry() {
        state.leaveError = false
        state.status = .writing
        Task { await flush() }
    }
    func discardAndLeave() {
        Task {
            do {
                if let persistedGeneration {
                    guard try await drafts.discard(id: note.id, generation: persistedGeneration) else {
                        throw EditorDraftError.staleGeneration
                    }
                }
                onBack()
            } catch { state.leaveError = true }
        }
    }
    func showMore(_ show: Bool) { state.more = show }
}
