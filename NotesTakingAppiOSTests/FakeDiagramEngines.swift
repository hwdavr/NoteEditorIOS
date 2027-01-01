import Foundation
@testable import NotesTakingAppiOS

/// Answers with what the test says and records each source it was asked to draw.
actor FakeDiagramRenderer: DiagramRendering {
    var answer: DiagramRender
    private(set) var requests: [String] = []

    init(_ answer: DiagramRender = .ready(.sample)) {
        self.answer = answer
    }

    func answers(_ answer: DiagramRender) {
        self.answer = answer
    }

    func render(_ source: String, palette: DiagramPalette) async -> DiagramRender {
        requests.append(source)
        return answer
    }
}

struct FakeDiagramFiles: DiagramFiling {
    var file: URL? = URL(fileURLWithPath: "/tmp/diagram.svg")

    func export(_ svg: String) async -> URL? { file }
}

extension Diagram {
    static let sample = Diagram(size: CGSize(width: 140, height: 128), shapes: [], svg: "<svg/>")
}

extension DiagramEngines {
    static func fake(_ renderer: FakeDiagramRenderer = FakeDiagramRenderer(),
                     files: FakeDiagramFiles = FakeDiagramFiles()) -> DiagramEngines {
        DiagramEngines(renderer: renderer, files: files)
    }
}
