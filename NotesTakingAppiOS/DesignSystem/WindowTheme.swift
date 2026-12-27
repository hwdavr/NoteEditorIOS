import SwiftUI
import UIKit

extension View {
    /// Holds the app's window in the chosen theme, sheets, alerts and the keyboard included; `system` leaves it to
    /// the device (settings-tab#AC-019).
    func windowTheme(_ choice: ThemeChoice) -> some View {
        background(WindowThemeApplier(style: choice.interfaceStyle).accessibilityHidden(true))
    }
}

extension ThemeChoice {
    var interfaceStyle: UIUserInterfaceStyle {
        switch self {
        case .light: .light
        case .dark: .dark
        case .system: .unspecified
        }
    }
}

private struct WindowThemeApplier: UIViewRepresentable {
    let style: UIUserInterfaceStyle

    func makeUIView(context: Context) -> WindowThemeView {
        let view = WindowThemeView()
        view.isUserInteractionEnabled = false
        view.style = style
        return view
    }

    func updateUIView(_ view: WindowThemeView, context: Context) {
        view.style = style
    }
}

/// Applies the style as soon as it has a window, which is before the first frame is drawn.
final class WindowThemeView: UIView {
    var style: UIUserInterfaceStyle = .unspecified {
        didSet { window?.overrideUserInterfaceStyle = style }
    }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        window?.overrideUserInterfaceStyle = style
    }
}
