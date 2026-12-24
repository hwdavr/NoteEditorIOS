import SwiftUI

/// The two actions on the link the cursor is in, above the toolbar.
struct EditorLinkBar: View {
    let open: () -> Void
    let remove: () -> Void

    var body: some View {
        HStack(spacing: 8) {
            Button(action: remove) {
                label("note_link_remove_label", symbol: "link", color: ThemeColors.error, slashed: true)
                    .background(ThemeColors.surface, in: shape)
                    .overlay(shape.stroke(ThemeColors.error.opacity(0.35), lineWidth: 1))
            }
            .accessibilityIdentifier("editor_link_remove")
            Button(action: open) {
                label("editor_link_open_label", symbol: "arrow.up.forward.square", color: ThemeColors.onPrimary)
                    .background(ThemeColors.primary, in: shape)
            }
            .accessibilityIdentifier("editor_link_open")
        }
        .padding(EdgeInsets(top: 6, leading: 16, bottom: 6, trailing: 16))
        .background(ThemeColors.background)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("editor_link_bar")
    }

    private var shape: RoundedRectangle { RoundedRectangle(cornerRadius: 12) }

    private func label(
        _ key: LocalizedStringKey, symbol: String, color: Color, slashed: Bool = false
    ) -> some View {
        HStack(spacing: 8) {
            Image(systemName: symbol).font(.system(size: 15))
                // SF Symbols has no slashed link, so the slash is drawn over it.
                .overlay { if slashed { Capsule().frame(width: 1.5, height: 20).rotationEffect(.degrees(-45)) } }
                .accessibilityHidden(true)
            Text(key).font(.system(size: 14, weight: .semibold)).lineLimit(1)
        }
        .foregroundStyle(color)
        .frame(maxWidth: .infinity, minHeight: 48)
    }
}
