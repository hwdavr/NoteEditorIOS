import Observation

/// The theme choice and whether its choices are open.
@MainActor
@Observable
final class ThemeViewModel {
    private(set) var choice: ThemeChoice
    private(set) var choosing = false
    private let store: ThemeStoring

    init(store: ThemeStoring) {
        self.store = store
        choice = store.choice
    }

    func openChoices() {
        choosing = true
    }

    func dismissChoices() {
        choosing = false
    }

    func choose(_ choice: ThemeChoice) {
        store.save(choice)
        self.choice = choice
        choosing = false
    }
}
