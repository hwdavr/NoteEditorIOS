import SwiftUI

/// Sweep and timing shared by every loading placeholder; Home's folder strip defined them first.
enum ShimmerSpec {
    /// Seconds for one linear pass of the highlight.
    static let duration: Double = 1.5
    /// The highlight starts this far (pt) before the surface and ends this far after it, at least.
    static let minimumTravel: CGFloat = 100
}

private struct ShimmerPreviewStaticKey: EnvironmentKey {
    static let defaultValue = false
}

extension EnvironmentValues {
    /// Shows the static look in a review preview. The app never sets it; it follows the system setting.
    var shimmerPreviewStatic: Bool {
        get { self[ShimmerPreviewStaticKey.self] }
        set { self[ShimmerPreviewStaticKey.self] = newValue }
    }
}

/// One loading placeholder surface: a base fill crossed by a diagonal highlight, or the plain base fill when the
/// system reduces motion. The caller supplies the colors and the shape (by clipping or masking the surface), so
/// several blocks can share one sweep.
struct Shimmer: View {
    let base: Color
    let highlight: Color
    /// Read here and nowhere else, so every shimmer follows the system setting.
    @Environment(\.accessibilityReduceMotion) private var systemReduceMotion
    /// Set only inside `#Preview`, which needs a settled frame; no app or UI-test launch sets it.
    @Environment(\.shimmerPreviewStatic) private var previewStatic
    @Environment(\.colorScheme) private var colorScheme
    @State private var sweeping = false
    @State private var width: CGFloat = 0

    /// How far, in surface widths, the band starts before and ends after the surface.
    private var shift: CGFloat {
        let travel = max(1, ShimmerSpec.minimumTravel / max(width, 1))
        return sweeping ? travel : -travel
    }

    private var reduceMotion: Bool { systemReduceMotion || previewStatic }

    var body: some View {
        Rectangle()
            .fill(colorScheme == .dark ? ThemeColors.neutralFill : base)
            .overlay {
                if !reduceMotion {
                    // The band moves by shifting the gradient's own points, so the drawing never extends past
                    // the surface and adds nothing to its layout or accessibility frame.
                    LinearGradient(colors: [.clear, colorScheme == .dark ? ThemeColors.border : highlight, .clear],
                                   startPoint: UnitPoint(x: shift, y: 0),
                                   endPoint: UnitPoint(x: 1 + shift, y: 1))
                        .accessibilityHidden(true)
                        .allowsHitTesting(false)
                }
            }
            .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
            .clipped()
            .onAppear {
                guard !reduceMotion else { return }
                withAnimation(.linear(duration: ShimmerSpec.duration).repeatForever(autoreverses: false)) {
                    sweeping = true
                }
            }
    }
}
