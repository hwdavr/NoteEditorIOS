import SwiftUI
import UIKit

/// Semantic color tokens of `UX/design-system/visual-rules.md`. Each is a dynamic color with a light and a dark value,
/// so SwiftUI and UIKit follow the theme in effect where they draw, without being rebuilt.
enum ThemeColors {
    static let primary = token(0x6E7BFF, 0x9B8CFF)
    static let surface = token(0xFFFFFF, 0x1E1E1E)
    static let onPrimary = token(0xFFFFFF, 0x121212)
    static let background = token(0xF4F7FF, 0x121212)
    static let textPrimary = token(0x191627, 0xE1E1E1)
    static let textSecondary = token(0x686380, 0xB0B0B0)
    /// Neutral placeholder and card fills (`neutralFill`).
    static let neutralFill = token(0xE6EAF2, 0x2A2A2A)
    static let searchIcon = token(0x8E959B, 0xB0B0B0)
    /// Keywords and strings in highlighted code.
    static let iconGlobe = token(0x2563EB, 0x8AB4F8)
    static let iconPlane = token(0x9A3412, 0xF2A97E)
    static let iconStar = token(0xD99A00, 0xF2C14E)
    static let error = token(0xB23A3A, 0xCF6679)
    static let sheetGrabber = token(0xC7CCD9, 0x55555A)
    static let sheetButton = token(0xE6E8F5, 0x2E2E2E)
    static let accentPurple = token(0xE7E4FF, 0x2D2946)
    static let accentMint = token(0xDDF5EC, 0x1D3A2F)
    static let accentYellow = token(0xFFF1CC, 0x3D3420)
    static let selectedOutline = token(0x14906A, 0x4CC79B)
    static let avatar = token(0xE8C39D, 0x7A5A3D)
    /// The fill behind a callout block.
    static let calloutFill = accentPurple
    /// The outline of a tile.
    static let border = token(0xE7E3F6, 0x333333)
    static let selectedRow = token(0xEDEFFF, 0x2A2A2A)
    /// The renderer's own black on light, which only a light background shows; the text color on dark.
    static let formulaInk = token(0x000000, 0xE1E1E1)
    /// The scrim of the editor's frames: black in dark, at the light opacity.
    static let scrim = token(0x191627, 0x000000).opacity(0.3)

    private static func token(_ light: UInt32, _ dark: UInt32) -> Color {
        Color(uiColor: UIColor { $0.userInterfaceStyle == .dark ? rgb(dark) : rgb(light) })
    }

    private static func rgb(_ value: UInt32) -> UIColor {
        UIColor(
            red: CGFloat((value >> 16) & 0xFF) / 255,
            green: CGFloat((value >> 8) & 0xFF) / 255,
            blue: CGFloat(value & 0xFF) / 255,
            alpha: 1
        )
    }
}
