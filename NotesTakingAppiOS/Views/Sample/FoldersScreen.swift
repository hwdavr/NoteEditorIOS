import SwiftUI

struct FoldersScreen: View {
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                // Design frame: search 66–103.
                SampleSearch().frame(height: 37)
                Text("sample_collections").font(.headline)
                HStack(spacing: 8) {
                    SampleCard(color: SampleColors.gray) { Image(systemName: "note.text"); Text("sample_all"); Text("sample_12").font(.caption) }
                    SampleCard(color: SampleColors.yellow) { Image(systemName: "star"); Text("sample_favorites"); Text("sample_3").font(.caption) }
                    SampleCard(color: SampleColors.purple) { Image(systemName: "archivebox"); Text("sample_archive"); Text("sample_0").font(.caption) }
                }
                sectionTitle("sample_my_notes")
                row("sample_personal", symbol: "folder", identifier: "sample_folders_item")
                row("sample_travel_plans", symbol: "folder", nested: true)
                row("sample_hong_kong", symbol: "doc.text", nested: true)
                row("sample_health", symbol: "folder", nested: true)
                row("sample_work", symbol: "folder")
                row("sample_ideas", symbol: "folder")
                sectionTitle("sample_shared")
                row("sample_alex", symbol: "doc.text")
                row("sample_client", symbol: "doc.text")
                row("sample_roadmap", symbol: "doc.text")
            }.frame(maxWidth: .infinity, alignment: .leading).padding(EdgeInsets(top: 19, leading: 16, bottom: 16, trailing: 16))
        }.accessibilityIdentifier("sample_folders_content")
    }

    private func sectionTitle(_ title: LocalizedStringKey) -> some View {
        HStack {
            Text(title).font(.headline)
            Spacer()
            Image(systemName: "plus")
                .foregroundStyle(SampleColors.primary)
                .frame(width: 32, height: 32)
                .background(.white, in: RoundedRectangle(cornerRadius: 10))
                .accessibilityHidden(true)
        }
    }

    // The identifier sits on a 37 pt hit area: SwiftUI reports a container's frame from its children, which
    // would shrink the element to the label height.
    private func row(_ title: LocalizedStringKey, symbol: String, nested: Bool = false, identifier: String? = nil) -> some View {
        HStack(spacing: 10) {
            if symbol == "folder" {
                Image(systemName: "chevron.right").font(.caption).foregroundStyle(SampleColors.secondary)
            }
            Image(systemName: symbol).foregroundStyle(SampleColors.primary)
            Text(title)
            Spacer()
            Image(systemName: "ellipsis").foregroundStyle(SampleColors.secondary)
            Image(systemName: "plus").foregroundStyle(SampleColors.primary)
        }
        .frame(height: 37)   // every design row is 37 pt tall, label centred
        .background {
            if let identifier {
                Color.clear.frame(height: 37).accessibilityElement().accessibilityIdentifier(identifier)
            }
        }
        .padding(.leading, nested ? 24 : 0)
    }
}
