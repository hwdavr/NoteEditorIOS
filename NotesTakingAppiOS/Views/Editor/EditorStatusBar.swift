import SwiftUI

/// The draft or access status between Back and More. The slot keeps its size when empty, so nothing moves when a
/// status appears. Plain text with an icon, not a control.
struct EditorStatusSlot: View {
    let status: EditorStatus
    @ScaledMetric(relativeTo: .footnote) private var textSize: CGFloat = 13

    var body: some View {
        ZStack(alignment: .leading) {
            Color.clear
            if let icon {
                HStack(spacing: 6) {
                    Image(systemName: icon).font(.system(size: 14, weight: .medium))
                        .frame(width: 16, height: 16).accessibilityHidden(true)
                    Text(text).font(.system(size: textSize, weight: .medium))
                        .lineLimit(1).truncationMode(.tail)
                }
                .foregroundStyle(ThemeColors.textSecondary)
                .padding(.leading, 4).padding(.trailing, 8)
                // Plain text named by its full wording, not a control.
                .accessibilityRepresentation { Text(spoken).accessibilityIdentifier("editor_sync_status") }
            }
        }
        .frame(maxWidth: .infinity, minHeight: 48, maxHeight: 48)
    }

    private var icon: String? {
        switch status {
        case .none: nil
        case .saving: "arrow.triangle.2.circlepath"
        case .pendingSync: "clock"
        case .readOnly: "lock"
        case .editingUnavailable: "circle.slash"
        }
    }

    private var text: LocalizedStringKey {
        switch status {
        case .none, .saving: "editor_status_saving"
        case .pendingSync: "editor_status_pending"
        case .readOnly: "editor_read_only"
        case .editingUnavailable: "editor_status_unsupported"
        }
    }

    /// The full wording a screen reader speaks.
    private var spoken: LocalizedStringKey {
        switch status {
        case .pendingSync: "editor_status_pending_accessibility"
        case .editingUnavailable: "editor_unsupported_label"
        default: text
        }
    }
}

/// "Draft not saved locally" with Retry, fixed below the top bar. It takes no focus from the field being edited.
struct EditorDraftBanner: View {
    let retry: () -> Void

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: "exclamationmark.circle").font(.system(size: 20))
                .foregroundStyle(ThemeColors.error).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text("editor_draft_banner_title").font(.system(size: 14, weight: .semibold))
                Text("editor_draft_error_message").font(.system(size: 12)).foregroundStyle(ThemeColors.textSecondary)
            }
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityElement(children: .combine)
            EditorButton(label: "editor_retry_label", identifier: "editor_retry", primary: true, action: retry)
                .frame(width: 72)
        }
        .padding(.leading, 12).padding(.trailing, 6)
        .frame(minHeight: 60)
        .background(ThemeColors.background, in: RoundedRectangle(cornerRadius: 12))
        .padding(.vertical, 6).padding(.horizontal, 16)
        .frame(maxWidth: .infinity)
        .background(ThemeColors.surface)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("editor_draft_banner")
    }
}
