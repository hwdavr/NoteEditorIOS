import SwiftUI

/// A titled list of choices with the current one marked, over Cancel. A row applies at once; leaving changes nothing.
struct SheetChoiceList<Choice: Hashable>: View {
    /// The accessibility identifiers of the sheet's parts.
    struct Identifiers {
        let sheet: String
        let option: String
        let cancel: String
    }

    /// What the sheet shows: its heading, the entries with their names, the one in effect and the heading's room.
    struct Content {
        let identifiers: Identifiers
        let title: LocalizedStringKey
        let entries: [Choice]
        let chosen: Choice
        let name: (Choice) -> String
        var headingHeight: CGFloat = 48
        var topPadding: CGFloat = 20
    }

    let content: Content
    let onChoose: (Choice) -> Void
    let onDismiss: () -> Void

    var body: some View {
        let sheet = content.identifiers.sheet
        VStack(spacing: 0) {
            Text(content.title)
                .font(.system(size: 17, weight: .semibold))
                .frame(maxWidth: .infinity, minHeight: content.headingHeight)
                .accessibilityAddTraits(.isHeader)
            ScrollView {
                VStack(spacing: 0) {
                    ForEach(content.entries, id: \.self) { entry in
                        row(entry, chosen: entry == content.chosen)
                    }
                }
            }
            SheetCancelButton(identifier: content.identifiers.cancel, action: onDismiss)
                .padding(EdgeInsets(top: 10, leading: 16, bottom: 34, trailing: 16))
        }
        .padding(.top, content.topPadding)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier(sheet)
    }

    private func row(_ entry: Choice, chosen: Bool) -> some View {
        let option = content.identifiers.option
        return Button {
            onChoose(entry)
        } label: {
            HStack(spacing: 12) {
                Text(content.name(entry))
                    .font(.system(size: 16, weight: chosen ? .semibold : .regular))
                    .frame(maxWidth: .infinity, alignment: .leading)
                if chosen {
                    Image(systemName: "checkmark").font(.system(size: 17, weight: .semibold))
                        .foregroundStyle(ThemeColors.primary)
                        .accessibilityHidden(true)
                }
            }
            .padding(.horizontal, 16)
            .frame(minHeight: 56)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .foregroundStyle(AppColors.text)
        .accessibilityAddTraits(chosen ? .isSelected : [])
        .accessibilityIdentifier(option)
    }
}
