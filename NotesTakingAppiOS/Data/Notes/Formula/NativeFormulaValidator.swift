import Foundation
import iosMath

/// Validates untrusted formula source off the main actor and never logs the source.
enum NativeFormulaValidator {
    private static let maximumSourceUnits = 4096

    enum PayloadError: Error { case invalid }

    /// Preserves unknown JSON values exactly while changing only the formula source.
    static func payload(source: String, original: String?) throws -> String {
        guard let original else {
            let data = try JSONSerialization.data(withJSONObject: ["type": "formula", "source": source])
            guard let result = String(data: data, encoding: .utf8) else { throw PayloadError.invalid }
            return result
        }
        guard let object = try? JSONSerialization.jsonObject(with: Data(original.utf8)) as? [String: Any],
              object["type"] as? String == "formula", object["source"] is String,
              let result = RawJSON.replacingStringProperty(original, key: "source", value: source) else {
            throw PayloadError.invalid
        }
        return result
    }

    static func supports(_ source: String) async -> Bool {
        await prepareForRendering(source).isSupported
    }

    static func prepareForRendering(_ source: String) async -> FormulaRenderPreparation {
        await Task.detached(priority: .userInitiated) {
            guard !source.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                  source.utf16.count <= maximumSourceUnits,
                  !containsExcludedFormulaCommand(source), !formulaExceedsNestingLimit(source),
                  !formulaContainsUnsupportedLiteral(source) else {
                return FormulaRenderPreparation(isSupported: false, renderModel: nil)
            }
            let parser = MTMathListBuilder(string: source)
            guard let list = parser.build(), parser.error == nil,
                  let model = list.copy() as? MTMathList else {
                return FormulaRenderPreparation(isSupported: false, renderModel: nil)
            }
            return FormulaRenderPreparation(isSupported: true, renderModel: model)
        }.value
    }
}

struct NativeFormulaService: FormulaService {
    func supports(_ source: String) async -> Bool { await NativeFormulaValidator.supports(source) }
    func prepareForRendering(_ source: String) async -> FormulaRenderPreparation {
        await NativeFormulaValidator.prepareForRendering(source)
    }
    func payload(source: String, original: String?) throws -> String {
        try NativeFormulaValidator.payload(source: source, original: original)
    }
}
