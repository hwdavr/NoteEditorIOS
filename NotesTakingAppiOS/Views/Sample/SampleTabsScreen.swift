import SwiftUI

struct SampleTabsScreen: View {
    @State private var model: SampleTabsViewModel

    init(model: SampleTabsViewModel = SampleTabsViewModel()) {
        _model = State(initialValue: model)
    }

    var body: some View {
        VStack(spacing: 0) {
            ZStack(alignment: .bottomTrailing) {
                Group {
                switch model.selectedTab {
                case .home: HomeScreen()
                case .folders: FoldersScreen()
                case .settings: SettingsScreen()
                }
                }.frame(maxWidth: .infinity, maxHeight: .infinity)
                if model.selectedTab == .home {
                    Image(systemName: "plus")
                        .font(.title2)
                        .foregroundStyle(.white)
                        .frame(width: 56, height: 56)
                        .background(SampleColors.primary, in: RoundedRectangle(cornerRadius: 18))
                        .padding(16)
                        .accessibilityHidden(true)
                }
            }
            HStack(spacing: 5) {
                tab(.home, title: "sample_home", symbol: "house", identifier: "sample_tab_home")
                tab(.folders, title: "sample_folders", symbol: "folder", identifier: "sample_tab_folders")
                tab(.settings, title: "sample_settings", symbol: "gearshape", identifier: "sample_tab_settings")
            }
            .padding(5)
            .background(.white, in: Capsule())
            .padding(.horizontal, 16)
            .padding(.bottom, 18)
        }
        .foregroundStyle(SampleColors.text)
        .background(SampleColors.background.ignoresSafeArea())
        .ignoresSafeArea(.container, edges: .bottom)
    }

    private func tab(_ value: SampleTab, title: LocalizedStringKey, symbol: String, identifier: String) -> some View {
        let active = model.selectedTab == value
        return Button { model.selectTab(value) } label: {
            VStack(spacing: 2) { Image(systemName: symbol); Text(title).font(.caption) }
                .frame(maxWidth: .infinity, minHeight: model.selectedTab == .folders ? 50 : 54)
                .foregroundStyle(active ? .white : SampleColors.secondary)
                .background(active ? SampleColors.primary : SampleColors.background, in: Capsule())
        }
        .accessibilityIdentifier(identifier)
        .accessibilityAddTraits(active ? .isSelected : [])
    }
}
