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

#Preview("formula-format-row") {
    editorReview(.formulaBackground) { $0.openFormatRow() }
}
#Preview("formula-insert-empty") { editorReview(.formulaBackground) { $0.openFormula() } }
#Preview("formula-insert-keyboard") {
    editorReview(.formulaBackground) {
        $0.openFormula()
        $0.formulaSourceChanged(FormulaReviewText.matrixSource)
    }
}
#Preview("formula-invalid") {
    editorReview(.formulaBackground) {
        $0.openFormula()
        $0.formulaSourceChanged("\\frac{")
    }
}
#Preview("formula-edit-existing") {
    editorReview(.formula("x^2")) {
        $0.openFormula(editingOffset: FormulaReviewText.prefix.utf16.count)
        while $0.state.formulaSheet == nil { await Task.yield() }
    }
}
#Preview("formula-rendered") { editorReview(.formula("x^2")) }
#Preview("formula-readonly") { editorReview(.formula("x^2", access: .readOnly)) }
#Preview("formula-unavailable") {
    editorReview(.formula(
        "\\therefore", prefix: FormulaReviewText.unavailablePrefix,
        suffix: FormulaReviewText.unavailableSuffix, unavailable: true
    ))
}
#Preview("formula-wide-scroll") {
    editorReview(.formula(FormulaReviewText.wideSource, prefix: "", suffix: ""))
}
#endif
