# CI Checks — iOS

## Purpose
The iOS platform checks that must pass before an iOS change is ready to merge. Sections 1–4 run from this
app's root. Sections 5–11 are the common workflow gates and their iOS contract tests: they live in the
mobile-harness-engineering `harness/scripts/` and run from that root with `--platform ios`; this app's
facts for them (test targets, `xcodebuild` selectors, the Swift source checker) are in
`harness/platform_adapter.py`. The other common checks (spec/plan consistency, lifecycle, evidence
receipts, instruction contracts) are in the common `.agents/gates/ci-checks.md`. App scripts that need the
shared product docs find them through `harness/scripts/harness-common.sh`.

---

## Required Checks

### 1. Build and tests
```bash
python3 harness/scripts/check-test-simulator.py 'platform=iOS Simulator,name=iPhone 16e'   # fails unless the simulator is 390 x 844 pt
xcodebuild -project NotesTakingAppiOS.xcodeproj -scheme NotesTakingAppiOS -destination 'platform=iOS Simulator,name=iPhone 16e' build
xcodebuild -project NotesTakingAppiOS.xcodeproj -scheme NotesTakingAppiOS -destination 'platform=iOS Simulator,name=iPhone 16e' -derivedDataPath Build test
```
**Must pass.** A failing build or test is a hard blocker; a skipped required test is not a pass.

### 2. Coverage
Measured from the unit-test target only; views, design system, previews and UI-test support are excluded by the checker.
```bash
xcodebuild -project NotesTakingAppiOS.xcodeproj -scheme NotesTakingAppiOS -destination 'platform=iOS Simulator,name=iPhone 16e' -derivedDataPath Build test -only-testing:NotesTakingAppiOSTests -enableCodeCoverage YES
bash harness/scripts/check-coverage.sh "$(find Build/Logs/Test -maxdepth 1 -name '*.xcresult' -print -quit)"
bash harness/scripts/tests/coverage-contract-test.sh
```
**Must pass:** 80% overall line coverage, 90% for new ViewModels and use cases.

### 3. SwiftLint
```bash
swiftlint
```
**Must pass.** Auto-fix with `swiftlint --fix`; never add `// swiftlint:disable` without approval.

### 4. Full Source Rules Bundle
```bash
bash harness/scripts/check-full-source-rules.sh
bash harness/scripts/tests/full-source-rules-contract-test.sh
```
**Must pass.** The required repository-wide source-rule gate: architecture, SwiftUI, localization, and
navigation rules (Swift AST checker in `harness/ast-checker/`), test-assertion quality, the UI-test HTTP
boundary, and the AI/WebView security evaluator with its negative-case contract. Individual checkers are
for diagnosis only.

### 5. Stage artifacts, dated workspaces, and the Rule Applicability Harness Contract
```bash
bash harness/scripts/tests/platform/ios/stage-artifacts-lanes-contract-test.sh
bash harness/scripts/tests/rule-applicability-contract-test.sh
python3 harness/scripts/tests/platform/ios/ux-design-stage-contract-test.py
bash harness/scripts/tests/platform/ios/bug-reproduction-stage-contract-test.sh
bash harness/scripts/tests/single-change-testing-stage-contract-test.sh
bash harness/scripts/tests/sliced-lane-generator-artifacts-contract-test.sh
bash harness/scripts/tests/platform/ios/project-doc-location-contract-test.sh
python3 harness/scripts/tests/qa-bug-handoff-contract-test.py
```
**Must pass.** `check-stage-artifacts.sh --platform ios <workflow> <stage> <.scratch workspace>` validates every common
workflow stage (harness-planning, sliced-lane generator, bug-fixing) for iOS.

### 6. Acceptance-test traceability
```bash
bash harness/scripts/check-acceptance-test-traceability.sh --platform ios "$FEATURE_DIR" --evaluate
bash harness/scripts/tests/platform/ios/acceptance-test-traceability-contract-test.sh
```
**Must pass** before a slice is marked tested or evaluated. Each acceptance Test ID maps to one declared
XCTest / Swift Testing method under `NotesTakingAppiOSTests/` or `NotesTakingAppiOSUITests/`, an
`xcodebuild test -only-testing:<Target>/<Class>[/<method>]` selector, its declared shared scenario(s), and
successful evidence. Bug fixes (`summary.md` `## Tests`) are checked by `check-single-lane-traceability.py`, which reads
passing evidence from the `.xcresult` (or a JUnit report converted from it).

### 7. Rendered output, production journeys, and IME boundary
```bash
bash harness/scripts/tests/platform/ios/rendered-output-contract-test.sh
bash harness/scripts/tests/platform/ios/journey-test-contract-test.sh
bash harness/scripts/tests/platform/ios/journey-planning-contract-test.sh
bash harness/scripts/tests/platform/ios/ime-state-boundary-contract-test.sh
bash harness/scripts/check-journey-planning-contract.sh --platform ios "$FEATURE_DIR"   # sliced-lane planning
```
**Must pass.** `swift_contract_checker.py` enforces the Swift source evidence: attributed-string run
assertions for rich-text claims; journeys that launch the shipped app, gesture, cross a return boundary,
and assert after returning; IME tests that drive `app.keyboards` and measure frames against the keyboard.

### 8. Evaluation/fix lifecycle and gate stops
```bash
bash harness/scripts/check-evaluation-fix-contract.sh --platform ios "$FEATURE_DIR" --evaluation
bash harness/scripts/tests/platform/ios/review-lifecycle-contract-test.sh
bash harness/scripts/tests/gate-failure-stop-contract-test.sh
```

### 9. Platform capability evidence (when a platform boundary is in scope)
```bash
bash harness/scripts/check-platform-evidence.sh --platform ios "$FEATURE_DIR" --evaluate
bash harness/scripts/tests/platform/ios/platform-evidence-contract-test.sh
```
**Must pass.** Real boundary tests are XCUITests run with `xcodebuild test -only-testing:NotesTakingAppiOSUITests/<Class>`;
fake-only tests and pending/skipped environments fail loudly.

### 10. UI conformance review (when the change has UI scope)
```bash
bash harness/scripts/check-visual-evidence-contract.sh --platform ios "$FEATURE_DIR" --planning   # at planning
bash harness/scripts/check-visual-evidence-contract.sh --platform ios "$FEATURE_DIR" --evaluate   # before passing
bash harness/scripts/check-keyboard-mockup-contract.sh --platform ios "$FEATURE_DIR"              # editable inputs
bash harness/scripts/tests/platform/ios/ui-contract-contract-test.sh
bash harness/scripts/tests/platform/ios/ui-screen-frame-capture-contract-test.sh
bash harness/scripts/tests/platform/ios/ui-verification-artifact-contract-test.sh
bash harness/scripts/tests/visual-evidence-contract-test.sh
bash ios/harness/scripts/tests/visual-comparison-contract-test.sh
bash harness/scripts/tests/platform/ios/keyboard-mockup-contract-test.sh
python3 ios/harness/scripts/tests/ui-comparison-contract-test.py   # needs Pillow
```
**Must pass.** Every `UI_contract.md` state needs a review capture at its Viewport (a Swiftshot render of
its named `#Preview` of the production screen; a keyboard-open state uses an XCUITest that launches the
shipped app, waits for the keyboard, and keeps a full-screen screenshot attachment), a passing structural check,
its components from the iOS Component Registry, and the user's approval. No screenshot golden or
pixel-similarity score is evidence.

### 11. Quick change (quick-change lane only)
```bash
bash harness/scripts/check-quick-change.sh --platform ios "$CHANGE_DIR"              # scope
bash harness/scripts/check-quick-change.sh --platform ios "$CHANGE_DIR" --complete   # close
bash harness/scripts/tests/platform/ios/quick-change-contract-test.sh
```
Run from the common harness root (or set `HARNESS_PROJECT_ROOT`): the diff is this app's repo, while the
change record in `$CHANGE_DIR` lives in the common harness.

## Conditional Checks

### UI tests (when UI or navigation changed)
```bash
python3 harness/scripts/check-test-simulator.py 'platform=iOS Simulator,name=iPhone 16e'   # fails unless the simulator is 390 x 844 pt
xcodebuild test -project NotesTakingAppiOS.xcodeproj -scheme NotesTakingAppiOS -destination 'platform=iOS Simulator,name=iPhone 16e' -only-testing:NotesTakingAppiOSUITests/<TestClass>
```
Run the classes for the changed screens and the affected journeys. Run a full UI suite only when there is a need, and only after the user approves that run.
The full run selects `-only-testing:NotesTakingAppiOSUITests`, or `check-journey-registry.sh --platform ios --run-all`
for every journey.

### Visual runtime preflight (when a feature uses a visual target)
```bash
bash harness/scripts/prepare-visual-runtime.sh --target <visual-target.json>
bash harness/scripts/tests/visual-runtime-contract-test.sh
```
