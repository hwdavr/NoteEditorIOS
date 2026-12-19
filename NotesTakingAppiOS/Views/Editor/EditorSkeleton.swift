import SwiftUI

/// The loading placeholder of the editor: a plain title bar above seven body lines on one shared shimmer. It shows
/// no text, so no title appears before the note is loaded.
struct EditorSkeleton: View {
    private enum Metrics {
        static let inset: CGFloat = 16
        static let titleTop: CGFloat = 28
        static let titleSize = CGSize(width: 150, height: 28)
        static let titleRadius: CGFloat = 8
        static let titleToBody: CGFloat = 20
        static let lineHeight: CGFloat = 14
        static let lineRadius: CGFloat = 7
        static let lineGap: CGFloat = 14
        static let paragraphGap: CGFloat = 44
        /// Line widths as fractions of the content width, one array per paragraph.
        static let paragraphs: [[CGFloat]] = [[1, 0.9, 0.95, 0.58], [0.79, 1, 0.69]]
    }

    var body: some View {
        GeometryReader { proxy in
            Shimmer(base: ThemeColors.neutralFill, highlight: ThemeColors.surface.opacity(0.6))
                .mask(alignment: .topLeading) {
                    blocks(contentWidth: max(0, proxy.size.width - 2 * Metrics.inset))
                        .frame(width: proxy.size.width, height: proxy.size.height, alignment: .topLeading)
                }
        }
        .background(ThemeColors.background)
        // One element named "Loading note…"; the blocks and the sweep are hidden from the reader.
        .accessibilityRepresentation {
            Color.clear.accessibilityLabel(Text("editor_loading_label"))
                .accessibilityIdentifier("editor_loading_skeleton")
        }
        .onAppear { EditorAnnouncer.post(String(localized: "editor_loading_label"), priority: .polite) }
    }

    private func blocks(contentWidth: CGFloat) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            RoundedRectangle(cornerRadius: Metrics.titleRadius)
                .frame(width: Metrics.titleSize.width, height: Metrics.titleSize.height)
            ForEach(Array(Metrics.paragraphs.enumerated()), id: \.offset) { index, widths in
                VStack(alignment: .leading, spacing: Metrics.lineGap) {
                    ForEach(Array(widths.enumerated()), id: \.offset) { _, fraction in
                        RoundedRectangle(cornerRadius: Metrics.lineRadius)
                            .frame(width: contentWidth * fraction, height: Metrics.lineHeight)
                    }
                }
                .padding(.top, index == 0 ? Metrics.titleToBody : Metrics.paragraphGap)
            }
        }
        .padding(.top, Metrics.titleTop)
        .padding(.horizontal, Metrics.inset)
    }
}
