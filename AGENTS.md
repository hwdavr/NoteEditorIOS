# AGENTS.md — iOS
Platform index. Read the common `AGENTS.md` (mobile-harness-engineering root) first; this adds only iOS specifics.

**Stack**: SwiftUI · SwiftData · URLSession · Swift Testing · XCTest · XCUITest · Xcode 16+ · iOS 18+. Sources `NotesTakingAppiOS/`, project `NotesTakingAppiOS.xcodeproj`.

**Load**: L1 `.agents/rules/ios-architecture.md`; UI work `swiftui-rules.md`; SEC triggers `ios-security.md`. This repo's `.agents/` (`ios-*` skills, `ui-verification`, `security-and-hardening`, `android-to-ios-ui-migration`, workflow `android-to-ios-migration.md`) holds the iOS detail; `harness/scripts/` + `harness/ast-checker/` hold the iOS gates. Gates that need common scripts or the shared product docs find them via `harness/scripts/harness-common.sh`; Swift test evidence is checked by `swift_contract_checker.py`.

**Concrete APIs**: secrets `Config/Secrets.xcconfig` (untracked) via `Info.plist`; strings `String(localized:)` / String Catalog; test IDs `accessibilityIdentifier`; approval needed for `// swiftlint:disable`, `@preconcurrency import`, `#if DEBUG` workarounds.

## Commands — from this repo root
```bash
xcodebuild -project NotesTakingAppiOS.xcodeproj -scheme NotesTakingAppiOS -destination 'platform=iOS Simulator,name=iPhone 16' -derivedDataPath Build test -enableCodeCoverage YES
swiftlint && bash harness/scripts/check-full-source-rules.sh
bash harness/scripts/check-coverage.sh "$(find Build/Logs/Test -maxdepth 1 -name '*.xcresult' -print -quit)"
```
