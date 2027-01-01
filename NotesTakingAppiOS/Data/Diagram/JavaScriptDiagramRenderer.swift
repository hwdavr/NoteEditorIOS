import Foundation
import JavaScriptCore
import os

/// The bundled Mermaid script in the system JavaScriptCore. The context has no access to the app: it holds the one
/// script, and the source reaches it as an argument, never as part of a script. JavaScriptCore offers no public time
/// limit, so the script's size limits bound a run; it runs off the main actor.
actor JavaScriptDiagramRenderer: DiagramRendering {
    private static let log = Logger(
        subsystem: Bundle.main.bundleIdentifier ?? "com.example.notesapp", category: "Diagram"
    )
    private static let maxSourceLength = 16 * 1024

    private let bundle: Bundle
    private var context: JSContext?

    init(bundle: Bundle = .main) {
        self.bundle = bundle
    }

    func render(_ source: String, palette: DiagramPalette) async -> DiagramRender {
        guard source.utf16.count <= Self.maxSourceLength else { return .unsupported }
        guard let context = engine(), let colors = try? JSONEncoder().encode(palette) else { return .failed }
        let function = context.objectForKeyedSubscript("renderMermaid")
        let output = function?.call(withArguments: [source, String(bytes: colors, encoding: .utf8) ?? ""])
        if context.exception != nil {
            context.exception = nil
            self.context = nil
            Self.log.error("rendering failed")
            return .failed
        }
        return output?.toString().map(DiagramJSON.render(from:)) ?? .failed
    }

    private func engine() -> JSContext? {
        if let context { return context }
        guard let context = JSContext(),
              let url = bundle.url(forResource: "mermaid-render", withExtension: "js", subdirectory: "Mermaid"),
              let script = try? String(contentsOf: url, encoding: .utf8) else { return unavailable() }
        // The script's plugins register in microtasks, which run before this call returns.
        context.evaluateScript(script)
        if context.exception != nil { return unavailable() }
        self.context = context
        return context
    }

    private func unavailable() -> JSContext? {
        Self.log.error("the diagram renderer is unavailable")
        return nil
    }
}
