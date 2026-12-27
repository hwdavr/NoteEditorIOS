#if DEBUG
import SwiftUI

private enum FormulaReviewText {
    static let prefix = "Energy is "
    static let unavailablePrefix = "The result is: "
    static let unavailableSuffix = " for the next review."
    static let backgroundBody = "Discuss roadmap for the next release."
    static let matrixSource = #"\begin{pmatrix}\sum_{i=1}^{n}x_i\\\int_{0}^{1}f(x)\,dx\\\frac{a}{b}\end{pmatrix}"#
    static let wideSource = "\\sum_{i=1}^{n}(a_i + b_i + c_i + d_i + e_i + f_i + g_i + h_i "
        + "+ i_i + j_i + k_i + l_i + m_i + n_i "
        + "+ a_i + b_i + c_i + d_i + e_i + f_i + g_i + h_i + i_i + j_i + k_i + l_i + m_i + n_i "
        + "+ a_i + b_i + c_i + d_i + e_i + f_i + g_i + h_i + i_i + j_i + k_i + l_i + m_i + n_i)"
}

private struct UnavailableReviewFormulaService: FormulaService {
    func supports(_ source: String) async -> Bool { await NativeFormulaValidator.supports(source) }
    func preparedRenderModel(_ source: String) -> AnyObject? { nil }
    func payload(source: String, original: String?) throws -> String {
        try NativeFormulaValidator.payload(source: source, original: original)
    }
}

extension EditorReviewFixture {
    static let formulaBackground = EditorReviewFixture(
        body: FormulaReviewText.backgroundBody,
        bodyMarks: [MarkSpan(start: 8, end: 15, marks: .bold)]
    )

    static func formula(
        _ source: String,
        prefix: String = FormulaReviewText.prefix,
        suffix: String = " today.",
        access: EditorInitialNote.Access = .editable,
        unavailable: Bool = false
    ) -> EditorReviewFixture {
        let body = prefix + "\u{FFFC}" + suffix
        let offset = prefix.utf16.count
        let escapedSource = source.replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "\"", with: "\\\"")
        let payload = "{\"type\":\"formula\",\"source\":\"\(escapedSource)\"}"
        return EditorReviewFixture(
            body: body,
            bodyFormulas: [FormulaElement(offset: offset, source: source, originalPayload: payload)],
            access: access,
            formulaService: unavailable ? UnavailableReviewFormulaService() : NativeFormulaService()
        )
    }
}

/// The states this file draws, by UI_contract State ID, for its previews and the layout tests.
/// Outside the table: the preview tracer counts braces, and this text holds an unmatched one.
private let unclosedFormula = "\\frac{"

@MainActor private func editorFormulaReviewStates() -> ReviewStateTable {
    [
        "formula-format-row": { AnyView(editorReview(.formulaBackground) { $0.openFormatRow() }) },
        "formula-insert-empty": { AnyView(editorReview(.formulaBackground) { $0.openFormula() }) },
        "formula-insert-keyboard": {
            AnyView(
                editorReview(.formulaBackground) {
                    $0.openFormula()
                    $0.formulaSourceChanged(FormulaReviewText.matrixSource)
                }
            )
        },
        "formula-invalid": {
            AnyView(
                editorReview(.formulaBackground) {
                    $0.openFormula()
                    $0.formulaSourceChanged(unclosedFormula)
                }
            )
        },
        "formula-edit-existing": {
            AnyView(
                editorReview(.formula("x^2")) {
                    $0.openFormula(editingOffset: FormulaReviewText.prefix.utf16.count)
                    while $0.state.formulaSheet == nil { await Task.yield() }
                }
            )
        },
        "formula-rendered": { AnyView(editorReview(.formula("x^2"))) },
        "formula-readonly": { AnyView(editorReview(.formula("x^2", access: .readOnly))) },
        "formula-unavailable": {
            AnyView(
                editorReview(.formula(
                    "\\therefore", prefix: FormulaReviewText.unavailablePrefix,
                    suffix: FormulaReviewText.unavailableSuffix, unavailable: true
                ))
            )
        },
        "formula-wide-scroll": { AnyView(editorReview(.formula(FormulaReviewText.wideSource, prefix: "", suffix: ""))) }
    ]
}

@MainActor func editorFormulaReviewState(_ id: String) -> AnyView? { editorFormulaReviewStates()[id]?() }

#Preview("formula-format-row") { editorFormulaReviewState("formula-format-row") }
#Preview("formula-insert-empty") { editorFormulaReviewState("formula-insert-empty") }
#Preview("formula-insert-keyboard") { editorFormulaReviewState("formula-insert-keyboard") }
#Preview("formula-invalid") { editorFormulaReviewState("formula-invalid") }
#Preview("formula-edit-existing") { editorFormulaReviewState("formula-edit-existing") }
#Preview("formula-sheet-dark") { editorFormulaReviewState("formula-edit-existing").preferredColorScheme(.dark) }
#Preview("formula-rendered") { editorFormulaReviewState("formula-rendered") }
#Preview("editor-formula-dark") { editorFormulaReviewState("formula-rendered").preferredColorScheme(.dark) }
#Preview("formula-readonly") { editorFormulaReviewState("formula-readonly") }
#Preview("formula-unavailable") { editorFormulaReviewState("formula-unavailable") }
#Preview("formula-wide-scroll") { editorFormulaReviewState("formula-wide-scroll") }
#endif
