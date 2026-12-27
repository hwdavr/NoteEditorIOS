import SwiftUI

/// Light, Dark and System, the current one marked. A row applies at once; leaving changes nothing.
struct ThemeSheetOverlay: View {
    let model: ThemeViewModel

    var body: some View {
        // The approved frame's height: heading, three rows and Cancel above the home-indicator band.
        BottomSheetOverlay(height: 323, scrim: ThemeColors.scrim, onDismiss: model.dismissChoices,
                           content: { sheet })
    }

    private var sheet: some View {
        SheetChoiceList(
            content: .init(
                identifiers: .init(sheet: "theme_sheet", option: "theme_option", cancel: "theme_cancel"),
                title: "settings_theme_row_label", entries: ThemeChoice.allCases, chosen: model.choice,
                name: \.title, headingHeight: 46, topPadding: 15
            ),
            onChoose: model.choose,
            onDismiss: model.dismissChoices
        )
    }
}

extension ThemeChoice {
    var title: String {
        switch self {
        case .light: String(localized: "settings_theme_light")
        case .dark: String(localized: "settings_theme_dark")
        case .system: String(localized: "settings_theme_system")
        }
    }
}
