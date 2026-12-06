---
trigger: always_on
---

# Testing Strategy Rules — iOS

iOS mechanics for split rule `TEST` (`.agents/project-rules.yml`, mobile-harness-engineering root): its common file owns the contract: execution intent, layer selection, coverage thresholds, feature and bug
policy, evidence invariants, and shared JSON scenarios. Read it first; this file adds only where and
how those layers run on iOS. Gates named here run from this app's root.

## Test layers

| Common layer | iOS layer | Location | Framework and naming |
|---|---|---|---|
| Unit | Unit tests | `NotesTakingAppiOSTests/` | Swift Testing (`@Test`, `#expect`); struct/class names end with `Tests` |
| Integration | Integration tests | `NotesTakingAppiOSTests/` | Swift Testing or XCTest with `async`/`await`; persistence uses a SwiftData in-memory store |
| Integration across the real app process | UI-test loopback boundary | `NotesTakingAppiOSUITests/` | Launch the shipped app and exercise the shipped `URLSession` transport against the loopback HTTP server |
| On-device UI | UI tests (XCUITest) | `NotesTakingAppiOSUITests/` | SwiftUI rendering, gestures, navigation, back-stack, lifecycle, iOS SDK behavior |

"Off-device" in the common rule means the unit-test host, without simulator services. Do not create
XCUITest classes merely to execute an ephemeral `exploratory-qa` request.

## Coverage

SwiftUI Views, their `DesignSystem` rendering components, review previews, and the app's UI-test-only composition
are excluded from unit coverage. They do not represent production logic measured by unit tests. Generate and check coverage with:

```bash
xcodebuild test -project NotesTakingAppiOS.xcodeproj -scheme NotesTakingAppiOS -destination 'platform=iOS Simulator,name=iPhone 16e' -derivedDataPath Build -enableCodeCoverage YES
xcrun xccov view --report --json Build/Logs/Test/*.xcresult
bash harness/scripts/check-coverage.sh "$(find Build/Logs/Test -maxdepth 1 -type d -name '*.xcresult' -print -quit)"
```
