import Foundation
import Testing
import UIKit
@testable import NotesTakingAppiOS

@MainActor
struct ThemeChoiceTests {
    private let defaults: UserDefaults

    init() throws {
        let suite = "theme-tests-\(UUID().uuidString)"
        defaults = try #require(UserDefaults(suiteName: suite))
        defaults.removePersistentDomain(forName: suite)
    }

    // settings-tab#AC-018
    @Test func systemIsInEffectWhenNoChoiceIsSavedOrItCannotBeRead() {
        #expect(ThemeStore(defaults: defaults).choice == .system)
        defaults.set("sepia", forKey: "app_theme")
        #expect(ThemeStore(defaults: defaults).choice == .system)
        defaults.set(3, forKey: "app_theme")
        #expect(ThemeStore(defaults: defaults).choice == .system)
    }

    // settings-tab#AC-020
    @Test func aSavedChoiceIsReadByTheNextStart() {
        for choice in ThemeChoice.allCases {
            ThemeStore(defaults: defaults).save(choice)
            #expect(ThemeViewModel(store: ThemeStore(defaults: defaults)).choice == choice)
        }
        ThemeStore(defaults: defaults).reset()
        #expect(ThemeStore(defaults: defaults).choice == .system)
    }

    // settings-tab#AC-019
    @Test func theWindowIsHeldInLightOrDarkAndLeftToTheDeviceForSystem() {
        let window = UIWindow()
        let view = WindowThemeView()
        view.style = ThemeChoice.dark.interfaceStyle
        window.addSubview(view)
        #expect(window.overrideUserInterfaceStyle == .dark)
        view.style = ThemeChoice.light.interfaceStyle
        #expect(window.overrideUserInterfaceStyle == .light)
        view.style = ThemeChoice.system.interfaceStyle
        #expect(window.overrideUserInterfaceStyle == .unspecified)
    }

    // settings-tab#AC-016 settings-tab#AC-017
    @Test func leavingTheChoicesKeepsTheChoiceAndPickingOneSavesIt() {
        let model = ThemeViewModel(store: ThemeStore(defaults: defaults))
        model.openChoices()
        #expect(model.choosing)
        model.dismissChoices()
        #expect(!model.choosing)
        #expect(model.choice == .system)
        #expect(defaults.object(forKey: "app_theme") == nil)

        model.openChoices()
        model.choose(.dark)
        #expect(!model.choosing)
        #expect(model.choice == .dark)
        #expect(defaults.string(forKey: "app_theme") == "dark")
    }
}
