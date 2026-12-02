import Foundation

/// Failure to read a shared JSON scenario from `sharedContracts/test-scenarios`.
enum SharedScenarioError: Error, CustomStringConvertible {
    case missingFile(String)
    case malformed(String)
    case missingCase(scenario: String, id: String)

    var description: String {
        switch self {
        case .missingFile(let name): "shared scenario file is missing: \(name)"
        case .malformed(let name): "shared scenario file is not a JSON object: \(name)"
        case .missingCase(let scenario, let id): "shared scenario \(scenario) has no case \(id)"
        }
    }
}

/// One shared JSON scenario. Scenarios are the cross-platform contract: they live in the repository, never in code.
struct SharedScenario {
    let name: String
    let json: [String: Any]

    /// Reads `sharedContracts/test-scenarios/<name>` relative to this source file (ios/<target>/<file>.swift).
    static func load(_ name: String, file: StaticString = #filePath) throws -> SharedScenario {
        let url = URL(fileURLWithPath: String(describing: file))
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("sharedContracts/test-scenarios", isDirectory: true)
            .appendingPathComponent(name)
        guard FileManager.default.fileExists(atPath: url.path) else { throw SharedScenarioError.missingFile(name) }
        let data = try Data(contentsOf: url)
        guard let object = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw SharedScenarioError.malformed(name)
        }
        return SharedScenario(name: name, json: object)
    }

    /// The case object for `id`. Accepts both shapes used in `sharedContracts/test-scenarios`: a `cases` array with
    /// an `id` per element, or a `cases` object keyed by case name.
    func caseNamed(_ id: String) throws -> [String: Any] {
        if let cases = json["cases"] as? [[String: Any]],
           let match = cases.first(where: { $0["id"] as? String == id }) {
            return match
        }
        if let cases = json["cases"] as? [String: Any], let match = cases[id] as? [String: Any] {
            return match
        }
        throw SharedScenarioError.missingCase(scenario: name, id: id)
    }

    /// The scenario's top-level `id` (the file identity), checked by tests that consume the file without a case.
    func requireScenarioID(_ expected: String) throws {
        guard json["id"] as? String == expected else {
            throw SharedScenarioError.malformed(name)
        }
    }
}
