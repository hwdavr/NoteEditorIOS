import SwiftUI

/// Authenticated root: the navigation stack that hosts the Home, Folders and Settings tab shell.
struct MainTabView: View {
    let homeModel: HomeViewModel
    let foldersModel: FoldersViewModel
    let itemsModel: ItemActionsViewModel
    let account: AccountDisplayModel
    let signOutStatus: SignOutStatus
    let onSignOut: () -> Void

    var body: some View {
        NavigationStack {
            MainTabsScreen(
                homeModel: homeModel,
                foldersModel: foldersModel,
                itemsModel: itemsModel,
                account: account,
                signOutStatus: signOutStatus,
                onSignOut: onSignOut
            )
                .toolbar(.hidden, for: .navigationBar)
        }
    }
}
