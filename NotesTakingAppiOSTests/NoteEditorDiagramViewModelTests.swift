import Foundation
import Testing
@testable import NotesTakingAppiOS

/// Viewing a diagram in the editor: the chart, what cannot be drawn, the viewer and sharing.
@MainActor
struct NoteEditorDiagramViewModelTests {
    private let identity = SessionIdentity(subject: "fixture|diagram-view", generation: UUID())
    private static let text = "flowchart TD\nA[Start]"

    private func makeModel(
        access: EditorInitialNote.Access = .editable, renderer: FakeDiagramRenderer = FakeDiagramRenderer(),
        files: FakeDiagramFiles = FakeDiagramFiles(), drafts: NECovDraftRepository = NECovDraftRepository()
    ) async throws -> EditorViewModel {
        let blocks: [[String: Any]] = [
            ["id": "p1", "type": "paragraph", "children": [["text": "ab", "marks": []]], "checked": false],
            ["id": "m1", "type": "mermaid", "children": [["text": Self.text, "marks": []]], "checked": false]
        ]
        let data = try JSONSerialization.data(withJSONObject: ["version": 1, "blocks": blocks], options: [.sortedKeys])
        let content = try #require(String(bytes: data, encoding: .utf8))
        let document = try #require(NoteDocument(content: content))
        let note = EditorInitialNote(
            id: "note-1", title: "Plan", body: document.text, access: access, isNew: false, isFavorite: false,
            version: 1, content: content, bodyCodes: document.styledText.codes
        )
        let model = EditorViewModel(
            note: note, drafts: EditorDraftUseCase(repository: drafts, identity: identity),
            formulaService: NativeFormulaService(), highlighter: FakeCodeHighlighter(),
            diagrams: .fake(renderer, files: files), onBack: {}
        )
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

    /// mermaid-diagrams#AC-003 mermaid-diagrams#AC-011 mermaid-diagrams#AC-033
    @Test func viewChartDrawsTheSourceWithoutWritingTheNote() async throws {
        let renderer = FakeDiagramRenderer()
        let model = try await makeModel(renderer: renderer)
        #expect(!model.showsChart("m1"))
        let body = model.state.body

        model.showDiagram("m1", chart: true)

        #expect(await settle { model.render(of: "m1") == .ready(.sample) })
        #expect(await renderer.requests == [Self.text])
        #expect(model.state.body == body && model.state.status != .saved)
        model.showDiagram("m1", chart: false)
        model.showDiagram("m1", chart: true)
        #expect(await renderer.requests.count == 1)
    }

    /// mermaid-diagrams#AC-012
    @Test func askingForAFailedChartAgainDrawsItOnceMore() async throws {
        let renderer = FakeDiagramRenderer(.failed)
        let model = try await makeModel(renderer: renderer)
        model.showDiagram("m1", chart: true)
        #expect(await settle { model.render(of: "m1") == .failed })

        await renderer.answers(.ready(.sample))
        model.showDiagram("m1", chart: true)

        #expect(await settle { model.render(of: "m1") == .ready(.sample) })
        #expect(await renderer.requests.count == 2)
    }

    /// mermaid-diagrams#AC-006 state:mermaid-readonly
    @Test func aReadOnlyNoteShowsTheChartAndKeepsItsSourceClosed() async throws {
        let model = try await makeModel(access: .readOnly)

        #expect(await settle { model.render(of: "m1") == .ready(.sample) })
        #expect(model.showsChart("m1") && !model.sourceReachable("m1"))
        model.showDiagram("m1", chart: false)
        #expect(model.showsChart("m1"))
        model.openViewer("m1")
        #expect(model.state.diagrams.viewer == "m1")
    }

    /// mermaid-diagrams#AC-038
    @Test func aReadOnlyDiagramThatCannotBeDrawnOpensItsSource() async throws {
        let model = try await makeModel(access: .readOnly, renderer: FakeDiagramRenderer(.unsupported))
        #expect(await settle { model.render(of: "m1") == .unsupported })
        #expect(model.showsChart("m1"))

        model.showDiagram("m1", chart: false)

        #expect(!model.showsChart("m1") && !model.editable)
        model.openViewer("m1")
        #expect(model.state.diagrams.viewer == nil)
    }

    /// mermaid-diagrams#AC-004 mermaid-diagrams#AC-005 mermaid-diagrams#AC-012 state:mermaid-share-error
    @Test func theViewerSharesTheSvgAndAFailureLeavesTheSource() async throws {
        let model = try await makeModel()
        model.openViewer("m1")
        #expect(model.state.diagrams.viewer == nil)
        model.showDiagram("m1", chart: true)
        #expect(await settle { model.render(of: "m1") != nil })
        model.openViewer("m1")
        let body = model.state.body

        model.shareDiagram("m1")
        #expect(await settle { model.state.diagrams.share != nil })
        model.diagramShared(failed: false)
        #expect(model.state.diagrams.share == nil && !model.state.diagrams.shareFailed)
        model.diagramShared(failed: true)
        #expect(model.state.diagrams.shareFailed)
        model.dismissShareError()

        #expect(model.state.diagrams.viewer == "m1" && model.state.body == body)
        model.closeViewer()
        #expect(model.state.diagrams.viewer == nil)
    }

    /// mermaid-diagrams#AC-012
    @Test func aFileThatCannotBeWrittenIsReported() async throws {
        let model = try await makeModel(files: FakeDiagramFiles(file: nil))
        model.showDiagram("m1", chart: true)
        #expect(await settle { model.render(of: "m1") != nil })

        model.shareDiagram("m1")

        #expect(await settle { model.state.diagrams.shareFailed })
        #expect(model.state.diagrams.share == nil)
    }
}
