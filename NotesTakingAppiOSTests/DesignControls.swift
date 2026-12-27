import CoreGraphics

/// How one identified control is compared with its design node: the whole box, only the centre where the touch target
/// is larger than the drawn glyph, only the vertical centre where the control is wider than the node marking its row,
/// or containment where the identifier sits on the text input inside the drawn box.
enum DesignCompare { case box, centre, row, inside }

/// The control with accessibility identifier `id` (the `index`th one) is the design node whose path ends with `node`.
struct DesignControl {
    let id: String
    let node: String
    var compare = DesignCompare.box
    var index = 0
    var nodeIndex = 0
}

private func box(_ id: String, _ node: String, _ index: Int = 0) -> DesignControl {
    DesignControl(id: id, node: node, index: index)
}

private func inside(_ id: String, _ node: String) -> DesignControl {
    DesignControl(id: id, node: node, compare: .inside)
}

private func row(_ id: String, _ node: String) -> DesignControl { DesignControl(id: id, node: node, compare: .row) }

private func centre(_ id: String, _ node: String, _ index: Int = 0, _ nodeIndex: Int = 0) -> DesignControl {
    DesignControl(id: id, node: node, compare: .centre, index: index, nodeIndex: nodeIndex)
}

private let languageRows = ["Plain Text", "Kotlin", "Swift", "Java"]

private let editorTop = [box("editor_back", "topBar/editor_back"), box("editor_more", "editor_more")]

/// The older editor frames draw the back glyph, not its 48 pt target.
private let editorGlyphTop =
    [centre("editor_back", "topBar/chevron-left"), box("editor_more", "topBar/rightTools")]

private let tabs = [
    box("sample_tab_home", "pill/Home"),
    box("sample_tab_folders", "pill/Folders"),
    box("sample_tab_settings", "pill/Settings")
]
private let homeTabs = [
    box("sample_tab_home", "pill/tab2Home"),
    box("sample_tab_folders", "pill/tab2Folders"),
    box("sample_tab_settings", "pill/tab2Set")
]
private let folders = tabs + [
    centre("folders_search_field", "searchRow/search"),
    box("folders_collection_all_notes", "collectionTiles/collection tile All Notes (CollectionTile)"),
    centre("folders_tree_add_root", "section_title My Notes (SectionTitle)/add folder button"),
    centre("folders_shared_add", "Add shared item")
]
private let searchRow = [centre("folders_search_field", "searchRow/searchField")]
private let sheetFieldButtons =
    [box("sheet_cancel", "Cancel button"), box("sheet_save", "Primary button")]
private let picker = [
    centre("link_picker_back", "link_picker_back"),
    centre("link_picker_search", "link_picker_search")
]
private let settings = [

    box("settings_sign_out", "Sign out action"),
    row("settings_theme", "general card (SettingsCard)/chevron Theme"),

    box("sample_tab_home", "pill/tab Home"),
    box("sample_tab_folders", "pill/tab Folders"),
    box("sample_tab_settings", "pill/tab Settings")
]

/// The identified controls of each screen, by State ID without its `-dark` suffix.
let screenControls: [String: [DesignControl]] = [
    "restoring": [],
    "onboarding-ready": [
        box("onboarding_create_account", "Onboarding Bottom Section/cta"),
        row("onboarding_log_in", "loginRow")
    ],
    "onboarding-pending": [],
    "onboarding-error": [box("onboarding_create_account", "Onboarding Bottom Section/cta")],
    "home-ready": homeTabs + [
        inside("home_search_field", "searchRow/search"),
        box("home_floating_add", "fabRow/fab")
    ],
    "home-search": homeTabs + [
        inside("home_search_field", "searchRow/searchField"),
        box("home_floating_add", "fabRow/fab")
    ],
    "home-loading": homeTabs + [inside("home_search_field", "searchRow/search")],
    "home-empty": homeTabs + [inside("home_search_field", "searchRow/search")],
    "home-error": homeTabs + [inside("home_search_field", "searchRow/search")],
    "folders-ready": folders,
    "folders-loading": folders,
    "folders-empty": folders,
    "folders-error": folders,
    "folders-search": tabs + searchRow,
    "collection-list": tabs + [
        centre("collection_back", "content/back"),
        box("collection_note_card", "content/note Hong Kong Itinerary"),
        box("collection_note_card", "content/note Packing List", 1)
    ],
    "settings-theme-row": settings,
    "settings-theme-choices": [box("theme_cancel", "theme_cancel")],
    "item-options": [
        box("item_action_favorite", "Actions/Add to favorites"),
        box("item_action_move", "Actions/Move to"),
        box("item_action_rename", "Actions/Rename"),
        box("item_action_archive", "Actions/Archive")
    ],
    "add-sheet": [
        box("folders_add_new_folder", "Actions/New folder"),
        box("folders_add_new_note", "Actions/New note")
    ],
    "add-name": [
        inside("folders_add_name_field", "Name field"),
        box("folders_add_cancel", "Cancel button"),
        box("folders_add_create", "Primary button")
    ],
    "folders-add-name-note": [
        inside("folders_add_name_field", "Name field"),
        box("folders_add_cancel", "Cancel button"),
        box("folders_add_create", "Primary button")
    ],
    "rename-dialog": sheetFieldButtons + [inside("sheet_rename_field", "Name field")],
    "description-dialog": sheetFieldButtons + [inside("sheet_description_field", "Name field")],
    "item-error-dialog": [box("item_action_failed_ok", "folders_action_failed_ok_button")],
    "move": [
        centre("move_back_button", "move_back_button"),
        box("move_confirm_button", "move_confirm_button"),
        centre("move_destination", "content/move_row My Notes")
    ],
    "editor-loading": editorTop,
    "editor-load-error": editorGlyphTop,
    "editor-conflict-draft": editorGlyphTop,
    "editor-conflict-latest": editorGlyphTop,
    "editor-conflict-draft-code": editorGlyphTop,
    "editor-code-copied": editorTop,
    "editor-code-readonly": editorTop,
    "editor-code-options-empty": [
        box("code_option_copy", "code_option_copy"),
        box("code_option_delete", "code_option_delete")
    ],
    "editor-code-options-readonly": [box("code_option_copy", "code_option_copy")],
    "editor-ready": editorGlyphTop,
    "editor-readonly": editorTop,
    "editor-unsupported": editorTop,
    "editor-format-row": editorTop,
    "editor-checklist": editorTop,
    "editor-formula": editorTop,
    "editor-blocks": editorTop,
    "editor-blocks-more": editorTop,
    "editor-draft-banner": editorTop + [box("editor_draft_banner", "editor_draft_banner")],
    "editor-save-error": [box("editor_retry", "editor_retry")],
    "editor-conflict": [
        box("editor_view_draft", "actions/View draft"),
        box("editor_view_latest", "actions/View latest")
    ],
    // The frame names no node for these buttons: both are checked at their accepted places.
    "editor-conflict-error": [centre("editor_latest_retry", ""), centre("editor_view_draft", "")],
    "editor-more-sheet": [
        box("editor_more_favorite", "Actions/Add to favorites"),
        box("editor_more_move", "Actions/Move to"),
        box("editor_more_rename", "Actions/Rename"),
        box("editor_more_archive", "Actions/Archive")
    ],
    "formula-sheet": [
        inside("formula_source", "formula_source"),
        box("formula_cancel", "formula_cancel"),
        box("formula_confirm", "formula_confirm")
    ],
    "editor-link-bar": editorTop + [
        box("editor_link_open", "editor_link_open"),
        box("editor_link_remove", "editor_link_remove")
    ],
    "editor-code-ready": editorTop,
    "editor-code-language": languageRows.enumerated().map {
        box("code_language_option", "code_language_list/language-\($0.element)", $0.offset)
    } + [box("code_language_cancel", "code_language_cancel")],
    "editor-code-options": [
        box("code_option_copy", "code_option_copy"),
        box("code_option_delete", "code_option_delete")
    ],
    "editor-blocks-panel-code": editorTop,
    "link-picker-results": picker + [
        centre("link_picker_note", "content/link_picker_note Hong Kong Itinerary", 0),
        centre("link_picker_note", "content/link_picker_note Quarterly roadmap", 1),
        centre("link_picker_note", "content/link_picker_note Release plan", 2)
    ],
    "link-picker-loading": picker + [centre("link_picker_loading", "link_picker_loading")],
    "link-picker-empty": picker,
    "link-picker-failed": picker + [box("link_picker_retry", "link_picker_retry")]
]
