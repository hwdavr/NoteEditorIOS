#if DEBUG
import SwiftUI

private func sampleTabsReviewModel(_ tab: SampleTab) -> SampleTabsViewModel {
    let model = SampleTabsViewModel()
    model.selectTab(tab)
    return model
}

#Preview("sample-home-selected") {
    SampleTabsScreen(model: sampleTabsReviewModel(.home))
}

#Preview("sample-folders-selected") {
    SampleTabsScreen(model: sampleTabsReviewModel(.folders))
}

#Preview("sample-settings-selected") {
    SampleTabsScreen(model: sampleTabsReviewModel(.settings))
}
#endif
