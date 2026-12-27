import SwiftUI

struct SettingsScreen: View {
    let account: AccountDisplayModel
    let signOutStatus: SignOutStatus
    let onSignOut: () -> Void
    /// `nil` only in review previews, which show the default.
    @Environment(ThemeViewModel.self) private var theme: ThemeViewModel?

    // Vertical rhythm follows the Settings design frame: header 32, promo card 104, section labels 17 with
    // 5 pt to their cards and 20 pt between groups.
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                HStack {
                    Text("tabs_settings_label").font(.system(size: 22, weight: .semibold))
                    Spacer()
                    Label(String(localized: "settings_pro_badge_label"), systemImage: "crown")
                        .font(.caption.bold()).foregroundStyle(ThemeColors.onPrimary)
                            .padding(.horizontal, 12).padding(.vertical, 6)
                        .background(AppColors.primary, in: Capsule())
                }.frame(height: 32)
                Color.clear.frame(height: 10)
                AppCard(
                    color: AppColors.primary,
                    spacing: 5,
                    insets: EdgeInsets(top: 16, leading: 16, bottom: 16, trailing: 16)
                ) {
                    Text("settings_pro_card_title").font(.system(size: 16, weight: .semibold))
                    Text("settings_pro_card_body").font(.system(size: 13))
                    Text("settings_upgrade_button_label")
                        .font(.system(size: 12, weight: .semibold))
                        .padding(.horizontal, 16)
                        .padding(.vertical, 4)
                        .background(ThemeColors.onPrimary.opacity(0.25), in: Capsule())
                        .overlay(Capsule().stroke(ThemeColors.onPrimary.opacity(0.65)))
                }
                .frame(minHeight: 104, alignment: .top)
                .foregroundStyle(ThemeColors.onPrimary)
                Color.clear.frame(height: 20)
                sectionTitle("settings_account_heading").frame(height: 17, alignment: .leading)
                Color.clear.frame(height: 5)
                // Design account card: identity row 12 pt from the top, divider 12 pt below it, then the 48 pt
                // Sign out row 3 pt under the divider and spanning the card inside an 8 pt inset.
                AppCard(color: ThemeColors.surface, spacing: 0,
                        insets: EdgeInsets(top: 12, leading: 8, bottom: 8, trailing: 8)) {
                    accountIdentity.padding(.horizontal, 8)
                    Divider().padding(.leading, 56).padding(.trailing, 8).padding(.top, 12)
                    signOutRow.padding(.top, 2)
                    if signOutStatus == .failed {
                        Text("settings_sign_out_error_message_label")
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundStyle(ThemeColors.error)
                            .padding(.leading, 56)
                            .padding(.top, 6)
                            .accessibilityIdentifier("settings_sign_out_error")
                    }
                }
                Color.clear.frame(height: 20)
                sectionTitle("settings_connected_apps_heading").frame(height: 17, alignment: .leading)
                Color.clear.frame(height: 5)
                AppCard(
                    color: ThemeColors.surface,
                    spacing: 12,
                    insets: EdgeInsets(top: 12, leading: 16, bottom: 16, trailing: 16)
                ) {
                    HStack(spacing: 12) {
                        tile("book.closed", color: AppColors.gray)
                        VStack(alignment: .leading, spacing: 2) {
                            Text("settings_notion_name_label")
                            Text("settings_notion_status_label").font(.caption).foregroundStyle(AppColors.secondary)
                        }
                        Spacer()
                        Text("settings_connect_button_label").font(.caption.bold())
                            .foregroundStyle(ThemeColors.onPrimary)
                            .padding(.horizontal, 15).padding(.vertical, 9)
                            .background(AppColors.primary, in: Capsule())
                    }
                    HStack(alignment: .top, spacing: 6) {
                        Image(systemName: "info.circle")
                        Text("settings_notion_info_label")
                    }
                        .font(.caption).foregroundStyle(AppColors.secondary).padding(.leading, 48)
                }
                Color.clear.frame(height: 20)
                sectionTitle("settings_general_heading").frame(height: 17, alignment: .leading)
                Color.clear.frame(height: 5)
                AppCard(
                    color: ThemeColors.surface,
                    // The rows space themselves, so Theme can be a 48 pt target without moving the rows around it.
                    spacing: 0,
                    insets: EdgeInsets(top: 12, leading: 16, bottom: 12, trailing: 16)
                ) {
                    row("settings_languages_row_label", symbol: "globe", color: AppColors.background)
                    Divider().padding(.leading, 48).padding(.top, 12).padding(.bottom, 6)
                    themeRow
                    Divider().padding(.leading, 48).padding(.top, 6).padding(.bottom, 12)
                    row("settings_restore_row_label", symbol: "cart", color: AppColors.mint)
                }
            }.padding(EdgeInsets(top: DesignChrome.statusBarHeight + 10, leading: 16, bottom: 16, trailing: 16))
        }.accessibilityIdentifier("sample_settings_content")
    }

    private var accountIdentity: some View {
        HStack(spacing: 12) {
            tile("person.crop.square", color: AppColors.gray)
            VStack(alignment: .leading, spacing: 2) {
                switch (account.name, account.email) {
                case let (name?, email?):
                    Text(name).font(.system(size: 16)).accessibilityIdentifier("settings_account_name")
                    Text(email).font(.caption).foregroundStyle(ThemeColors.textSecondary)
                        .accessibilityIdentifier("settings_account_email")
                case let (name?, nil):
                    Text(name).font(.system(size: 16)).accessibilityIdentifier("settings_account_name")
                case let (nil, email?):
                    Text(email).font(.system(size: 16)).accessibilityIdentifier("settings_account_email")
                case (nil, nil):
                    Text("settings_account_status_label").font(.system(size: 16))
                        .accessibilityIdentifier("settings_account_status")
                }
            }
            Spacer()
        }
    }

    @ViewBuilder private var signOutRow: some View {
        if signOutStatus == .pending {
            HStack(spacing: 12) {
                StatusProgressView(diameter: 36)
                Text("settings_sign_out_progress_label").font(.system(size: 14))
                    .foregroundStyle(ThemeColors.textSecondary)
                Spacer()
            }
            .padding(.horizontal, 8)
            .frame(maxWidth: .infinity, minHeight: 48)
            // The identifier sits on an element the size of the whole 342 x 48 row (a combined element shrinks to
            // its children).
            .background {
                Color.clear.accessibilityElement()
                    .accessibilityAddTraits(.updatesFrequently)
                    .accessibilityIdentifier("settings_sign_out_progress")
            }
        } else {
            Button(action: onSignOut) {
                HStack(spacing: 12) {
                    tile("rectangle.portrait.and.arrow.right", color: AppColors.purple)
                    Text("settings_sign_out_button_label").font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(ThemeColors.error)
                    Spacer()
                }
                .padding(.horizontal, 8)
                .frame(maxWidth: .infinity, minHeight: 48)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("settings_sign_out")
        }
    }

    /// One target named Theme with its value; a value too wide for the line wraps below the title.
    private var themeRow: some View {
        let value = (theme?.choice ?? .system).title
        return Button { theme?.openChoices() } label: {
            HStack(spacing: 12) {
                tile("moon", color: AppColors.background)
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 12) {
                        Text("settings_theme_row_label")
                        Spacer(minLength: 0)
                        Text(value).foregroundStyle(AppColors.secondary)
                    }
                    VStack(alignment: .leading, spacing: 2) {
                        Text("settings_theme_row_label")
                        Text(value).foregroundStyle(AppColors.secondary)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .font(.system(size: 14))
                chevron
            }
            .frame(minHeight: 48)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text("settings_theme_row_label"))
        .accessibilityValue(value)
        .accessibilityIdentifier("settings_theme")
    }

    private var chevron: some View {
        Image(systemName: "chevron.right")
            .font(.system(size: 12))
            .foregroundStyle(AppColors.secondary)
            .accessibilityHidden(true)
    }

    private func sectionTitle(_ title: LocalizedStringKey) -> some View {
        Text(title).font(.system(size: 13)).foregroundStyle(AppColors.secondary)
    }

    private func tile(_ symbol: String, color: Color) -> some View {
        Image(systemName: symbol).font(.system(size: 16)).foregroundStyle(AppColors.primary)
            .frame(width: 36, height: 36).background(color, in: RoundedRectangle(cornerRadius: 9))
            .accessibilityHidden(true)
    }

    private func row(_ title: LocalizedStringKey, symbol: String, color: Color) -> some View {
        HStack(spacing: 12) {
            tile(symbol, color: color)
            Text(title).font(.system(size: 14))
            Spacer()
            chevron
        }
    }
}
