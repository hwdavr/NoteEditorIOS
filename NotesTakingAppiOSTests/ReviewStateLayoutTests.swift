import Testing

/// Structural checks, in process, of the states added or recoloured by the code-block feature, each against its frame.
@MainActor @Suite(.serialized)
struct ReviewStateLayoutTests {
    // state:editor-code-ready
    @Test func editorCodeReady() async throws {
        try await expectStateMatchesDesign("editor-code-ready")
    }

    // state:editor-code-copied
    @Test func editorCodeCopied() async throws {
        try await expectStateMatchesDesign("editor-code-copied")
    }

    // state:editor-code-readonly
    @Test func editorCodeReadonly() async throws {
        try await expectStateMatchesDesign("editor-code-readonly")
    }

    // state:editor-conflict-draft-code
    @Test func editorConflictDraftCode() async throws {
        try await expectStateMatchesDesign("editor-conflict-draft-code", "code_more")
    }

    // state:editor-blocks-panel-code
    @Test func editorBlocksPanelCode() async throws {
        try await expectStateMatchesDesign("editor-blocks-panel-code")
    }

    // state:editor-code-options
    @Test func editorCodeOptions() async throws {
        try await expectStateMatchesDesign("editor-code-options")
    }

    // state:editor-code-options-readonly
    @Test func editorCodeOptionsReadonly() async throws {
        try await expectStateMatchesDesign("editor-code-options-readonly")
    }

    // state:editor-code-options-empty
    @Test func editorCodeOptionsEmpty() async throws {
        try await expectStateMatchesDesign("editor-code-options-empty")
    }

    // state:editor-code-ready-dark
    @Test func editorCodeReadyDark() async throws {
        try await expectStateMatchesDesign("editor-code-ready-dark")
    }

    // state:settings-theme-row
    @Test func settingsThemeRow() async throws {
        try await expectStateMatchesDesign("settings-theme-row", "settings_theme")
    }

    // state:settings-theme-choices
    @Test func settingsThemeChoices() async throws {
        try await expectStateMatchesDesign("settings-theme-choices", "theme_sheet", "theme_option", "theme_cancel")
    }

    // state:restoring-dark
    @Test func restoringDark() async throws {
        try await expectStateMatchesDesign("restoring-dark")
    }

    // state:onboarding-ready-dark
    @Test func onboardingReadyDark() async throws {
        try await expectStateMatchesDesign("onboarding-ready-dark")
    }

    // state:onboarding-pending-dark
    @Test func onboardingPendingDark() async throws {
        try await expectStateMatchesDesign("onboarding-pending-dark")
    }

    // state:onboarding-error-dark
    @Test func onboardingErrorDark() async throws {
        try await expectStateMatchesDesign("onboarding-error-dark")
    }

    // state:home-ready-dark
    @Test func homeReadyDark() async throws {
        try await expectStateMatchesDesign("home-ready-dark", "home_search_field")
    }

    // state:home-search-dark
    @Test func homeSearchDark() async throws {
        try await expectStateMatchesDesign("home-search-dark", "home_search_field")
    }

    // state:home-loading-dark
    @Test func homeLoadingDark() async throws {
        try await expectStateMatchesDesign("home-loading-dark")
    }

    // state:home-empty-dark
    @Test func homeEmptyDark() async throws {
        try await expectStateMatchesDesign("home-empty-dark")
    }

    // state:home-error-dark
    @Test func homeErrorDark() async throws {
        try await expectStateMatchesDesign("home-error-dark")
    }

    // state:folders-ready-dark
    @Test func foldersReadyDark() async throws {
        try await expectStateMatchesDesign("folders-ready-dark")
    }

    // state:folders-loading-dark
    @Test func foldersLoadingDark() async throws {
        try await expectStateMatchesDesign("folders-loading-dark")
    }

    // state:folders-empty-dark
    @Test func foldersEmptyDark() async throws {
        try await expectStateMatchesDesign("folders-empty-dark")
    }

    // state:folders-error-dark
    @Test func foldersErrorDark() async throws {
        try await expectStateMatchesDesign("folders-error-dark")
    }

    // state:folders-search-dark
    @Test func foldersSearchDark() async throws {
        try await expectStateMatchesDesign("folders-search-dark")
    }

    // state:collection-list-dark
    @Test func collectionListDark() async throws {
        try await expectStateMatchesDesign("collection-list-dark")
    }

    // state:item-options-dark
    @Test func itemOptionsDark() async throws {
        try await expectStateMatchesDesign("item-options-dark")
    }

    // state:add-sheet-dark
    @Test func addSheetDark() async throws {
        try await expectStateMatchesDesign("add-sheet-dark")
    }

    // state:add-name-dark
    @Test func addNameDark() async throws {
        try await expectStateMatchesDesign("add-name-dark", "folders_add_name_field")
    }

    // state:rename-dialog-dark
    @Test func renameDialogDark() async throws {
        try await expectStateMatchesDesign("rename-dialog-dark", "sheet_rename_field")
    }

    // state:description-dialog-dark
    @Test func descriptionDialogDark() async throws {
        try await expectStateMatchesDesign("description-dialog-dark", "sheet_description_field")
    }

    // state:item-error-dialog-dark
    @Test func itemErrorDialogDark() async throws {
        try await expectStateMatchesDesign("item-error-dialog-dark")
    }

    // state:move-dark
    @Test func moveDark() async throws {
        try await expectStateMatchesDesign("move-dark")
    }

    // state:editor-loading-dark
    @Test func editorLoadingDark() async throws {
        try await expectStateMatchesDesign("editor-loading-dark")
    }

    // state:editor-load-error-dark
    @Test func editorLoadErrorDark() async throws {
        try await expectStateMatchesDesign("editor-load-error-dark")
    }

    // state:editor-blocks-dark
    @Test func editorBlocksDark() async throws {
        try await expectStateMatchesDesign("editor-blocks-dark")
    }

    // state:editor-readonly-dark
    @Test func editorReadonlyDark() async throws {
        try await expectStateMatchesDesign("editor-readonly-dark")
    }

    // state:editor-unsupported-dark
    @Test func editorUnsupportedDark() async throws {
        try await expectStateMatchesDesign("editor-unsupported-dark")
    }

    // state:editor-draft-banner-dark
    @Test func editorDraftBannerDark() async throws {
        try await expectStateMatchesDesign("editor-draft-banner-dark")
    }

    // state:editor-save-error-dark
    @Test func editorSaveErrorDark() async throws {
        try await expectStateMatchesDesign("editor-save-error-dark")
    }

    // state:editor-conflict-dark
    @Test func editorConflictDark() async throws {
        try await expectStateMatchesDesign("editor-conflict-dark")
    }

    // state:editor-conflict-draft-dark
    @Test func editorConflictDraftDark() async throws {
        try await expectStateMatchesDesign("editor-conflict-draft-dark")
    }

    // state:editor-conflict-latest-dark
    @Test func editorConflictLatestDark() async throws {
        try await expectStateMatchesDesign("editor-conflict-latest-dark")
    }

    // state:editor-conflict-error-dark
    @Test func editorConflictErrorDark() async throws {
        try await expectStateMatchesDesign("editor-conflict-error-dark")
    }

    // state:editor-format-row-dark
    @Test func editorFormatRowDark() async throws {
        try await expectStateMatchesDesign("editor-format-row-dark")
    }

    // state:editor-more-sheet-dark
    @Test func editorMoreSheetDark() async throws {
        try await expectStateMatchesDesign("editor-more-sheet-dark")
    }

    // state:formula-sheet-dark
    @Test func formulaSheetDark() async throws {
        try await expectStateMatchesDesign("formula-sheet-dark")
    }

    // state:editor-checklist-dark
    @Test func editorChecklistDark() async throws {
        try await expectStateMatchesDesign("editor-checklist-dark")
    }

    // state:editor-formula-dark
    @Test func editorFormulaDark() async throws {
        try await expectStateMatchesDesign("editor-formula-dark")
    }

    // state:editor-blocks-more-dark
    @Test func editorBlocksMoreDark() async throws {
        try await expectStateMatchesDesign("editor-blocks-more-dark")
    }

    // state:editor-code-language-dark
    @Test func editorCodeLanguageDark() async throws {
        try await expectStateMatchesDesign("editor-code-language-dark")
    }

    // state:editor-code-options-dark
    @Test func editorCodeOptionsDark() async throws {
        try await expectStateMatchesDesign("editor-code-options-dark", "code_options_sheet")
    }

    // state:editor-blocks-panel-code-dark
    @Test func editorBlocksPanelCodeDark() async throws {
        try await expectStateMatchesDesign("editor-blocks-panel-code-dark")
    }

    // state:editor-conflict-draft-code-dark
    @Test func editorConflictDraftCodeDark() async throws {
        try await expectStateMatchesDesign("editor-conflict-draft-code-dark")
    }

    // state:link-picker-results-dark
    @Test func linkPickerResultsDark() async throws {
        try await expectStateMatchesDesign("link-picker-results-dark", "link_picker_search")
    }

    // state:link-picker-loading-dark
    @Test func linkPickerLoadingDark() async throws {
        try await expectStateMatchesDesign("link-picker-loading-dark")
    }

    // state:link-picker-empty-dark
    @Test func linkPickerEmptyDark() async throws {
        try await expectStateMatchesDesign("link-picker-empty-dark")
    }

    // state:link-picker-failed-dark
    @Test func linkPickerFailedDark() async throws {
        try await expectStateMatchesDesign("link-picker-failed-dark")
    }

    // state:folders-add-name-note
    @Test func foldersAddNameNote() async throws {
        try await expectStateMatchesDesign("folders-add-name-note")
    }

    // state:settings-theme-row-dark
    @Test func settingsThemeRowDark() async throws {
        try await expectStateMatchesDesign("settings-theme-row-dark", "settings_theme")
    }

    // state:settings-theme-choices-dark
    @Test func settingsThemeChoicesDark() async throws {
        try await expectStateMatchesDesign("settings-theme-choices-dark", "settings_theme")
    }
}
