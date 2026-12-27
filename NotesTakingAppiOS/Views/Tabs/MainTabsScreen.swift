import SwiftUI

struct MainTabsScreen: View {
    @State private var model: TabSelectionViewModel
    @State private var keyboardShown = false
    /// `nil` only in review previews, which choose no theme.
    @Environment(ThemeViewModel.self) private var theme: ThemeViewModel?
    let homeModel: HomeViewModel
    /// `nil` only in review previews that do not show the Folders collections.
    let foldersModel: FoldersViewModel?
    /// `nil` only in review previews that open no item actions.
    let itemsModel: ItemActionsViewModel?
    /// False only in the review preview of the idle Home state.
    let loadsHomeOnAppear: Bool
    let account: AccountDisplayModel
    let signOutStatus: SignOutStatus
    let onSignOut: () -> Void
    let onOpenNote: (String) -> Void
    let onNewNote: () -> Void

    init(
        model: TabSelectionViewModel = TabSelectionViewModel(),
        homeModel: HomeViewModel,
        foldersModel: FoldersViewModel? = nil,
        itemsModel: ItemActionsViewModel? = nil,
        loadsHomeOnAppear: Bool = true,
        account: AccountDisplayModel,
        signOutStatus: SignOutStatus,
        onSignOut: @escaping () -> Void,
        onOpenNote: @escaping (String) -> Void = { _ in },
        onNewNote: @escaping () -> Void = {}
    ) {
        _model = State(initialValue: model)
        self.homeModel = homeModel
        self.foldersModel = foldersModel
        self.itemsModel = itemsModel
        self.loadsHomeOnAppear = loadsHomeOnAppear
        self.account = account
        self.signOutStatus = signOutStatus
        self.onSignOut = onSignOut
        self.onOpenNote = onOpenNote
        self.onNewNote = onNewNote
    }

    var body: some View {
        VStack(spacing: 0) {
            Group {
                switch model.selectedTab {
                case .home:
                    HomeScreen(model: homeModel, loadsOnAppear: loadsHomeOnAppear,
                               onOpenNoteOptions: { id in homeModel.targetFor(id).map { itemsModel?.open($0) } },
                               onOpenNote: onOpenNote, onNewNote: onNewNote)
                case .folders:
                    FoldersScreen(model: foldersModel, onOptions: { id in
                        foldersModel?.targetFor(id).map { itemsModel?.open($0) }
                    }, onOpenNote: onOpenNote)
                case .settings: SettingsScreen(account: account, signOutStatus: signOutStatus, onSignOut: onSignOut)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            // The content ends above the keyboard, and the tab bar gives way to it.
            if !keyboardShown { tabBar }
        }
        .onKeyboardVisibilityChange { keyboardShown = $0 }
        .foregroundStyle(AppColors.text)
        .background(AppColors.background.ignoresSafeArea())
        // Frame coordinates: content and the pinned tab bar are placed from the design edges, not the native insets.
        .ignoresSafeArea(.container)
        .overlay { foldersSheet }
        .overlay { itemOverlays }
        .overlay {
            if model.selectedTab == .settings, let theme, theme.choosing { ThemeSheetOverlay(model: theme) }
        }
    }

    /// Over the whole screen, tab bar included, so the sheet reaches the screen edges as designed.
    @ViewBuilder private var foldersSheet: some View {
        if model.selectedTab == .folders, let folders = foldersModel, let sheet = folders.sheet {
            BottomSheetOverlay(
                height: sheet.designHeight,
                holdsTextField: sheet.holdsTextField,
                onDismiss: folders.dismissSheet
            ) {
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

    /// The item actions sheet, the Move to screen and the failure dialog, shared by Home and Folders.
    @ViewBuilder private var itemOverlays: some View {
        if let items = itemsModel {
            if let sheet = items.sheet {
                BottomSheetOverlay(
                    height: sheet.designHeight,
                    holdsTextField: sheet.holdsTextField,
                    onDismiss: items.dismiss
                ) {
                    ItemSheetContent(sheet: sheet, model: items)
                }
            }
            if let move = items.move {
                MoveScreen(move: move, model: items)
                    .ignoresSafeArea(.container)
            }
            if items.errorDialog {
                ItemFailedDialog(onDismiss: items.dismissError)
            }
        }
    }

    private var tabBar: some View {
        HStack(spacing: 5) {
            tab(.home, title: "tabs_home_label", symbol: "house", identifier: "sample_tab_home")
            tab(.folders, title: "tabs_folders_label", symbol: "folder", identifier: "sample_tab_folders")
            tab(.settings, title: "tabs_settings_label", symbol: "gearshape", identifier: "sample_tab_settings")
        }
        .padding(5)
        .background(ThemeColors.surface, in: Capsule())
        .padding(.horizontal, 16)
        .padding(.bottom, 18)
    }

    private func tab(_ value: AppTab, title: LocalizedStringKey, symbol: String, identifier: String) -> some View {
        let active = model.selectedTab == value
        return Button { model.selectTab(value) } label: {
            VStack(spacing: 2) { Image(systemName: symbol); Text(title).font(.caption) }
                .frame(maxWidth: .infinity, minHeight: model.selectedTab == .folders ? 50 : 54)
                .foregroundStyle(active ? ThemeColors.onPrimary : AppColors.secondary)
                .background(
                    active ? (value == .home ? ThemeColors.primary : AppColors.primary) : AppColors.background,
                    in: Capsule()
                )
        }
        .accessibilityIdentifier(identifier)
        .accessibilityAddTraits(active ? .isSelected : [])
    }
}
