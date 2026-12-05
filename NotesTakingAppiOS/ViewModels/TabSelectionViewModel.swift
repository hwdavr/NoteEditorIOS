import Observation

enum AppTab: CaseIterable {
    case home
    case folders
    case settings
}

@Observable
final class TabSelectionViewModel {
    private(set) var selectedTab: AppTab = .home

    func selectTab(_ tab: AppTab) {
        selectedTab = tab
    }
}
