import Foundation

/// Per-install identifier sent with archive requests. It is not a credential and is created once, then kept.
struct DeviceIdentifierStore: Sendable {
    static let key = "notes.device_identifier"

    let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    func deviceID() -> String {
        if let existing = defaults.string(forKey: Self.key), !existing.isEmpty { return existing }
        let created = "ios-\(UUID().uuidString)"
        defaults.set(created, forKey: Self.key)
        return created
    }
}
