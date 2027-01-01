import Foundation

/// Drawing a diagram and writing its SVG for another app.
struct DiagramEngines: Sendable {
    let renderer: any DiagramRendering
    let files: any DiagramFiling
}

/// What became of `source`; it stands only while the block still holds that source.
struct RenderedDiagram: Equatable, Sendable {
    let source: String
    let result: DiagramRender
}

/// How the diagram blocks of the open note are shown. None of it is stored with the note.
struct DiagramsState: Equatable, Sendable {
    /// The view the user chose, true for the chart; a block with no entry follows the note's access.
    var chosen: [String: Bool] = [:]
    var renders: [String: RenderedDiagram] = [:]
    /// The block shown full screen.
    var viewer: String?
    /// The written SVG waiting to be handed to the system, and whether the last share failed.
    var share: URL?
    var shareFailed = false
}

extension DiagramPalette {
    /// The shared file is drawn in the light colors on white, whatever the theme (approved with the plan).
    static let shared = DiagramPalette(
        background: "#ffffff", node: "#e7e4ff", border: "#c7ccd9", line: "#686380", text: "#191627"
    )
}

extension EditorViewModel {
    /// A note that cannot be changed here shows its charts first (mermaid-diagrams#AC-006).
    var chartsOnly: Bool {
        guard case .editable = note.access else { return true }
        return state.conflict == .latest && !editable && !actionRunning
    }

    /// The block's render for what it holds now; `nil` while there is none yet.
    func render(of id: String) -> DiagramRender? {
        let body = shownBody
        guard let block = body.code(id: id), block.diagram, let rendered = state.diagrams.renders[id],
              rendered.source.utf16.elementsEqual(body.codeText(block).utf16) else { return nil }
        return rendered.result
    }

    /// A chart that cannot be drawn leaves the source reachable, even where nothing can be changed (AC-038).
    func sourceReachable(_ id: String) -> Bool {
        guard chartsOnly else { return true }
        switch render(of: id) {
        case .invalid, .unsupported, .failed: return true
        default: return false
        }
    }

    func showsChart(_ id: String) -> Bool {
        !sourceReachable(id) || (state.diagrams.chosen[id] ?? chartsOnly)
    }

    /// Edit Code or View Chart. Asking for the chart again draws one that had failed once more.
    func showDiagram(_ id: String, chart: Bool) {
        guard chart || sourceReachable(id) else { return }
        var diagrams = state.diagrams
        if chart && render(of: id) == .failed { diagrams.renders[id] = nil }
        diagrams.chosen[id] = chart
        if chart && state.focusedPart == id { state.focusedPart = nil }
        state.diagrams = diagrams
    }

    func openViewer(_ id: String) {
        guard case .ready = render(of: id) else { return }
        state.diagrams.viewer = id
    }

    func closeViewer() {
        sharing?.cancel()
        sharing = nil
        state.diagrams.viewer = nil
        state.diagrams.share = nil
        state.diagrams.shareFailed = false
    }

    /// Writes the shown diagram's SVG for the system to share; one at a time.
    func shareDiagram(_ id: String) {
        guard sharing == nil, case .ready(let diagram) = render(of: id) else { return }
        sharing = Task {
            let file = await diagramEngines.files.export(diagram.svg)
            guard !Task.isCancelled else { return }
            state.diagrams.share = file
            state.diagrams.shareFailed = file == nil
            sharing = nil
        }
    }

    /// The system sheet closed; `failed` only when the chosen action could not take the file.
    func diagramShared(failed: Bool) {
        state.diagrams.share = nil
        state.diagrams.shareFailed = failed
    }

    func dismissShareError() {
        state.diagrams.shareFailed = false
    }

    /// Draws the charts on screen. A change made while one is being drawn is picked up by the same pass, and a result
    /// is shown only while its block holds the source it was drawn from.
    func renderShownDiagrams() {
        guard rendering == nil, staleDiagram() != nil else { return }
        rendering = Task {
            while let block = staleDiagram() {
                let source = shownBody.codeText(block)
                let result = await diagramEngines.renderer.render(source, palette: .shared)
                state.diagrams.renders[block.id] = RenderedDiagram(source: source, result: result)
            }
            rendering = nil
        }
    }

    /// The first block that wants a chart and has none for its source.
    private func staleDiagram() -> CodeRange? {
        let body = shownBody
        return body.codes.first { block in
            guard block.diagram else { return false }
            // Asked of what is chosen and not of `showsChart`, which depends on the result being looked for.
            let wanted = state.diagrams.chosen[block.id] ?? chartsOnly
            guard wanted || state.diagrams.viewer == block.id else { return false }
            return state.diagrams.renders[block.id]?.source.utf16.elementsEqual(body.codeText(block).utf16) != true
        }
    }
}
