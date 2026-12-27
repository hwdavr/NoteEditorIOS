#if DEBUG
import SwiftUI

// The previews of the note editor states that EditorReviewPreviews draws.

#Preview("editor-loading") { editorReviewState("editor-loading") }
#Preview("editor-loading-dark") { editorReviewState("editor-loading").preferredColorScheme(.dark) }
#Preview("editor-ready") { editorReviewState("editor-ready") }
#Preview("editor-new") { editorReviewState("editor-new") }
#Preview("editor-load-error") { editorReviewState("editor-load-error") }
#Preview("editor-load-error-dark") { editorReviewState("editor-load-error").preferredColorScheme(.dark) }
#Preview("editor-save-error") { editorReviewState("editor-save-error") }
#Preview("editor-save-error-dark") { editorReviewState("editor-save-error").preferredColorScheme(.dark) }
#Preview("editor-readonly") { editorReviewState("editor-readonly") }
#Preview("editor-readonly-dark") { editorReviewState("editor-readonly").preferredColorScheme(.dark) }
#Preview("editor-unsupported") { editorReviewState("editor-unsupported") }
#Preview("editor-unsupported-dark") { editorReviewState("editor-unsupported").preferredColorScheme(.dark) }
#Preview("editor-conflict") { editorReviewState("editor-conflict") }
#Preview("editor-conflict-dark") { editorReviewState("editor-conflict").preferredColorScheme(.dark) }
#Preview("editor-conflict-draft") { editorReviewState("editor-conflict-draft") }
#Preview("editor-conflict-draft-dark") { editorReviewState("editor-conflict-draft").preferredColorScheme(.dark) }
#Preview("editor-conflict-latest") { editorReviewState("editor-conflict-latest") }
#Preview("editor-conflict-latest-dark") { editorReviewState("editor-conflict-latest").preferredColorScheme(.dark) }
#Preview("editor-conflict-error") { editorReviewState("editor-conflict-error") }
#Preview("editor-conflict-error-dark") { editorReviewState("editor-conflict-error").preferredColorScheme(.dark) }
#Preview("editor-more-sheet") { editorReviewState("editor-more-sheet") }
#Preview("editor-more-sheet-dark") { editorReviewState("editor-more-sheet").preferredColorScheme(.dark) }
#Preview("editor-more-favorite") { editorReviewState("editor-more-favorite") }
#Preview("editor-more-guarded") { editorReviewState("editor-more-guarded") }
#Preview("editor-more-favorite-pending") { editorReviewState("editor-more-favorite-pending") }
#Preview("editor-more-archive-pending") { editorReviewState("editor-more-archive-pending") }
#Preview("editor-more-favorite-error") { editorReviewState("editor-more-favorite-error") }
#Preview("editor-more-archive-error") { editorReviewState("editor-more-archive-error") }
#Preview("editor-rename") { editorReviewState("editor-rename") }
#Preview("editor-rename-changed") { editorReviewState("editor-rename-changed") }
#Preview("editor-rename-pending") { editorReviewState("editor-rename-pending") }
#Preview("editor-rename-error") { editorReviewState("editor-rename-error") }
#Preview("editor-move-ready") { editorReviewState("editor-move-ready") }
#Preview("editor-move-loading") { editorReviewState("editor-move-loading") }
#Preview("editor-move-empty") { editorReviewState("editor-move-empty") }
#Preview("editor-move-pending") { editorReviewState("editor-move-pending") }
#Preview("editor-move-error") { editorReviewState("editor-move-error") }
#Preview("editor-draft-write-error") { editorReviewState("editor-draft-write-error") }
#Preview("editor-pending-sync") { editorReviewState("editor-pending-sync") }
#Preview("editor-new-pending-sync") { editorReviewState("editor-new-pending-sync") }
#Preview("editor-skeleton-shimmer") { editorReviewState("editor-skeleton-shimmer") }
#Preview("editor-skeleton-static") { editorReviewState("editor-skeleton-static") }
#Preview("editor-status-saving") { editorReviewState("editor-status-saving") }
#Preview("editor-status-pending") { editorReviewState("editor-status-pending") }
#Preview("editor-status-none") { editorReviewState("editor-status-none") }
#Preview("editor-status-truncated") { editorReviewState("editor-status-truncated") }
#Preview("editor-new-status-pending") { editorReviewState("editor-new-status-pending") }
#Preview("editor-status-readonly") { editorReviewState("editor-status-readonly") }
#Preview("editor-status-unsupported") { editorReviewState("editor-status-unsupported") }
#Preview("editor-draft-banner") { editorReviewState("editor-draft-banner") }
#Preview("editor-draft-banner-dark") { editorReviewState("editor-draft-banner").preferredColorScheme(.dark) }
#Preview("editor-toolbar-format") { editorReviewState("editor-toolbar-format") }
#Preview("editor-format-row-cursor") { editorReviewState("editor-format-row-cursor") }
#Preview("editor-format-row-dark") { editorReviewState("editor-format-row-cursor").preferredColorScheme(.dark) }
#Preview("editor-format-row-bold-cursor") { editorReviewState("editor-format-row-bold-cursor") }
#Preview("editor-format-row-selection") { editorReviewState("editor-format-row-selection") }
#Preview("editor-format-row-disabled") { editorReviewState("editor-format-row-disabled") }
#Preview("editor-formatted-body") { editorReviewState("editor-formatted-body") }
#Preview("editor-conflict-draft-formatted") { editorReviewState("editor-conflict-draft-formatted") }
#Preview("editor-history-undo") { editorReviewState("editor-history-undo") }
#Preview("editor-history-undo-redo") { editorReviewState("editor-history-undo-redo") }
#endif
