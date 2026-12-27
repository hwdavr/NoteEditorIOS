import Foundation
import os

struct ThemeStore: ThemeStoring {
    private static let key = "app_theme"
    private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    /// `system` when nothing is saved or what is saved cannot be read (settings-tab#AC-018).
    var choice: ThemeChoice {
        guard let saved = defaults.object(forKey: Self.key) else { return .system }
        if let choice = (saved as? String).flatMap(ThemeChoice.init(rawValue:)) { return choice }
        Logger(subsystem: Bundle.main.bundleIdentifier ?? "NotesTakingAppiOS", category: "theme")
            .error("the saved theme cannot be read; the device setting is followed")
        return .system
    }

    func save(_ choice: ThemeChoice) {
        defaults.set(choice.rawValue, forKey: Self.key)
    }

    /// Forgets the choice, so a UI test starts with none saved.
    func reset() {
        defaults.removeObject(forKey: Self.key)
    }
}
