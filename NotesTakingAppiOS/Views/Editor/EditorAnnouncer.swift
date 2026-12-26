import UIKit

/// Posts spoken messages for screen readers; the one place that touches the accessibility API.
enum EditorAnnouncer {
    enum Priority { case polite, high }

    /// A polite message queues behind the current speech; a high-priority one interrupts it.
    static func post(_ text: String, priority: Priority) {
        let level: UIAccessibilityPriority = priority == .high ? .high : .default
        let message = NSAttributedString(
            string: text, attributes: [.accessibilitySpeechAnnouncementPriority: level]
        )
        UIAccessibility.post(notification: .announcement, argument: message)
    }

    /// The full wording of a one-off announcement.
    static func announce(_ announcement: EditorAnnouncement) {
        switch announcement {
        case .status(.pendingSync): post(String(localized: "editor_status_pending_accessibility"), priority: .polite)
        case .status(.readOnly): post(String(localized: "editor_read_only"), priority: .polite)
        case .status(.editingUnavailable): post(String(localized: "editor_unsupported_label"), priority: .polite)
        case .status: break
        case .codeCopied: post(String(localized: "editor_code_copied"), priority: .polite)
        case .draftBanner: post(String(localized: "editor_draft_banner_title"), priority: .high)
        }
    }
}
