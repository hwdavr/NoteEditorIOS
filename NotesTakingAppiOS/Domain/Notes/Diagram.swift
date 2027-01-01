import Foundation

/// What a shape is painted as; the app's theme decides the color of each.
enum DiagramRole: String, Sendable {
    case node, border, line, text
}

/// One step of a path, in the diagram's own units.
enum DiagramStep: Equatable, Sendable {
    case move(CGPoint)
    case line(CGPoint)
    case curve(CGPoint, CGPoint, CGPoint)
    case close
}

/// Where a label's x is: at its start, its middle or its end.
enum DiagramAnchor: String, Sendable {
    case start, middle, end
}

struct DiagramPath: Equatable, Sendable {
    let steps: [DiagramStep]
    let fill: DiagramRole?
    let stroke: DiagramRole?
    let strokeWidth: CGFloat
    let dashes: [CGFloat]
}

/// One line of text whose baseline is at `origin.y`.
struct DiagramLabel: Equatable, Sendable {
    let origin: CGPoint
    let text: String
    let size: CGFloat
    let bold: Bool
    let italic: Bool
    let anchor: DiagramAnchor
    let fill: DiagramRole
}

enum DiagramShape: Equatable, Sendable {
    case path(DiagramPath)
    case label(DiagramLabel)
}

/// A drawn diagram of `size` units with its origin at the top left, and the `svg` that Share sends.
struct Diagram: Equatable, Sendable {
    let size: CGSize
    let shapes: [DiagramShape]
    let svg: String
}

/// What became of a source. Only `ready` has anything to draw; the source itself is never changed.
enum DiagramRender: Equatable, Sendable {
    case ready(Diagram)
    case empty
    /// The source has a mistake.
    case invalid
    /// The source is outside the approved syntax or over the size limits (mermaid-diagrams#AC-023).
    case unsupported
    /// The engine is unavailable or answered with something unreadable.
    case failed
}

/// The colors of the shared file, each `#rrggbb` (the plan's light colors on a white background).
struct DiagramPalette: Equatable, Encodable, Sendable {
    let background: String
    let node: String
    let border: String
    let line: String
    let text: String
}

/// Draws Mermaid source on the device, without a network request (mermaid-diagrams#AC-013, AC-033).
protocol DiagramRendering: Sendable {
    func render(_ source: String, palette: DiagramPalette) async -> DiagramRender
}

/// Where a diagram's SVG is put for the app the user shares it with.
protocol DiagramFiling: Sendable {
    /// The file holding `svg`; `nil` when it could not be written.
    func export(_ svg: String) async -> URL?
}
