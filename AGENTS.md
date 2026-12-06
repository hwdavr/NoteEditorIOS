# AGENTS.md — iOS
Platform index. Read the common `AGENTS.md` (mobile-harness-engineering root) first; this adds only iOS specifics.

**Stack**: SwiftUI · SwiftData · URLSession · Swift Testing · XCTest · XCUITest · Xcode 16+ · iOS 18+. Sources `NotesTakingAppiOS/`, project `NotesTakingAppiOS.xcodeproj`. UI review captures: Swiftshot 1.0+ (`brew install lukasanda/tap/swiftshot`, Apple silicon) renders named `#Preview`s without booting a simulator (`ui-verification`).

**Load**: L1 rule `ARCH`; UI work rule `SUI`; SEC triggers rule `SEC` (resolve IDs with the common `.agents/project-rules.yml`). This repo's `.agents/` (`ios-*` skills, `ui-verification`, `security-and-hardening`) holds the iOS detail; `harness/scripts/` + `harness/ast-checker/` hold the iOS source-rule gates; `harness/platform_adapter.py` feeds the common workflow gates (`--platform ios`). Gates that need common scripts or the shared product docs find them via `harness/scripts/harness-common.sh`; Swift test evidence is checked by `swift_contract_checker.py`.

**Concrete APIs**: secrets `Config/Secrets.xcconfig` (untracked) via `Info.plist`; strings `String(localized:)` / String Catalog; test IDs `accessibilityIdentifier`; approval needed for `// swiftlint:disable`, `@preconcurrency import`, `#if DEBUG` workarounds.

## Commands — from this repo root
```bash
xcodebuild -project NotesTakingAppiOS.xcodeproj -scheme NotesTakingAppiOS -destination 'platform=iOS Simulator,name=iPhone 16e' -derivedDataPath Build test -enableCodeCoverage YES
swiftlint && bash harness/scripts/check-full-source-rules.sh
bash harness/scripts/check-coverage.sh "$(find Build/Logs/Test -maxdepth 1 -name '*.xcresult' -print -quit)"
swiftshot run --project NotesTakingAppiOS.xcodeproj --scheme NotesTakingAppiOS --devices "<device>" --previews "<state-id>" --output Build/ui-review
```
