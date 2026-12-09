import SwiftUI

struct MainTabsScreen: View {
    @State private var model: TabSelectionViewModel
    let homeModel: HomeViewModel
    /// `nil` only in review previews that do not show the Folders collections.
    let foldersModel: FoldersViewModel?
    /// False only in the review preview of the idle Home state.
    let loadsHomeOnAppear: Bool
    let account: AccountDisplayModel
    let signOutStatus: SignOutStatus
    let onSignOut: () -> Void

    init(
        model: TabSelectionViewModel = TabSelectionViewModel(),
        homeModel: HomeViewModel,
        foldersModel: FoldersViewModel? = nil,
        loadsHomeOnAppear: Bool = true,
        account: AccountDisplayModel,
        signOutStatus: SignOutStatus,
        onSignOut: @escaping () -> Void
    ) {
        _model = State(initialValue: model)
        self.homeModel = homeModel
        self.foldersModel = foldersModel
        self.loadsHomeOnAppear = loadsHomeOnAppear
        self.account = account
        self.signOutStatus = signOutStatus
        self.onSignOut = onSignOut
    }

    var body: some View {
        VStack(spacing: 0) {
            Group {
                switch model.selectedTab {
                case .home: HomeScreen(model: homeModel, loadsOnAppear: loadsHomeOnAppear)
                case .folders: FoldersScreen(model: foldersModel)
                case .settings: SettingsScreen(account: account, signOutStatus: signOutStatus, onSignOut: onSignOut)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            HStack(spacing: 5) {
                tab(.home, title: "tabs_home_label", symbol: "house", identifier: "sample_tab_home")
                tab(.folders, title: "tabs_folders_label", symbol: "folder", identifier: "sample_tab_folders")
                tab(.settings, title: "tabs_settings_label", symbol: "gearshape", identifier: "sample_tab_settings")
            }
            .padding(5)
            .background(.white, in: Capsule())
            .padding(.horizontal, 16)
            .padding(.bottom, 18)
        }
        .foregroundStyle(AppColors.text)
        .background(AppColors.background.ignoresSafeArea())
        // Frame coordinates: content and the pinned tab bar are placed from the design edges, not the native insets.
        .ignoresSafeArea(.container)
        .overlay { foldersSheet }
    }

    /// Over the whole screen, tab bar included, so the sheet reaches the screen edges as designed.
    @ViewBuilder private var foldersSheet: some View {
        if model.selectedTab == .folders, let folders = foldersModel, let sheet = folders.sheet {
            BottomSheetOverlay(height: sheet.designHeight, onDismiss: folders.dismissSheet) {
                FoldersSheetContent(
                    sheet: sheet,
                    onChooseKind: { folders.chooseKind(isFolder: $0) },
                    onNameChange: folders.changeName,
                    onCreate: folders.create,
                    onDismiss: folders.dismissSheet
                )
            }
        }
    }

    private func tab(_ value: AppTab, title: LocalizedStringKey, symbol: String, identifier: String) -> some View {
        let active = model.selectedTab == value
        return Button { model.selectTab(value) } label: {
            VStack(spacing: 2) { Image(systemName: symbol); Text(title).font(.caption) }
                .frame(maxWidth: .infinity, minHeight: model.selectedTab == .folders ? 50 : 54)
                .foregroundStyle(active ? .white : AppColors.secondary)
                .background(
                    active ? (value == .home ? ThemeColors.primary : AppColors.primary) : AppColors.background,
                    in: Capsule()
                )
        }
        .accessibilityIdentifier(identifier)
        .accessibilityAddTraits(active ? .isSelected : [])
    }
}
