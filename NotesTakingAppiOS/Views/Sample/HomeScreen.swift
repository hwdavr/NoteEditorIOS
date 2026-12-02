import SwiftUI

/// Signed-in Home. The sample note cards are gone; the note list arrives with the Notes service slice.
struct HomeScreen: View {
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                Text("home_notes_heading_label")
                    .font(.system(size: 22, weight: .semibold))
                    .frame(height: 32, alignment: .leading)
                    .accessibilityAddTraits(.isHeader)
                    .accessibilityIdentifier("home_notes_heading")
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(EdgeInsets(top: 25, leading: 16, bottom: 16, trailing: 16))
        }.accessibilityIdentifier("sample_home_content")
    }
}
