import SwiftUI

struct SettingsScreen: View {
    // Vertical rhythm follows the Settings design frame: header 32, promo card 104, section labels 17 with
    // 5 pt to their cards and 20 pt between groups.
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                HStack {
                    Text("sample_settings").font(.system(size: 22, weight: .semibold))
                    Spacer()
                    Label(String(localized: "sample_pro"), systemImage: "crown")
                        .font(.caption.bold()).foregroundStyle(.white).padding(.horizontal, 12).padding(.vertical, 6)
                        .background(SampleColors.primary, in: Capsule())
                }.frame(height: 32)
                Color.clear.frame(height: 10)
                SampleCard(color: SampleColors.primary, spacing: 5, insets: EdgeInsets(top: 16, leading: 16, bottom: 16, trailing: 16)) {
                    Text("sample_pro_title").font(.system(size: 16, weight: .semibold))
                    Text("sample_pro_body").font(.system(size: 13))
                    Text("sample_upgrade").font(.system(size: 12, weight: .semibold)).padding(.horizontal, 16).padding(.vertical, 4)
                        .background(.white.opacity(0.25), in: Capsule()).overlay(Capsule().stroke(.white.opacity(0.65)))
                }
                .frame(minHeight: 104, alignment: .top)
                .foregroundStyle(.white)
                Color.clear.frame(height: 20)
                sectionTitle("sample_account").frame(height: 17, alignment: .leading)
                Color.clear.frame(height: 5)
                SampleCard(color: .white, spacing: 12, insets: EdgeInsets(top: 12, leading: 16, bottom: 12, trailing: 16)) {
                    HStack(spacing: 12) {
                        tile("person.crop.square", color: SampleColors.gray)
                        VStack(alignment: .leading, spacing: 2) {
                            Text("sample_guest").font(.system(size: 16)).accessibilityIdentifier("sample_settings_row")
                            Text("sample_not_signed").font(.caption).foregroundStyle(SampleColors.secondary)
                        }
                        Spacer()
                    }
                    Divider().padding(.leading, 48)
                    row("sample_sign_in", symbol: "rectangle.portrait.and.arrow.right", color: SampleColors.purple)
                }
                Color.clear.frame(height: 20)
                sectionTitle("sample_connected").frame(height: 17, alignment: .leading)
                Color.clear.frame(height: 5)
                SampleCard(color: .white, spacing: 12, insets: EdgeInsets(top: 12, leading: 16, bottom: 16, trailing: 16)) {
                    HStack(spacing: 12) {
                        tile("book.closed", color: SampleColors.gray)
                        VStack(alignment: .leading, spacing: 2) { Text("sample_notion"); Text("sample_not_connected").font(.caption).foregroundStyle(SampleColors.secondary) }
                        Spacer()
                        Text("sample_connect").font(.caption.bold()).foregroundStyle(.white).padding(.horizontal, 15).padding(.vertical, 9).background(SampleColors.primary, in: Capsule())
                    }
                    HStack(alignment: .top, spacing: 6) { Image(systemName: "info.circle"); Text("sample_notion_info") }.font(.caption).foregroundStyle(SampleColors.secondary).padding(.leading, 48)
                }
                Color.clear.frame(height: 20)
                sectionTitle("sample_general").frame(height: 17, alignment: .leading)
                Color.clear.frame(height: 5)
                SampleCard(color: .white, spacing: 12, insets: EdgeInsets(top: 12, leading: 16, bottom: 12, trailing: 16)) {
                    row("sample_languages", symbol: "globe", color: SampleColors.background)
                    Divider().padding(.leading, 48)
                    row("sample_restore", symbol: "cart", color: SampleColors.mint)
                }
            }.padding(EdgeInsets(top: 25, leading: 16, bottom: 16, trailing: 16))
        }.accessibilityIdentifier("sample_settings_content")
    }

    private func sectionTitle(_ title: LocalizedStringKey) -> some View {
        Text(title).font(.system(size: 13)).foregroundStyle(SampleColors.secondary)
    }

    private func tile(_ symbol: String, color: Color) -> some View {
        Image(systemName: symbol).font(.system(size: 16)).foregroundStyle(SampleColors.primary)
            .frame(width: 36, height: 36).background(color, in: RoundedRectangle(cornerRadius: 9))
            .accessibilityHidden(true)
    }

    private func row(_ title: LocalizedStringKey, symbol: String, color: Color) -> some View {
        HStack(spacing: 12) {
            tile(symbol, color: color)
            Text(title).font(.system(size: 14))
            Spacer()
            Image(systemName: "chevron.right").font(.system(size: 12)).foregroundStyle(SampleColors.secondary).accessibilityHidden(true)
        }
    }
}
