import SwiftUI

extension Diagram {
    /// What a screen reader is told a chart holds: its labels in drawing order.
    var labels: String {
        shapes.compactMap { shape in
            if case .label(let label) = shape { return label.text }
            return nil
        }.formatted(.list(type: .and, width: .narrow))
    }
}

/// Draws a diagram in its own units, colored for the theme in effect; the caller scales and places it.
enum DiagramDrawing {
    private static let nodeCorner: CGFloat = 8

    static func draw(_ diagram: Diagram, in context: GraphicsContext) {
        for shape in diagram.shapes {
            switch shape {
            case .path(let path): draw(path, in: context)
            case .label(let label): draw(label, in: context)
            }
        }
    }

    private static func color(_ role: DiagramRole) -> Color {
        switch role {
        case .node: ThemeColors.accentPurple
        case .border: ThemeColors.sheetGrabber
        case .line: ThemeColors.textSecondary
        case .text: ThemeColors.textPrimary
        }
    }

    private static func draw(_ shape: DiagramPath, in context: GraphicsContext) {
        // Nodes are the design's rounded, borderless boxes; the shared file keeps its own outlines.
        let node = shape.fill == .node
        let path = node ? rounded(shape.steps) : self.path(shape.steps)
        if let fill = shape.fill { context.fill(path, with: .color(color(fill))) }
        if let stroke = shape.stroke, !node {
            // A dash pattern takes pairs, so an odd one is repeated as SVG does.
            let dashes = shape.dashes.count.isMultiple(of: 2) ? shape.dashes : shape.dashes + shape.dashes
            context.stroke(path, with: .color(color(stroke)),
                           style: StrokeStyle(lineWidth: shape.strokeWidth, dash: dashes))
        }
    }

    private static func path(_ steps: [DiagramStep]) -> Path {
        Path { path in
            for step in steps {
                switch step {
                case .move(let point): path.move(to: point)
                case .line(let point): path.addLine(to: point)
                case .curve(let first, let second, let end):
                    path.addCurve(to: end, control1: first, control2: second)
                case .close: path.closeSubpath()
                }
            }
        }
    }

    /// A node drawn with straight edges only gets rounded corners; any curved outline is already its own shape.
    private static func rounded(_ steps: [DiagramStep]) -> Path {
        var corners: [CGPoint] = []
        for step in steps {
            switch step {
            case .move(let point), .line(let point): corners.append(point)
            case .curve: return path(steps)
            case .close: break
            }
        }
        guard corners.count > 2, let last = corners.last else { return path(steps) }
        return Path { path in
            path.move(to: CGPoint(x: (last.x + corners[0].x) / 2, y: (last.y + corners[0].y) / 2))
            for (index, corner) in corners.enumerated() {
                path.addArc(tangent1End: corner, tangent2End: corners[(index + 1) % corners.count], radius: nodeCorner)
            }
            path.closeSubpath()
        }
    }

    private static func draw(_ label: DiagramLabel, in context: GraphicsContext) {
        var text = Text(verbatim: label.text)
            .font(.system(size: label.size, weight: label.bold ? .bold : .regular))
            .foregroundStyle(color(label.fill))
        if label.italic { text = text.italic() }
        let resolved = context.resolve(text)
        let unbounded = CGSize(width: CGFloat.greatestFiniteMagnitude, height: .greatestFiniteMagnitude)
        let size = resolved.measure(in: unbounded)
        let shift: CGFloat = switch label.anchor {
        case .start: 0
        case .middle: size.width / 2
        case .end: size.width
        }
        let origin = CGPoint(x: label.origin.x - shift, y: label.origin.y - resolved.firstBaseline(in: size))
        context.draw(resolved, in: CGRect(origin: origin, size: size))
    }
}

/// The chart of one diagram, or why there is none (mermaid-diagrams#AC-003, AC-028). `render` is `nil` meanwhile.
struct MermaidChart: View {
    let render: DiagramRender?
    let fullScreen: () -> Void

    var body: some View {
        switch render {
        case .ready(let diagram): chart(diagram)
        case .empty:
            status("chevron.left.forwardslash.chevron.right", "editor_mermaid_empty_chart", ThemeColors.textSecondary)
        case .unsupported: status("info.square", "editor_mermaid_unsupported", ThemeColors.textSecondary)
        case .invalid, .failed: status("exclamationmark.triangle", "editor_mermaid_error", ThemeColors.error)
        case nil:
            ProgressView()
                .frame(maxWidth: .infinity, minHeight: 132)
                .background(ThemeColors.background, in: RoundedRectangle(cornerRadius: 12))
                .accessibilityLabel(Text("editor_mermaid_rendering"))
                .accessibilityIdentifier("mermaid_rendering")
        }
    }

    /// A chart is fitted to the card and never enlarged; the viewer is where it is zoomed.
    private func chart(_ diagram: Diagram) -> some View {
        VStack(alignment: .trailing, spacing: 0) {
            FittedDiagram(size: diagram.size) {
                Canvas { context, size in
                    let scale = size.width / diagram.size.width
                    var scaled = context
                    scaled.scaleBy(x: scale, y: scale)
                    DiagramDrawing.draw(diagram, in: scaled)
                }
            }
            .padding(16)
            .frame(maxWidth: .infinity)
            .background(ThemeColors.background, in: RoundedRectangle(cornerRadius: 12))
            .accessibilityElement()
            .accessibilityAddTraits(.isImage)
            .accessibilityLabel(Text("editor_mermaid_chart_description \(diagram.labels)"))
            .accessibilityIdentifier("mermaid_chart_canvas")
            Button(action: fullScreen) {
                Label("editor_mermaid_full_screen", systemImage: "viewfinder")
                    .font(.system(size: 14, weight: .semibold))
                    .padding(.horizontal, 12).frame(minHeight: 48).contentShape(Rectangle())
            }
            .buttonStyle(UndimmedButtonStyle())
            .accessibilityIdentifier("mermaid_fullscreen")
        }
    }

    /// The icon and the words say which outcome this is without relying on color.
    private func status(_ icon: String, _ message: LocalizedStringKey, _ color: Color) -> some View {
        VStack(spacing: 12) {
            Image(systemName: icon).font(.system(size: 18, weight: .medium))
                .frame(width: 36, height: 36)
                .background(ThemeColors.surface, in: RoundedRectangle(cornerRadius: 12))
                .accessibilityHidden(true)
            Text(message).font(.system(size: 14, weight: .medium)).multilineTextAlignment(.center)
        }
        .foregroundStyle(color)
        .padding(16)
        .frame(maxWidth: .infinity, minHeight: 132)
        .background(ThemeColors.background, in: RoundedRectangle(cornerRadius: 12))
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("mermaid_chart_status")
    }
}

/// Gives its content the diagram's shape, as wide as offered up to the diagram's own size and no taller than 360.
private struct FittedDiagram: Layout {
    let size: CGSize

    private func fitted(_ width: CGFloat?) -> CGSize {
        let scale = min(1, (width ?? size.width) / size.width, 360 / size.height)
        return CGSize(width: size.width * scale, height: size.height * scale)
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        fitted(proposal.width)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let own = fitted(bounds.width)
        for subview in subviews {
            subview.place(at: CGPoint(x: bounds.midX, y: bounds.minY), anchor: .top, proposal: ProposedViewSize(own))
        }
    }
}
