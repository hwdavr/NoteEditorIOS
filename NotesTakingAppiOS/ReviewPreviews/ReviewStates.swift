#if DEBUG
import SwiftUI

/// One screen's review states by name. A function returns it, so a preview can be traced to the screen it draws.
typealias ReviewStateTable = [String: @MainActor () -> AnyView]

/// The production screen of a UI_contract State ID that has a preview, or `nil`.
@MainActor func reviewState(_ id: String) -> AnyView? {
    [
        appTabsReviewState,
        editorBlocksReviewState,
        editorBookmarkReviewState,
        editorChecklistReviewState,
        editorCodeReviewState,
        editorFormulaReviewState,
        editorLinkReviewState,
        editorMermaidReviewState,
        editorReviewState,
        folderCollectionsReviewState,
        foldersTreeReviewState,
        homeFolderFilterReviewState,
        onboardingReviewState,
        searchReviewState,
        settingsThemeReviewState,
        sheetActionsReviewState
    ].lazy.compactMap { $0(id) }.first
}
#endif
