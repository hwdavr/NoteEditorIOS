import Foundation
import Testing
@testable import NotesTakingAppiOS

/// More actions of a saved note, run by the shared item-actions model: eligibility, exclusivity with autosave, failure
/// and recovery, archive and reload (note-editor AC-031 to AC-036).
@MainActor
struct NoteEditorActionsCoverageTests {
    private let identity = SessionIdentity(subject: "fixture|editor-actions", generation: UUID())

    private func savedNote(access: EditorInitialNote.Access = .editable, version: Int64? = 1) -> EditorInitialNote {
        EditorInitialNote(
            id: "note-1", title: "Plan", body: "First", access: access, isNew: version == nil, isFavorite: false,
            version: version, content: necovDocument(["First"])
        )
    }

    private func makeEditor(
        note: EditorInitialNote? = nil,
        changer: ItemChangerDouble,
        latest: NECovEditorNoteRepository,
        onSessionEnded: @escaping () -> Void = {},
        onSaved: @escaping () -> Void = {},
        onBack: @escaping () -> Void = {}
    ) -> (EditorViewModel, ItemActionsViewModel) {
        let items = ItemActionsViewModel(
            identity: identity, changer: changer, collections: NECovCollections(), onSessionEnded: { _ in }
        )
        let model = EditorViewModel(
            note: note ?? savedNote(),
            drafts: EditorDraftUseCase(repository: NECovDraftRepository(), identity: identity),
            loader: LoadEditorNote(repository: latest, identity: identity),
            items: items,
            onSessionEnded: onSessionEnded,
            onSaved: onSaved,
            formulaService: NativeFormulaService(), highlighter: FakeCodeHighlighter(),
            diagrams: .fake(), onBack: onBack
        )
        return (model, items)
    }

    private func favoriteOnServer() -> NECovEditorNoteRepository {
        NECovEditorNoteRepository(.success(EditorNote(
            id: "note-1", title: "Plan", rawContent: necovDocument(["First"]), access: .full, version: 2,
            isFavorite: true
        )))
    }

    private func settle(_ condition: () async -> Bool) async -> Bool {
        for _ in 0..<500 {
            if await condition() { return true }
            try? await Task.sleep(for: .milliseconds(10))
        }
        return await condition()
    }

    /// note-editor#AC-032
    @Test func eligibleSavedNoteRunsFavoriteAndReloadsTheStoredRevision() async {
        let changer = ItemChangerDouble()
        let saved = NECovCounter()
        let (model, items) = makeEditor(changer: changer, latest: favoriteOnServer(), onSaved: { saved.value += 1 })
        await model.load()
        #expect(model.canManage)

        model.showMore(true)
        model.perform(.favorite)

        #expect(await settle { saved.value == 1 && model.sync.version == 2 })
        #expect(changer.calls == [ItemChangerDouble.Call(itemID: "note-1", version: 1, change: .favorite(true))])
        #expect(model.state.isFavorite)
        #expect(!model.state.more)
        #expect(items.sheet == nil)
    }

    /// note-editor#AC-033
    @Test func unsavedReadOnlyOrNewNotesCannotBeManaged() async {
        let readOnly = makeEditor(
            note: savedNote(access: .readOnly), changer: ItemChangerDouble(), latest: favoriteOnServer()
        )
        await readOnly.0.load()
        #expect(!readOnly.0.canManage)
        #expect(!readOnly.0.editable)
        readOnly.0.perform(.archive)
        #expect(readOnly.1.sheet == nil)

        let created = ItemChangerDouble()
        let unsaved = makeEditor(note: savedNote(version: nil), changer: created, latest: favoriteOnServer())
        await unsaved.0.load()
        #expect(!unsaved.0.canManage)
        unsaved.0.perform(.favorite)
        #expect(created.calls.isEmpty)
    }

    /// note-editor#AC-033
    @Test func pendingTextBlocksManagementUntilItIsSaved() async {
        let changer = ItemChangerDouble()
        let (model, items) = makeEditor(changer: changer, latest: favoriteOnServer())
        await model.load()

        model.setTitle("Renamed")

        #expect(model.isDirty)
        #expect(!model.canManage)
        model.perform(.archive)
        #expect(changer.calls.isEmpty)
        #expect(items.sheet == nil)
    }

    /// note-editor#AC-034
    @Test func runningActionKeepsEditsOutAndReleasesTheEditorAfterwards() async {
        let changer = ItemChangerDouble()
        changer.handler = {
            try await Task.sleep(for: .milliseconds(300))
            return true
        }
        let saved = NECovCounter()
        let (model, items) = makeEditor(changer: changer, latest: favoriteOnServer(), onSaved: { saved.value += 1 })
        await model.load()

        model.perform(.favorite)

        #expect(!model.editable)
        #expect(!model.canManage)
        model.setBody("Typed during the action")
        #expect(model.state.body == "First")

        #expect(await settle { items.sheet == nil && saved.value == 1 })
        #expect(model.editable)
    }

    /// note-editor#AC-035
    @Test func failedActionReportsTheFailureAndKeepsTheSavedNote() async {
        let changer = ItemChangerDouble()
        changer.handler = { false }
        let saved = NECovCounter()
        let (model, items) = makeEditor(changer: changer, latest: favoriteOnServer(), onSaved: { saved.value += 1 })
        await model.load()

        model.perform(.favorite)

        #expect(await settle { items.errorDialog })
        #expect(saved.value == 0)
        #expect(model.sync.version == 1)
        #expect(!model.state.isFavorite)
        #expect(model.state.title == "Plan")
    }

    /// note-editor#AC-034
    @Test func archiveLeavesTheEditorAfterTheMerge() async {
        let changer = ItemChangerDouble()
        let back = NECovCounter()
        let (model, _) = makeEditor(changer: changer, latest: favoriteOnServer(), onBack: { back.value += 1 })
        await model.load()

        model.perform(.archive)

        #expect(await settle { back.value == 1 })
        #expect(changer.calls.map(\.change) == [.archive])
    }

    /// note-editor#AC-031
    @Test func moveOpensThePickerInsteadOfTheMoreSheet() async {
        let (model, items) = makeEditor(changer: ItemChangerDouble(), latest: favoriteOnServer())
        await model.load()
        model.showMore(true)

        model.perform(.move)

        #expect(!model.state.more)
        #expect(items.sheet == nil)
        #expect(items.move?.target.id == "note-1")
    }

    /// note-editor#AC-031
    @Test func renameOpensTheSheetWithTheCurrentTitle() async {
        let (model, items) = makeEditor(changer: ItemChangerDouble(), latest: favoriteOnServer())
        await model.load()

        model.perform(.rename)

        guard case .edit(let edit)? = items.sheet else {
            Issue.record("the rename sheet did not open")
            return
        }
        #expect(edit.field == .rename)
        #expect(edit.value == "Plan")
    }

    /// note-editor#AC-035
    @Test func reloadFailureOffersRetryAndSessionEndingReportsTheEnd() async {
        let changer = ItemChangerDouble()
        let latest = NECovEditorNoteRepository(.failure(.unavailable))
        let ended = NECovCounter()
        let (model, _) = makeEditor(changer: changer, latest: latest, onSessionEnded: { ended.value += 1 })
        await model.load()

        model.perform(.favorite)
        #expect(await settle { model.state.phase == .loadError })

        await latest.setResult(.success(EditorNote(
            id: "note-1", title: "Plan", rawContent: necovDocument(["First"]), access: .full, version: 2
        )))
        model.retryLoad()
        #expect(await settle { model.state.phase == .ready })
        #expect(model.sync.version == 2)

        await latest.setResult(.failure(.sessionEnded))
        model.perform(.favorite)
        #expect(await settle { ended.value == 1 })
    }
}
