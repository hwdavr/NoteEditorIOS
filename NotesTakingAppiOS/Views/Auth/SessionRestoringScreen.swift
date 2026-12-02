import SwiftUI

/// Launch state while the stored session is resolved.
struct SessionRestoringScreen: View {
    var body: some View {
        VStack(spacing: 12) {
            ProgressView()
                .controlSize(.large)
                .tint(ThemeColors.primary)
                .accessibilityIdentifier("session_restore_progress")
            Text("session_restore_status_label")
                .font(.system(size: 14))
                .foregroundStyle(ThemeColors.textSecondary)
        }
        .accessibilityElement(children: .contain)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(ThemeColors.background.ignoresSafeArea())
    }
}
