import Observation

enum SampleTab: CaseIterable {
    case home
    case folders
    case settings
}

@Observable
final class SampleTabsViewModel {
    private(set) var selectedTab: SampleTab = .home

    func selectTab(_ tab: SampleTab) {
        selectedTab = tab
    }
}
