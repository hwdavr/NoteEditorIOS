import CoreGraphics

/// Where the app differs from an approved frame and the user accepted the app's position (approved by hwdavr,
/// 2026-12-27). Keyed by State ID, then by control and measure; the value in pt replaces the frame's. Every other measure
/// of these states is still compared with the frame.
let acceptedDifferences: [String: [String: CGFloat]] = [
    "collection-list-dark": [
        "collection_back[0] centre x": 37
    ],
    "editor-code-language-dark": [
        "code_language_option[0] left": 0,
        "code_language_option[0] top": 197,
        "code_language_option[0] width": 390,
        "code_language_option[1] left": 0,
        "code_language_option[1] top": 253,
        "code_language_option[1] width": 390,
        "code_language_option[2] left": 0,
        "code_language_option[2] top": 309,
        "code_language_option[2] width": 390,
        "code_language_option[3] left": 0,
        "code_language_option[3] top": 365,
        "code_language_option[3] width": 390
    ],
    "editor-conflict-dark": [
        "editor_view_draft[0] top": 448.33,
        "editor_view_latest[0] top": 448.33
    ],
    "editor-draft-banner-dark": [
        "editor_draft_banner[0] left": 0,
        "editor_draft_banner[0] top": 119,
        "editor_draft_banner[0] width": 390,
        "editor_draft_banner[0] height": 72
    ],
    "editor-save-error-dark": [
        "editor_retry[0] left": 141,
        "editor_retry[0] top": 444
    ],
    "folders-empty-dark": [
        "folders_search_field[0] centre x": 179
    ],
    "folders-error-dark": [
        "folders_search_field[0] centre x": 179,
        "folders_tree_add_root[0] centre y": 353.67
    ],
    "folders-loading-dark": [
        "folders_search_field[0] centre x": 179
    ],
    "folders-ready-dark": [
        "folders_search_field[0] centre x": 179
    ],
    "home-ready-dark": [
        "home_floating_add[0] top": 687
    ],
    "home-search-dark": [
        "home_floating_add[0] top": 687
    ],
    "item-error-dialog-dark": [
        "item_action_failed_ok[0] left": 267.67,
        "item_action_failed_ok[0] top": 445,
        "item_action_failed_ok[0] width": 68.33
    ],
    "link-picker-empty-dark": [
        "link_picker_back[0] centre x": 28,
        "link_picker_back[0] centre y": 94,
        "link_picker_search[0] centre x": 207
    ],
    "link-picker-failed-dark": [
        "link_picker_back[0] centre x": 28,
        "link_picker_back[0] centre y": 94,
        "link_picker_search[0] centre x": 207
    ],
    "link-picker-loading-dark": [
        "link_picker_back[0] centre x": 28,
        "link_picker_back[0] centre y": 94,
        "link_picker_search[0] centre x": 207
    ],
    "link-picker-results-dark": [
        "link_picker_back[0] centre x": 28,
        "link_picker_back[0] centre y": 94,
        "link_picker_search[0] centre x": 207,
        "link_picker_note[0] centre y": 226.17,
        "link_picker_note[1] centre y": 318.5,
        "link_picker_note[2] centre y": 410.83
    ],
    "move-dark": [
        "move_back_button[0] centre x": 34,
        "move_back_button[0] centre y": 94
    ],
    "settings-theme-row": [
        "settings_theme[0] centre y": 659.67
    ],
    "settings-theme-row-dark": [
        "settings_theme[0] centre y": 659.67
    ],
    "editor-conflict-error-dark": [
        "editor_latest_retry[0] centre x": 269.5,
        "editor_latest_retry[0] centre y": 479,
        "editor_view_draft[0] centre x": 120.5,
        "editor_view_draft[0] centre y": 479
    ]
]

/// A known gap the user accepted (2026-12-27): the frame draws an add button beside the Shared heading that iOS does
/// not have. On Android it is drawn and does nothing.
let acceptedMissingControls: [String: Set<String>] = [
    "folders-empty-dark": ["folders_shared_add[0]"],
    "folders-error-dark": ["folders_shared_add[0]"],
    "folders-loading-dark": ["folders_shared_add[0]"],
    "folders-ready-dark": ["folders_shared_add[0]"]
]
