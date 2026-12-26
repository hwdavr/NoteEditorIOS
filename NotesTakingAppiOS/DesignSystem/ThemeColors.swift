import SwiftUI

/// Semantic color tokens from `UX/design-system/visual-rules.md` (light values) used by the account screens.
enum ThemeColors {
    static let primary = Color(red: 110 / 255, green: 123 / 255, blue: 1)
    static let surface = Color.white
    static let onPrimary = Color.white
    static let background = Color(red: 244 / 255, green: 247 / 255, blue: 1)
    static let textPrimary = Color(red: 25 / 255, green: 22 / 255, blue: 39 / 255)
    static let textSecondary = Color(red: 104 / 255, green: 99 / 255, blue: 128 / 255)
    /// Neutral placeholder and card fills (`neutralFill`).
    static let neutralFill = Color(red: 230 / 255, green: 234 / 255, blue: 242 / 255)
    /// Keywords and strings in highlighted code.
    static let iconGlobe = Color(red: 37 / 255, green: 99 / 255, blue: 235 / 255)
    static let iconPlane = Color(red: 154 / 255, green: 52 / 255, blue: 18 / 255)
    static let error = Color(red: 178 / 255, green: 58 / 255, blue: 58 / 255)
    static let sheetGrabber = Color(red: 199 / 255, green: 204 / 255, blue: 217 / 255)
    static let sheetButton = Color(red: 230 / 255, green: 232 / 255, blue: 245 / 255)
    /// The fill behind a callout block.
    static let calloutFill = Color(red: 231 / 255, green: 228 / 255, blue: 1)
    /// The outline of a tile.
    static let border = Color(red: 231 / 255, green: 227 / 255, blue: 246 / 255)
    static let selectedRow = Color(red: 237 / 255, green: 239 / 255, blue: 1)
    /// The scrim of the editor's frames.
    static let scrim = textPrimary.opacity(0.3)
}
