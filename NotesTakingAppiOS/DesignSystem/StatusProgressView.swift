import SwiftUI

private struct ReviewStaticProgressKey: EnvironmentKey {
    static let defaultValue = false
}

extension EnvironmentValues {
    /// True only inside the review previews: the indicator is drawn as a fixed ring so the capture reaches a
    /// settled frame. Production never sets it, so runtime screens always show the system spinner.
    var reviewStaticProgress: Bool {
        get { self[ReviewStaticProgressKey.self] }
        set { self[ReviewStaticProgressKey.self] = newValue }
    }
}

/// Indeterminate status indicator with a fixed layout size, used by every loading, pending and signing-out state.
struct StatusProgressView: View {
    let diameter: CGFloat
    var identifier: String?
    /// What the identified element announces.
    var label: LocalizedStringKey?
    var color = ThemeColors.primary
    @Environment(\.reviewStaticProgress) private var isStatic

    var body: some View {
        Group {
            if isStatic {
                Circle()
                    .trim(from: 0, to: 0.75)
                    .stroke(color, style: StrokeStyle(lineWidth: max(2, diameter / 10), lineCap: .round))
                    .rotationEffect(.degrees(-90))
                    .padding(max(1, diameter / 10))
            } else {
                // The system spinner is 20 pt; scale it to the designed diameter.
                ProgressView().tint(color).scaleEffect(diameter / 20)
            }
        }
        .frame(width: diameter, height: diameter)
        .accessibilityHidden(true)
        // One element of exactly the laid-out size, so callers can identify and measure the indicator.
        .background {
            if let identifier {
                Color.clear
                    .accessibilityElement()
                    .accessibilityLabel(label.map { Text($0) } ?? Text(verbatim: ""))
                    .accessibilityIdentifier(identifier)
            }
        }
    }
}
