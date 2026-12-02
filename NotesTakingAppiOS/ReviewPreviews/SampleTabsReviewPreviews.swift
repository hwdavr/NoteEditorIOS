#if DEBUG
import SwiftUI

private func sampleTabsReviewModel(_ tab: SampleTab) -> SampleTabsViewModel {
    let model = SampleTabsViewModel()
    model.selectTab(tab)
    return model
}

private let reviewAccount = AccountDisplayModel(name: "Alex Morgan", email: "alex.morgan@example.com")

#Preview("sample-home-selected") {
    SampleTabsScreen(model: sampleTabsReviewModel(.home), account: reviewAccount, signOutStatus: .idle, onSignOut: {})
}

#Preview("sample-folders-selected") {
    SampleTabsScreen(model: sampleTabsReviewModel(.folders), account: reviewAccount, signOutStatus: .idle, onSignOut: {})
}

#Preview("sample-settings-selected") {
    SampleTabsScreen(model: sampleTabsReviewModel(.settings), account: reviewAccount, signOutStatus: .idle, onSignOut: {})
}
#endif
