import SwiftUI
import Testing
import UIKit
@testable import NotesTakingAppiOS

/// The light and dark values of the color tokens, resolved as UIKit resolves them where it draws.
@MainActor
struct ThemeColorsTests {
    private let themes: [UIUserInterfaceStyle] = [.light, .dark]

    private func channels(_ color: Color, in style: UIUserInterfaceStyle) -> [CGFloat] {
        let resolved = UIColor(color).resolvedColor(with: UITraitCollection(userInterfaceStyle: style))
        var red: CGFloat = 0, green: CGFloat = 0, blue: CGFloat = 0, alpha: CGFloat = 0
        resolved.getRed(&red, green: &green, blue: &blue, alpha: &alpha)
        return [red, green, blue]
    }

    private func luminance(_ color: Color, _ style: UIUserInterfaceStyle) -> CGFloat {
        let linear = channels(color, in: style).map { $0 <= 0.04045 ? $0 / 12.92 : pow(($0 + 0.055) / 1.055, 2.4) }
        return 0.2126 * linear[0] + 0.7152 * linear[1] + 0.0722 * linear[2]
    }

    private func hex(_ color: Color, _ style: UIUserInterfaceStyle) -> String {
        channels(color, in: style).map { String(format: "%02X", Int(($0 * 255).rounded())) }.joined()
    }

    private func expectContrast(_ least: CGFloat, _ content: [Color], on fills: [Color],
                                in style: UIUserInterfaceStyle) {
        for color in content {
            for fill in fills {
                let pair = [luminance(color, style), luminance(fill, style)].sorted()
                let ratio = (pair[1] + 0.05) / (pair[0] + 0.05)
                #expect(ratio >= least, "\(hex(color, style)) on \(hex(fill, style)) is \(ratio), needs \(least)")
            }
        }
    }

    /// app-navigation-and-settings#AC-011
    @Test func textAndControlsMeetTheDesignSystemContrastInBothThemes() {
        typealias Token = ThemeColors
        for style in themes {
            let fills = [Token.background, Token.surface, Token.accentPurple, Token.accentMint, Token.accentYellow]
            expectContrast(4.5, [Token.textPrimary, Token.textSecondary], on: fills, in: style)
            expectContrast(4.5, [Token.textPrimary], on: [Token.neutralFill, Token.sheetButton], in: style)
            expectContrast(4.5, [Token.error], on: [Token.background], in: style)
            // Bold or large labels and icons over the brand fill.
            expectContrast(3, [Token.onPrimary], on: [Token.primary], in: style)
        }
        let every = [Token.background, Token.surface, Token.neutralFill, Token.sheetButton, Token.accentPurple,
                     Token.accentMint, Token.accentYellow]
        expectContrast(4.4, [Token.selectedOutline, Token.iconStar, Token.primary], on: every, in: .dark)
        expectContrast(4.5, [Token.error], on: [Token.background, Token.surface], in: .dark)
        expectContrast(3, [Token.error], on: [Token.sheetButton], in: .dark)
        expectContrast(4.5, [Token.formulaInk], on: [Token.background], in: .dark)
    }

    /// code-blocks#AC-057
    @Test func everyCodeColorStandsOutOnTheCard() {
        typealias Token = ThemeColors
        for style in themes {
            let code = [Token.textPrimary, Token.textSecondary, Token.iconGlobe, Token.iconPlane]
            expectContrast(4.5, code, on: [Token.background], in: style)
        }
    }

    /// app-navigation-and-settings#AC-009
    @Test func theLightValuesAreTheOnesTheScreensHadBefore() {
        #expect(hex(ThemeColors.background, .light) == "F4F7FF")
        #expect(hex(ThemeColors.surface, .light) == "FFFFFF")
        #expect(hex(ThemeColors.primary, .light) == "6E7BFF")
        #expect(hex(ThemeColors.textPrimary, .light) == "191627")
        #expect(hex(ThemeColors.textSecondary, .light) == "686380")
        #expect(hex(ThemeColors.neutralFill, .light) == "E6EAF2")
    }

    /// app-navigation-and-settings#AC-014
    @Test func theLaunchScreenFollowsTheTheme() throws {
        let launch = try #require(Bundle.main.object(forInfoDictionaryKey: "UILaunchScreen") as? [String: Any])
        let name = try #require(launch["UIColorName"] as? String)
        let color = try #require(UIColor(named: name, in: .main, compatibleWith: nil))
        #expect(hex(Color(uiColor: color), .dark) == hex(ThemeColors.background, .dark))
        #expect(hex(Color(uiColor: color), .light) == "FFFFFF")
    }
}
