import SwiftUI

/// Launch state while the stored session is resolved. Design frame: the 24 pt indicator starts at the screen's
/// vertical centre plus 2 pt (top 424 of 844) with its status text 12 pt below.
struct SessionRestoringScreen: View {
    private let groupHeight: CGFloat = 58
    private let topBelowCentre: CGFloat = 2

    var body: some View {
        VStack(spacing: 12) {
            StatusProgressView(diameter: 24, identifier: "session_restore_progress")
            Text("session_restore_status_label")
                .font(.system(size: 14))
                .foregroundStyle(ThemeColors.textSecondary)
        }
        .frame(height: groupHeight, alignment: .top)
        .offset(y: groupHeight / 2 + topBelowCentre)
        .accessibilityElement(children: .contain)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(ThemeColors.background)
        .ignoresSafeArea()
    }
}
