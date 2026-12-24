import SwiftUI
import iosMath

/// The formula sheet ends just above the keyboard; without one its buttons end at the bottom safe area.
struct FormulaSheetOverlay: View {
    let model: EditorViewModel
    let sheet: FormulaSheetState
    @State private var contentHeight: CGFloat = 280
    @State private var actionsHeight: CGFloat = 66
    @State private var keyboardShown = false
    private let grabberSpace: CGFloat = 20

    var body: some View {
        GeometryReader { screen in
            let bottomSpace = FormulaSheetLayout.bottomSpace(
                keyboardShown: keyboardShown, safeArea: screen.safeAreaInsets.bottom
            )
            // A tall preview scrolls inside the sheet instead of pushing it off the top of the screen.
            let available = screen.size.height + (keyboardShown ? 0 : screen.safeAreaInsets.bottom)
            let height = min(grabberSpace + contentHeight + actionsHeight + bottomSpace, available)
            BottomSheetOverlay(height: height, scrim: ThemeColors.scrim,
                               topCornerRadius: 16, onDismiss: model.cancelFormula) {
                VStack(spacing: 0) {
                    ScrollView {
                        FormulaSheetContent(model: model, sheet: sheet)
                            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { contentHeight = $0 }
                    }
                    .frame(maxHeight: contentHeight)
                    // Scrolled content must not draw over the drag handle or past the top of the sheet.
                    .clipped()
                    .padding(.top, grabberSpace)
                    FormulaSheetActions(model: model, sheet: sheet)
                        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { actionsHeight = $0 }
                }
                // Real padding, so a sheet at its full height cannot give this space to the scrolling content.
                .padding(.bottom, bottomSpace)
                .accessibilityElement(children: .contain)
                .accessibilityIdentifier("formula_sheet")
            }
        }
        .onKeyboardVisibilityChange { keyboardShown = $0 }
    }
}

private struct FormulaSheetContent: View {
    let model: EditorViewModel
    let sheet: FormulaSheetState

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(sheet.editingOffset == nil
                 ? LocalizedStringKey("editor_formula_sheet_title")
                 : LocalizedStringKey("editor_formula_sheet_edit_title"))
                .font(.system(size: 18, weight: .semibold)).padding(.top, 6)
            sourceField.padding(.top, 15)
            if sheet.validation == .invalid {
                Text("editor_formula_validation_error").font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(ThemeColors.error).padding(.top, 8).accessibilityIdentifier("formula_error")
            }
            Text("editor_formula_preview").font(.system(size: 14, weight: .semibold))
                .foregroundStyle(ThemeColors.textSecondary).padding(.top, 12)
            preview
                .frame(maxWidth: .infinity, minHeight: 56, alignment: .leading)
                .padding(.top, 8)
                .accessibilityElement(children: .contain)
                .accessibilityIdentifier("formula_preview")
        }
        .padding(.horizontal, 16)
    }

    /// An outlined field whose label sits on its top border.
    private var sourceField: some View {
        let invalid = sheet.validation == .invalid
        return TextField("editor_formula_source_hint", text: Binding(
            get: { model.state.formulaSheet?.source ?? "" }, set: model.formulaSourceChanged
        ), axis: .vertical)
        .font(.system(size: 14)).lineLimit(1...6)
        .textInputAutocapitalization(.never).autocorrectionDisabled()
        .padding(.horizontal, 12).padding(.vertical, 16)
        .frame(maxWidth: .infinity, minHeight: 96, alignment: .topLeading)
        .overlay(RoundedRectangle(cornerRadius: 14)
            .stroke(invalid ? ThemeColors.error : AppColors.border, lineWidth: invalid ? 2 : 1))
        .overlay(alignment: .topLeading) {
            Text("editor_formula_input_label").font(.system(size: 12))
                .foregroundStyle(invalid ? ThemeColors.error : ThemeColors.textSecondary)
                .padding(.horizontal, 4).background(ThemeColors.background)
                .padding(.leading, 8).offset(y: -8)
                .accessibilityHidden(true)
        }
        .accessibilityLabel(Text("editor_formula_input_label"))
        .accessibilityHint(invalid ? Text("editor_formula_validation_error") : Text(verbatim: ""))
        .accessibilityIdentifier("formula_source")
    }

    @ViewBuilder private var preview: some View {
        switch sheet.preview {
        case .empty:
            previewNote("editor_formula_preview_empty")
        case .unavailable:
            previewNote("editor_formula_preview_unavailable")
        case .pending:
            Color.clear.frame(height: 1)
        case .source(let source):
            ScrollView(.horizontal) {
                Text(verbatim: source.replacingOccurrences(of: "\n", with: " "))
                    .font(.system(size: 20)).foregroundStyle(ThemeColors.textSecondary).lineLimit(1)
                    .accessibilityIdentifier("formula_preview_source")
            }
        case .rendered(let renderModel):
            if let list = renderModel as? MTMathList {
                ScrollView(.horizontal) {
                    FormulaPreviewImage(list: list)
                        .accessibilityElement()
                        .accessibilityLabel(Text("editor_formula_title"))
                        .accessibilityValue(sheet.source)
                        .accessibilityIdentifier("formula_preview_image")
                }
            } else {
                previewNote("editor_formula_preview_unavailable")
            }
        }
    }

    private func previewNote(_ key: LocalizedStringKey) -> some View {
        Text(key).font(.system(size: 14)).foregroundStyle(ThemeColors.textSecondary)
    }
}

private struct FormulaSheetActions: View {
    let model: EditorViewModel
    let sheet: FormulaSheetState

    var body: some View {
        HStack(spacing: 16) {
            SheetCancelButton(identifier: "formula_cancel", action: model.cancelFormula)
            Button(action: model.confirmFormula) {
                Text(sheet.editingOffset == nil
                     ? LocalizedStringKey("editor_formula_insert") : LocalizedStringKey("editor_formula_update"))
                    .fontWeight(.semibold).frame(maxWidth: .infinity, minHeight: 50)
            }
            .buttonStyle(PrimaryFillButtonStyle(faded: sheet.validation != .valid))
            .disabled(sheet.validation != .valid)
            .accessibilityIdentifier("formula_confirm")
        }
        .padding(.horizontal, 16).padding(.top, 16)
    }
}

/// The rendered formula at its own size, so a wide one scrolls.
private struct FormulaPreviewImage: UIViewRepresentable {
    let list: MTMathList

    func makeUIView(context: Context) -> MTMathUILabel {
        let label = MTMathUILabel()
        label.mode = .text
        label.textAlignment = .left
        label.fontSize = 20
        label.backgroundColor = .clear
        return label
    }

    func updateUIView(_ label: MTMathUILabel, context: Context) {
        label.textColor = UIColor(ThemeColors.textPrimary)
        label.mathList = list
    }

    func sizeThatFits(_ proposal: ProposedViewSize, uiView: MTMathUILabel, context: Context) -> CGSize? {
        uiView.sizeThatFits(.zero)
    }
}
