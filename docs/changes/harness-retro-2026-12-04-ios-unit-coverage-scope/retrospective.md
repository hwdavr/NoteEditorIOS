# Retrospective — iOS unit-coverage scope

## Incident

The Home change's iOS coverage gate measured all app-target lines, including SwiftUI screens and UI-only support, even though the approved test plan marks UI screens excluded from the unit-coverage target. A complete unit-test-target run passed 41 tests but the unfiltered product target measured 975/2,334 lines (41.77%). The feature plan's non-UI classes were already well covered, but the aggregate metric was dominated by source that unit tests are not meant to measure.

The iOS test and review guidance also passed `--exclude-target SwiftMath`. The current `.xcresult` has no such target; the checker correctly rejected the nonexistent target.

## Classification and root cause

**HARNESS_ENVIRONMENT** — `ios/harness/scripts/check-coverage.sh` aggregated all files from the app target, while the authoritative iOS TEST rule described SwiftUI Views as excluded. The target-exclusion argument was stale and referred to a target absent from current results.

## Invariant

The iOS unit-coverage denominator includes production logic and ViewModels; it excludes SwiftUI views, DesignSystem rendering components, review previews, and UI-test-only app composition, and fails if one of those expected source groups disappears from the coverage report.

## Harness change

- `ios/harness/scripts/check-coverage.sh` filters the declared source paths before calculating overall, target, and per-file coverage, reports the exclusions, and still validates explicit third-party target exclusions. The DesignSystem group is included so reusable SwiftUI views such as `StatusProgressView` stay outside the unit-test denominator.
- `ios/harness/scripts/tests/coverage-contract-test.sh` proves excluded UI files do not lower unit coverage, excluded files cannot receive a unit `--min-file` requirement, and an explicitly requested missing target still fails.
- Updated the approved files `ios/.agents/skills/ios-testing/SKILL.md`, `ios/.agents/skills/ios-code-review/SKILL.md`, and `ios/.agents/rules/testing-strategy.md` to use the default source scope and remove the stale `SwiftMath` target flag. The user approved this exact file list on 2026-12-04.

## Verification

- `bash -n ios/harness/scripts/check-coverage.sh` and `bash -n ios/harness/scripts/tests/coverage-contract-test.sh` — exit 0.
- `bash ios/harness/scripts/tests/coverage-contract-test.sh` — exit 0; fixture result is 70.00% (14/20) after its 4 UI/design-system/review/test-support files are excluded; the contract also rejects per-file thresholds for excluded source.
- `bash harness/scripts/tests/rule-applicability-contract-test.sh` — exit 0.
- `bash harness/scripts/check-feature-lifecycle.sh` — exit 0.
- `git diff --check` and `git -C ios diff --check` — exit 0.
- iOS unit-test target command: `xcodebuild -project NotesTakingAppiOS.xcodeproj -scheme NotesTakingAppiOS -destination 'platform=iOS Simulator,name=iPhone 16' -derivedDataPath Build test -enableCodeCoverage YES -only-testing:NotesTakingAppiOSTests` — exit 0; 41 tests in 5 suites passed. Result: `ios/Build/Logs/Test/Test-NotesTakingAppiOS-2026.12.04_22-35-14-+0800.xcresult`.
- `bash ios/harness/scripts/check-coverage.sh Build/Logs/Test/Test-NotesTakingAppiOS-2026.12.04_22-35-14-+0800.xcresult --exclude-target Auth0 --min-file HomeViewModel.swift=90 --min-file DefaultNoteTitleRepository.swift=90` — exit 0; **80.82% (628/777)** with 13 UI/design-system/review/test-support files excluded and the observed third-party Auth0 target excluded. Evidence: `.scratch/2026-12-04-home-recent-previews/evidence/ios-unit-coverage-gate.log`, with 98.48% for `HomeViewModel.swift` and 91.67% for `DefaultNoteTitleRepository.swift`.

## Routed item and remaining risk

The iOS Test stage remains blocked by the existing replacement-install test, which requires two same-identity signed app builds that are not configured. This retrospective does not mark that UI journey as passing. The source-path filter is intentionally fail-loud if the app layout changes and a configured exclusion no longer matches.

No application behavior changed in this harness repair. The Home unit-test implementation is summarized separately in `.scratch/2026-12-04-home-recent-previews/evidence/unit-coverage-update.md`.
