import Testing
@testable import NotesTakingAppiOS

struct TabSelectionViewModelTests {
    @Test func startsOnHome() {
        let model = TabSelectionViewModel()
        #expect(model.selectedTab == .home)
    }

    @Test func selectsEachDestination() {
        let model = TabSelectionViewModel()
        for tab in AppTab.allCases {
            model.selectTab(tab)
            #expect(model.selectedTab == tab)
        }
    }

    @Test func reselectingHomeRetainsSelection() {
        let model = TabSelectionViewModel()
        model.selectTab(.home)
        #expect(model.selectedTab == .home)
    }
}
