import Testing
@testable import NotesTakingAppiOS

struct SampleTabsViewModelTests {
    @Test func startsOnHome() {
        let model = SampleTabsViewModel()
        #expect(model.selectedTab == .home)
    }

    @Test func selectsEachDestination() {
        let model = SampleTabsViewModel()
        for tab in SampleTab.allCases {
            model.selectTab(tab)
            #expect(model.selectedTab == tab)
        }
    }

    @Test func reselectingHomeRetainsSelection() {
        let model = SampleTabsViewModel()
        model.selectTab(.home)
        #expect(model.selectedTab == .home)
    }
}
