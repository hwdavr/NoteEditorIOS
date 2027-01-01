import CryptoKit
import Foundation
import Testing
@testable import NotesTakingAppiOS

/// The real renderer: the bundled Mermaid script in the system JavaScriptCore.
struct DiagramRendererPlatformTests {
    private let renderer = JavaScriptDiagramRenderer()
    private let light = DiagramPalette(
        background: "#ffffff", node: "#ffffff", border: "#686380", line: "#686380", text: "#191627"
    )

    private func labels(_ render: DiagramRender) -> [String] {
        guard case .ready(let diagram) = render else { return [] }
        return diagram.shapes.compactMap { shape in
            if case .label(let label) = shape { return label.text }
            return nil
        }
    }

    private func status(_ render: DiagramRender) -> String {
        switch render {
        case .ready: "ready"
        case .empty: "empty"
        case .invalid: "invalid"
        case .unsupported: "unsupported"
        case .failed: "failed"
        }
    }

    /// mermaid-diagrams#AC-024 mermaid-diagrams#AC-025 mermaid-diagrams#AC-026 mermaid-diagrams#AC-027 mermaid-diagrams#AC-028 mermaid-diagrams#AC-023 mermaid-diagrams#AC-029 mermaid-diagrams#AC-013
    @Test func everySharedVectorRendersOnTheRealEngine() async throws {
        let scenario = try SharedScenario.load("note-editor-mermaid-render.json")
        let cases = try #require(scenario.json["cases"] as? [[String: Any]])

        for vector in cases {
            let id = try #require(vector["id"] as? String)
            let result = await renderer.render(try #require(vector["source"] as? String), palette: light)
            #expect(status(result) == vector["status"] as? String, "\(id)")
            if let texts = vector["texts"] as? [String] {
                #expect(labels(result) == texts, "\(id)")
            }
        }
    }

    /// mermaid-diagrams#AC-013
    @Test func theLargestSupportedDiagramRenders() async {
        let chain = "flowchart TD\n" + (0..<127).map { "N\($0) --> N\($0 + 1)" }.joined(separator: "\n")

        let result = await renderer.render(chain, palette: light)

        #expect(status(result) == "ready")
    }

    @Test func theShippedScriptIsTheOneTheVectorsWereMadeWith() throws {
        let bundle = Bundle.main
        let url = try #require(
            bundle.url(forResource: "mermaid-render", withExtension: "js", subdirectory: "Mermaid")
        )
        let digest = SHA256.hash(data: try Data(contentsOf: url)).map { String(format: "%02x", $0) }.joined()
        let notice = try #require(bundle.url(forResource: "NOTICE", withExtension: "txt", subdirectory: "Mermaid"))

        #expect(digest == (try SharedScenario.load("note-editor-mermaid-render.json")).json["scriptSha256"] as? String)
        #expect(try String(contentsOf: notice, encoding: .utf8).contains("MIT License"))
    }

    /// mermaid-diagrams#AC-012
    @Test func aMissingScriptIsAFailedRender() async {
        let missing = JavaScriptDiagramRenderer(bundle: Bundle(for: BundleMarker.self))

        let result = await missing.render("flowchart TD\nA --> B", palette: light)

        #expect(result == .failed)
    }
}

private final class BundleMarker {}
