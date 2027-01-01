import SwiftUI
import UIKit
import UniformTypeIdentifiers

/// One diagram on the whole screen, with zoom, Fit, Copy source and Share SVG (mermaid-diagrams#AC-004, AC-005). It
/// changes nothing in the note, so it is offered for a read-only one too, and leaving it returns to the note as it was.
struct DiagramViewer: View {
    let model: EditorViewModel

    private static let range: ClosedRange<CGFloat> = 0.25...4
    private static let step: CGFloat = 1.25

    @State private var zoom: CGFloat = 1
    @State private var pan: CGSize = .zero
    @GestureState private var pinch: CGFloat = 1
    @GestureState private var drag: CGSize = .zero
    @State private var canvas: CGSize = .zero

    private var id: String? { model.state.diagrams.viewer }

    private var diagram: Diagram? {
        if let id, case .ready(let diagram) = model.render(of: id) { return diagram }
        return nil
    }

    var body: some View {
        ZStack {
            VStack(spacing: 0) {
                header
                canvasArea
                actions
            }
            // The failure dialog is modal: nothing behind it can be used or read out.
            .allowsHitTesting(!model.state.diagrams.shareFailed)
            .accessibilityHidden(model.state.diagrams.shareFailed)
            if model.state.diagrams.shareFailed { shareFailedDialog }
        }
        .background(ThemeColors.background)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("mermaid_viewer")
        .onChange(of: gone, initial: true) { _, gone in if gone { model.closeViewer() } }
        .sheet(isPresented: sharing) {
            if let file = model.state.diagrams.share {
                ShareSheet(file: file) { model.diagramShared(failed: $0) }
            }
        }
    }

    /// A block that is gone, or that no longer draws, has nothing to show here.
    private var gone: Bool {
        guard let id, model.shownBody.code(id: id)?.diagram == true else { return true }
        guard let render = model.render(of: id) else { return false }
        if case .ready = render { return false }
        return true
    }

    private var sharing: Binding<Bool> {
        Binding(get: { model.state.diagrams.share != nil },
                set: { if !$0 && model.state.diagrams.share != nil { model.diagramShared(failed: false) } })
    }

    private var shareFailedDialog: some View {
        EditorDialog(
            title: "editor_mermaid_share_error_title", message: "editor_mermaid_share_error_message",
            identifier: "mermaid_share_error_dialog",
            actions: [
                .init("editor_mermaid_share_error_ok", "mermaid_share_error_dismiss", secondary: true,
                      model.dismissShareError)
            ]
        )
    }

    private var header: some View {
        HStack(spacing: 12) {
            SquareIconButton(systemImage: "chevron.left", size: 20, label: "editor_back_label",
                             identifier: "mermaid_viewer_back") { model.closeViewer() }
            Text("editor_mermaid_viewer_title").font(.system(size: 24, weight: .bold))
                .frame(maxWidth: .infinity, alignment: .leading)
                .accessibilityAddTraits(.isHeader)
            if let id, model.state.copiedBlock == id {
                Label("editor_code_copied", systemImage: "checkmark")
                    .font(.system(size: 13)).foregroundStyle(ThemeColors.textSecondary)
                    .accessibilityIdentifier("code_copied")
            }
        }
        .padding(.horizontal, 4)
    }

    private var scale: CGFloat { (zoom * pinch).clamped(to: Self.range) }

    private var canvasArea: some View {
        ZStack(alignment: .bottom) {
            if let diagram {
                Canvas { context, size in
                    var placed = context
                    let scale = scale
                    // The space under the zoom controls is left free.
                    placed.translateBy(
                        x: (size.width - diagram.size.width * scale) / 2 + pan.width + drag.width,
                        y: (size.height - 88 - diagram.size.height * scale) / 2 + pan.height + drag.height
                    )
                    placed.scaleBy(x: scale, y: scale)
                    DiagramDrawing.draw(diagram, in: placed)
                }
                .contentShape(Rectangle())
                .gesture(moving)
                .simultaneousGesture(pinching)
                .accessibilityElement()
                .accessibilityAddTraits(.isImage)
                .accessibilityLabel(Text("editor_mermaid_chart_description \(diagram.labels)"))
                .accessibilityIdentifier("mermaid_viewer_canvas")
                zoomControls(diagram).padding(.bottom, 8)
            } else {
                ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(ThemeColors.surface)
        .clipShape(RoundedRectangle(cornerRadius: 18))
        .overlay { RoundedRectangle(cornerRadius: 18).strokeBorder(ThemeColors.border, lineWidth: 1) }
        .onGeometryChange(for: CGSize.self, of: \.size) { canvas = $0 }
        .padding(.horizontal, 16)
    }

    private var moving: some Gesture {
        DragGesture()
            .updating($drag) { value, drag, _ in drag = value.translation }
            .onEnded { value in
                pan.width += value.translation.width
                pan.height += value.translation.height
            }
    }

    private var pinching: some Gesture {
        MagnifyGesture()
            .updating($pinch) { value, pinch, _ in pinch = value.magnification }
            .onEnded { zoom = (zoom * $0.magnification).clamped(to: Self.range) }
    }

    private func fit(_ diagram: Diagram) {
        let fitted = min((canvas.width - 32) / diagram.size.width, (canvas.height - 104) / diagram.size.height)
        zoom = fitted.clamped(to: Self.range)
        pan = .zero
    }

    private func zoomControls(_ diagram: Diagram) -> some View {
        HStack(spacing: 0) {
            zoomButton("minus", "editor_mermaid_zoom_out", "mermaid_zoom_out", enabled: zoom > Self.range.lowerBound) {
                zoom = (zoom / Self.step).clamped(to: Self.range)
            }
            Text(Double(scale), format: .percent.precision(.fractionLength(0)))
                .font(.system(size: 16, weight: .semibold)).monospacedDigit()
                .frame(minWidth: 56)
                .accessibilityIdentifier("mermaid_zoom_value")
            zoomButton("plus", "editor_mermaid_zoom_in", "mermaid_zoom_in", enabled: zoom < Self.range.upperBound) {
                zoom = (zoom * Self.step).clamped(to: Self.range)
            }
            Button { fit(diagram) } label: {
                Label("editor_mermaid_fit", systemImage: "viewfinder")
                    .font(.system(size: 14, weight: .semibold))
                    .padding(.horizontal, 12).frame(minHeight: 40)
                    .background(ThemeColors.accentPurple, in: Capsule())
                    .frame(minHeight: 48).contentShape(Rectangle())
            }
            .buttonStyle(UndimmedButtonStyle())
            .padding(.leading, 8)
            .accessibilityIdentifier("mermaid_fit")
        }
        .padding(8)
        .background(ThemeColors.surface, in: Capsule())
        .overlay { Capsule().strokeBorder(ThemeColors.border, lineWidth: 1) }
        .shadow(color: ThemeColors.scrim.opacity(0.4), radius: 8, y: 4)
    }

    private func zoomButton(
        _ icon: String, _ label: LocalizedStringKey, _ identifier: String, enabled: Bool,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            Image(systemName: icon).font(.system(size: 18, weight: .medium))
                .frame(width: 48, height: 48).contentShape(Rectangle())
        }
        .buttonStyle(UndimmedButtonStyle())
        .disabled(!enabled)
        .opacity(enabled ? 1 : 0.38)
        .accessibilityLabel(Text(label))
        .accessibilityIdentifier(identifier)
    }

    private var actions: some View {
        HStack(spacing: 16) {
            action("editor_mermaid_copy_source", "square.on.square", "mermaid_copy_source",
                   fill: ThemeColors.surface) { copy() }
            action("editor_mermaid_share_svg", "square.and.arrow.up", "mermaid_share_svg",
                   fill: ThemeColors.accentPurple) { if let id { model.shareDiagram(id) } }
        }
        .padding(16)
    }

    private func action(
        _ label: LocalizedStringKey, _ icon: String, _ identifier: String, fill: Color,
        perform: @escaping () -> Void
    ) -> some View {
        Button(action: perform) {
            Label(label, systemImage: icon).font(.system(size: 14, weight: .semibold))
                .frame(maxWidth: .infinity, minHeight: 48)
                .background(fill, in: RoundedRectangle(cornerRadius: 12))
                .overlay { RoundedRectangle(cornerRadius: 12).strokeBorder(ThemeColors.border, lineWidth: 1) }
                .contentShape(Rectangle())
        }
        .buttonStyle(UndimmedButtonStyle())
        .accessibilityIdentifier(identifier)
    }

    private func copy() {
        guard let id, let block = model.shownBody.code(id: id) else { return }
        let source = model.shownBody.codeText(block)
        UIPasteboard.general.setItems([[UTType.plainText.identifier: source]], options: [.localOnly: true])
        model.codeCopied(id)
    }
}

/// The system share sheet with the one file. Closing it changes nothing; only a failed action is reported.
private struct ShareSheet: UIViewControllerRepresentable {
    let file: URL
    let finished: (Bool) -> Void

    func makeUIViewController(context: Context) -> UIActivityViewController {
        let sheet = UIActivityViewController(activityItems: [file], applicationActivities: nil)
        sheet.completionWithItemsHandler = { _, _, _, error in finished(error != nil) }
        return sheet
    }

    func updateUIViewController(_ controller: UIActivityViewController, context: Context) {
        // The sheet is made with its one file, which never changes while it is shown.
    }
}

private extension CGFloat {
    func clamped(to range: ClosedRange<CGFloat>) -> CGFloat {
        Swift.min(Swift.max(self, range.lowerBound), range.upperBound)
    }
}
