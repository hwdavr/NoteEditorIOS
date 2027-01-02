import SwiftUI

/// The bottom sheets over the Folders tab, in the approved edge-attached iOS style: a centred heading, 52 pt rows,
/// and 50 pt buttons on the `background` fill.
struct FoldersSheetContent: View {
    let sheet: FoldersSheetUi
    let onChooseKind: (Bool) -> Void
    let onNameChange: (String) -> Void
    let onCreate: () -> Void
    let onDismiss: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            switch sheet {
            case .add(_, let parentName): add(parentName)
            case .name(let name): nameStep(name)
            }
        }
        .padding(EdgeInsets(top: 26, leading: 16, bottom: 12, trailing: 16))
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier(sheetIdentifier)
    }

    private var sheetIdentifier: String {
        switch sheet {
        case .add: "folders_add_sheet"
        case .name: "folders_add_name_sheet"
        }
    }

    private func heading(title: Text, subtitle: LocalizedStringKey, identifier: String) -> some View {
        VStack(spacing: 3) {
            title.font(.system(size: 17, weight: .semibold)).lineLimit(1).truncationMode(.tail)
                .frame(minHeight: 23)
            Text(subtitle).font(.system(size: 12)).foregroundStyle(ThemeColors.textSecondary)
        }
        .frame(maxWidth: .infinity)
        .padding(.bottom, 17)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier(identifier)
    }

    private func parentTitle(_ parentName: String?) -> Text {
        parentName.map { Text($0) } ?? Text("folders_my_notes_heading")
    }

    private var parentName: String? {
        switch sheet {
        case .add(_, let name): name
        case .name(let step): step.parentName
        }
    }

    private var inParent: LocalizedStringKey {
        let parent = parentName ?? String(localized: "folders_my_notes_heading")
        return "folders_add_in_parent_label \(parent)"
    }

    private func add(_ parentName: String?) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            heading(
                title: parentTitle(parentName),
                subtitle: "folders_add_sheet_subtitle_label",
                identifier: "folders_add_heading"
            )
            SheetOptionRow("folder", "folders_new_folder_option_label", "folders_add_new_folder") { onChooseKind(true) }
            SheetOptionRow("doc.text", "folders_new_note_option_label", "folders_add_new_note") { onChooseKind(false) }
        }
    }

    private func nameStep(_ sheet: FoldersSheetUi.NameSheet) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            heading(
                title: Text(sheet.isFolder ? "folders_new_folder_title_label" : "folders_new_note_title_label"),
                subtitle: inParent,
                identifier: "folders_add_name_heading"
            )
            NameField(text: sheet.name, enabled: !sheet.creating, onChange: onNameChange, onSubmit: onCreate)
            if sheet.failed {
                Text("folders_add_create_error_label")
                    .font(.system(size: 12))
                    .foregroundStyle(ThemeColors.error)
                    .fontWeight(.semibold)
                    .padding(.top, 8)
                    .padding(.leading, 4)
                    .accessibilityIdentifier("folders_add_error")
            }
            HStack(spacing: 16) {
                SheetCancelButton(identifier: "folders_add_cancel", action: onDismiss)
                Button(action: onCreate) {
                    if sheet.creating {
                        ProgressView().tint(ThemeColors.onPrimary).frame(maxWidth: .infinity, minHeight: 50)
                    } else {
                        Text(sheet.failed ? "folders_add_retry_label" : "folders_create_label")
                            .fontWeight(.semibold)
                            .frame(maxWidth: .infinity, minHeight: 50)
                    }
                }
                .buttonStyle(PrimaryFillButtonStyle(faded: !sheet.canCreate))
                .disabled(!sheet.canCreate)
                .accessibilityIdentifier("folders_add_create")
            }
            .padding(.top, sheet.failed ? 11 : 16)
        }
    }

}

/// One 52 pt row of an option sheet: an icon and its name.
struct SheetOptionRow: View {
    let symbol: String
    let title: LocalizedStringKey
    let identifier: String
    var tint = ThemeColors.textPrimary
    var height: CGFloat = 52
    let action: () -> Void

    init(
        _ symbol: String, _ title: LocalizedStringKey, _ identifier: String, tint: Color = ThemeColors.textPrimary,
        height: CGFloat = 52, action: @escaping () -> Void
    ) {
        self.height = height
        self.symbol = symbol
        self.title = title
        self.identifier = identifier
        self.tint = tint
        self.action = action
    }

    var body: some View {
        Button(action: action) {
            HStack(spacing: 14) {
                Image(systemName: symbol).font(.system(size: 17)).frame(width: 20)
                Text(title)
            }
                .font(.system(size: 16))
                .foregroundStyle(tint)
                .frame(maxWidth: .infinity, minHeight: height, alignment: .leading)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier(identifier)
    }
}

/// The name field. It takes the keyboard as soon as the sheet shows, and Return creates.
private struct NameField: View {
    let text: String
    let enabled: Bool
    let onChange: (String) -> Void
    let onSubmit: () -> Void
    @FocusState private var focused: Bool

    var body: some View {
        TextField("folders_add_name_placeholder", text: Binding(get: { text }, set: onChange))
            .focused($focused)
            .submitLabel(.done)
            .onSubmit(onSubmit)
            .disabled(!enabled)
            .font(.system(size: 16, weight: .medium))
            .padding(.horizontal, 16)
            .frame(height: 48)
            .overlay(RoundedRectangle(cornerRadius: 14).stroke(focused ? AppColors.primary : AppColors.border))
            .onAppear { focused = true }
            .accessibilityIdentifier("folders_add_name_field")
    }
}

/// A bottom sheet attached to the screen edges, as the design draws it: the system sheet floats as an inset card
/// on iOS 26. Dismisses on a tap outside, on a downward drag, and when its content goes away.
struct BottomSheetOverlay<Content: View>: View {
    let height: CGFloat
    var scrim = Color.black.opacity(0.4)
    var topCornerRadius: CGFloat = 28
    var fill = ThemeColors.background
    /// A sheet with a text field gives up its home-indicator band while the keyboard covers the indicator, so its
    /// buttons end 12 above the keyboard (SC-009).
    var holdsTextField = false
    let onDismiss: () -> Void
    @ViewBuilder let content: Content
    @State private var drag: CGFloat = 0
    @State private var keyboardShown = false

    private var coveredBand: CGFloat { holdsTextField && keyboardShown ? DesignChrome.homeIndicatorHeight : 0 }

    var body: some View {
        ZStack(alignment: .bottom) {
            scrim
                .ignoresSafeArea()
                .onTapGesture(perform: onDismiss)
                .accessibilityHidden(true)
            ZStack(alignment: .top) {
                content.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                Capsule()
                    .fill(ThemeColors.sheetGrabber)
                    .frame(width: 36, height: 5)
                    .padding(.top, 8)
                    .accessibilityHidden(true)
            }
            .frame(height: height - coveredBand)
            .background(
                UnevenRoundedRectangle(topLeadingRadius: topCornerRadius, topTrailingRadius: topCornerRadius)
                    .fill(fill)
            )
            .offset(y: max(drag, 0))
            .gesture(
                DragGesture()
                    .onChanged { drag = $0.translation.height }
                    .onEnded { value in
                        if value.translation.height > 80 { onDismiss() }
                        drag = 0
                    }
            )
        }
        .ignoresSafeArea(.container, edges: .all)
        .transition(.opacity)
        .accessibilityAddTraits(.isModal)
        .onKeyboardVisibilityChange { keyboardShown = $0 }
    }
}

extension FoldersSheetUi {
    var holdsTextField: Bool {
        if case .name = self { true } else { false }
    }

    /// The approved frames' sheet heights, which include the 34 pt home-indicator band the system draws.
    var designHeight: CGFloat {
        switch self {
        case .add: 234
        case .name(let step): step.failed ? 264 : 244
        }
    }
}
