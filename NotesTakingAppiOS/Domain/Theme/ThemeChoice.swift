/// The theme the user chose on this device; `system` follows the device's own setting (settings-tab#FR-007).
enum ThemeChoice: String, CaseIterable, Sendable {
    case light
    case dark
    case system
}

/// Keeps the theme choice on the device, apart from any account: signing out leaves it (settings-tab#AC-021).
protocol ThemeStoring {
    /// Read before the first frame, so it answers at once.
    var choice: ThemeChoice { get }
    func save(_ choice: ThemeChoice)
}
