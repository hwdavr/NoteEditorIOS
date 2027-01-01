import Foundation
import Testing
@testable import NotesTakingAppiOS

/// Diagrams in the editor: inserting one, choosing a starter, its options, and what the draft keeps.
@MainActor
struct NoteEditorMermaidViewModelTests {
    private let identity = SessionIdentity(subject: "fixture|mermaid", generation: UUID())

    private func content(_ source: String) throws -> String {
        let blocks: [[String: Any]] = [
            ["id": "p1", "type": "paragraph", "children": [["text": "ab", "marks": []]], "checked": false],
            ["id": "m1", "type": "mermaid", "children": [["text": source, "marks": []]], "checked": false]
        ]
        let data = try JSONSerialization.data(withJSONObject: ["version": 1, "blocks": blocks], options: [.sortedKeys])
        return try #require(String(bytes: data, encoding: .utf8))
    }

    private func makeModel(
        _ source: String = "", access: EditorInitialNote.Access = .editable,
        drafts: NECovDraftRepository = NECovDraftRepository()
    ) async throws -> EditorViewModel {
        let content = try content(source)
        let document = try #require(NoteDocument(content: content))
        let note = EditorInitialNote(
            id: "note-1", title: "Plan", body: document.text, access: access, isNew: false, isFavorite: false,
            version: 1, content: content, bodyCodes: document.styledText.codes
        )
        let model = EditorViewModel(note: note, drafts: EditorDraftUseCase(repository: drafts, identity: identity),
                                    formulaService: NativeFormulaService(),
                                    highlighter: FakeCodeHighlighter(), diagrams: .fake(), onBack: {})
        await model.load()
        return model
    }

    private func settle(_ condition: () async -> Bool) async -> Bool {
        for _ in 0..<500 {
            if await condition() { return true }
            try? await Task.sleep(for: .milliseconds(10))
        }
        return await condition()
    }

    private func source(_ model: EditorViewModel, _ id: String = "m1") -> String? {
        model.state.body.code(id: id).map(model.state.body.codeText)
    }

    /// mermaid-diagrams#AC-001 mermaid-diagrams#AC-014 mermaid-diagrams#AC-015 mermaid-diagrams#AC-016
    @Test func theMermaidTileAddsOneEmptyDiagramThatTakesTheCursor() async throws {
        let model = try await makeModel("x")
        model.partSelectionChanged("text:head", .caret(2))
        model.showBlocksPanel(true)
        let request = model.state.keyboardRequest

        model.insertCode(diagram: true)

        let added = try #require(model.state.body.codes.first)
        #expect(model.state.body.codes.map(\.diagram) == [true, true])
        #expect(added.language == nil && model.state.body.codeText(added).isEmpty)
        #expect(model.state.focusedPart == added.id)
        #expect(model.state.keyboardRequest == request + 1)
        #expect(!model.blocksPanelShown)
        model.undo()
        #expect(model.state.body.codes.map(\.id) == ["m1"])
    }

    /// mermaid-diagrams#AC-017
    @Test func aReadOnlyNoteTakesNoDiagramAndNoStarter() async throws {
        let model = try await makeModel("x", access: .readOnly)

        model.insertCode(diagram: true)
        model.chooseTemplate(.state, for: "m1")

        #expect(model.state.body.codes.map(\.id) == ["m1"])
        #expect(source(model) == "x" && model.state.pendingTemplate == nil)
    }

    /// mermaid-diagrams#AC-002 mermaid-diagrams#AC-030
    @Test(arguments: MermaidTemplate.allCases)
    func aStarterFillsAnEmptyOrUntouchedSourceAtOnce(template: MermaidTemplate) async throws {
        let scenario = try SharedScenario.load("note-editor-mermaid.json")
        let shared = try #require(scenario.json["starters"] as? [String: String])
        let names: [MermaidTemplate: String] = [
            .flowchart: "FLOWCHART", .sequence: "SEQUENCE", .classDiagram: "CLASS", .state: "STATE"
        ]
        let model = try await makeModel(MermaidTemplate.sequence.source)

        model.chooseTemplate(template, for: "m1")

        #expect(model.state.pendingTemplate == nil)
        #expect(source(model) == shared[try #require(names[template])])
    }

    /// mermaid-diagrams#AC-031 mermaid-diagrams#AC-032
    @Test func writtenSourceIsReplacedOnlyOnceConfirmedAndOneUndoBringsItBack() async throws {
        let model = try await makeModel("mine")

        model.chooseTemplate(.flowchart, for: "m1")
        #expect(model.state.pendingTemplate == PendingTemplate(block: "m1", template: .flowchart))
        #expect(source(model) == "mine")
        model.cancelTemplate()
        #expect(model.state.pendingTemplate == nil && source(model) == "mine" && !model.canUndo)

        model.chooseTemplate(.flowchart, for: "m1")
        model.confirmTemplate()
        #expect(source(model) == MermaidTemplate.flowchart.source)
        model.undo()
        #expect(source(model) == "mine")
    }

    /// mermaid-diagrams#AC-018 mermaid-diagrams#AC-019 mermaid-diagrams#AC-020 note-editor#AC-163
    @Test func inADiagramOnlyUndoAndRedoWorkAndDeleteRemovesIt() async throws {
        let model = try await makeModel("x")
        model.partSelectionChanged("m1", .caret(1))
        #expect(model.selectionInCode && !model.textToolsEnabled)
        model.partChanged("m1", text: "xy", selection: .caret(2))
        model.undo()
        #expect(source(model) == "x")
        model.redo()
        #expect(source(model) == "xy" && model.codeText("m1") == "xy")

        model.showCodeOptions("m1")
        model.removeCode("m1")
        #expect(model.state.body.codes.isEmpty && model.state.body.text == "ab")
        model.undo()
        #expect(source(model) == "xy" && model.state.body.codes.map(\.diagram) == [true])
    }

    /// mermaid-diagrams#AC-007 mermaid-diagrams#AC-008 mermaid-diagrams#AC-034 mermaid-diagrams#AC-037
    @Test func typedSourceIsKeptExactlyInTheDraft() async throws {
        let drafts = NECovDraftRepository()
        let model = try await makeModel(drafts: drafts)
        let typed = "flowchart TD\r\n  甲 --> B 🙂 "

        model.partChanged("m1", text: typed, selection: .caret(typed.utf16.count))

        #expect(await settle { await drafts.entries["note-1"]?.styledBody.codes.map(\.diagram) == [true] })
        let draft = try #require(await drafts.entries["note-1"])
        #expect(draft.styledBody.codeText(draft.bodyCodes[0]).utf16.elementsEqual(typed.utf16))
    }

    /// mermaid-diagrams#AC-010 mermaid-diagrams#AC-036
    @Test func theStartersAreTheSharedOnes() throws {
        let scenario = try SharedScenario.load("note-editor-mermaid.json")
        let shared = try #require(scenario.json["starters"] as? [String: String])

        #expect(shared["FLOWCHART"] == MermaidTemplate.flowchart.source)
        #expect(shared["SEQUENCE"] == MermaidTemplate.sequence.source)
        #expect(shared["CLASS"] == MermaidTemplate.classDiagram.source)
        #expect(shared["STATE"] == MermaidTemplate.state.source)
        #expect(shared.count == MermaidTemplate.allCases.count)
    }

    /// mermaid-diagrams#AC-021 mermaid-diagrams#AC-035
    @Test func theDraftKeepsDiagramsApartFromCodeAndRefusesOnesThatDoNotFit() throws {
        let codes = [CodeRange(id: "c1", start: 0, end: 1, language: "kotlin"),
                     CodeRange(id: "m1", start: 2, end: 3, language: nil, diagram: true)]
        let draft = DraftText(title: "t", body: "a\nb", bodyCodes: codes)

        let data = try JSONEncoder().encode(draft)
        let object = try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
        #expect((object["bodyCodes"] as? [[String: Any]])?.map { $0["id"] as? String } == ["c1"])
        #expect((object["bodyMermaids"] as? [[String: Any]])?.map { $0["id"] as? String } == ["m1"])
        #expect(try JSONDecoder().decode(DraftText.self, from: data).bodyCodes == codes)

        for stored in [#"[{"id":"m1","start":0,"end":9}]"#,
                       #"[{"id":"m1","start":0,"end":1,"language":"kotlin"}]"#] {
            let bad = Data(#"{"title":"t","body":"a","bodyMermaids":\#(stored)}"#.utf8)
            #expect(throws: DecodingError.self) { try JSONDecoder().decode(DraftText.self, from: bad) }
        }
    }
}
