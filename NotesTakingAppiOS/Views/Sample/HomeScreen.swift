import SwiftUI

struct HomeScreen: View {
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                // Design frame: search 72–118, section labels 22 pt tall, recent cards 103 pt.
                SampleSearch().frame(height: 46)
                Text("sample_recent").font(.headline).frame(height: 22, alignment: .leading)
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        recentCard(color: SampleColors.gray, symbol: "note.text", title: "sample_all", count: "sample_76")
                        recentCard(color: SampleColors.mint, symbol: "lightbulb", title: "sample_ideas", count: "sample_24")
                        recentCard(color: SampleColors.yellow, symbol: "star", title: "sample_favorites", count: "sample_12")
                        recentCard(color: SampleColors.purple, symbol: "heart", title: "sample_personal", count: "sample_9")
                    }
                }
                Text("sample_notes_ideas").font(.headline).frame(height: 22, alignment: .leading)
                HStack(alignment: .top, spacing: 10) {
                    VStack(spacing: 10) {
                        SampleCard(color: SampleColors.purple) {
                            Text("sample_project")
                                .font(.system(size: 16, weight: .semibold))
                                .accessibilityIdentifier("sample_home_note")
                            Text("sample_project_body").font(.caption).foregroundStyle(SampleColors.secondary)
                            Text("sample_project_meta").font(.caption2)
                        }
                        SampleCard(color: SampleColors.mint) {
                            Text("sample_palette")
                            Text("sample_palette_body").font(.caption).foregroundStyle(SampleColors.secondary)
                        }
                    }
                    VStack(spacing: 10) {
                        SampleCard(color: .white) {
                            Text("sample_brutalist")
                            Text("sample_brutalist_body").font(.caption).foregroundStyle(SampleColors.secondary)
                            Text("sample_brutalist_meta").font(.caption2)
                        }
                        SampleCard(color: SampleColors.yellow) {
                            Text("sample_travel_ideas")
                            Text("sample_travel_body").font(.caption).foregroundStyle(SampleColors.secondary)
                            Text("sample_travel_meta").font(.caption2)
                        }
                    }
                }
            }.padding(EdgeInsets(top: 25, leading: 16, bottom: 16, trailing: 16))
        }.accessibilityIdentifier("sample_home_content")
    }

    private func recentCard(color: Color, symbol: String, title: LocalizedStringKey, count: LocalizedStringKey) -> some View {
        SampleCard(color: color) {
            Image(systemName: symbol)
                .font(.system(size: 16))
                .foregroundStyle(SampleColors.primary)
                .frame(width: 36, height: 36)
                .background(.white, in: RoundedRectangle(cornerRadius: 12))
            Text(title)
            Text(count).font(.caption)
        }
        .frame(width: 104, height: 103)
    }
}
