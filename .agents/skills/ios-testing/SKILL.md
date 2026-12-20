---
name: ios-testing
description: Implement unit, integration, and UI tests according to the test plan.
---

# Skill — iOS Testing

## Purpose
After implementation, write or complete all approved tests and mechanically verify they pass.
This stage **generates** — it does not evaluate quality. That is the Test Review stage's job.

Feature and enhancement workflows implement approved behavior before invoking this skill. Bug-fix
RED reproduction belongs to the common bug-fixing skill's Bug Reproduction stage; this skill only
completes and verifies the planned tests GREEN.

---

## Load

**At a new session, load L1:**
- rule `TEST` is auto-loaded as a system rule — do not re-read

**Then load only the selected test-layer guidance:**
- rule `TEST-PRACTICES` for test structure, doubles, reliability, and assertion quality
- `skills/ios-unit-test/SKILL.md` for unit or integration coverage
- `skills/ios-ui-test/SKILL.md` for UI, navigation, visual, or platform-bound coverage
- rule `RUNTIME-EVIDENCE` only for UI, navigation, visual, platform, or runtime claims
- `skills/shared-json-scenarios/SKILL.md` only when an API endpoint or shared fixture is in scope
- rule `SEC` when the test covers a security boundary; use its
  required real-runtime boundary evidence and fail loudly when the runtime is unavailable

**Plan**:
- Sliced lane: the plan's Verification Strategy (approved layers per AC) and the slice's `### Tests` in `summary.md`, which this stage writes; bug fix: the Fix Plan's `## Verification` in `$FEATURE_DIR/implementation-plan.md` (what to prove, approved), with the tests written in `summary.md` `## Tests`, which this stage writes
- `$FEATURE_DIR/implementation-plan.md` — approved Rule Applicability decisions and triggers

**Sliced lane** (`sliced-lane-generator`):
- From the common harness root, run `bash harness/scripts/print-context-index.sh --platform ios --feature-dir "$FEATURE_DIR" --slice "$FEATURE_ID"`.
- Read only the selected slice's Acceptance Coverage rows and `## Slices` row. Read the summary only for prior evidence, blockers, and handoff decisions.

---

## Execute

### 1. Execute Planned Tests
For a bug fix, write `summary.md` `## Tests` (reproduction test first) for what the plan's
`## Verification` names, and read the Rule Applicability matrix in `implementation-plan.md`. For the sliced lane, write the slice's `### Tests` table in its
`summary.md` section ([summary template](../../../../harness/templates/summary-template.md)): one primary
test per In scope `AC-###` the plan's Acceptance Coverage gives the slice, at the named layer; then
implement it, tagged with what it covers instead of naming it in the row
(`harness/scripts/lib/test_tags.py`). A legacy workspace uses its
`test-plan.md` rows and `feature_list.json` entry. When the slice's Journey required is Yes,
implement the named acceptance-test owner as a production-entry journey with the declared
actions, return boundary, and visible post-return assertion. Map every `Required` rule
to a test, static check, or explicit review evidence. Preserve the rationale for
non-applicable/exception rows; do not invent analytics or logging tests without a trigger.

### 2. Unit tests (`NotesTakingAppiOSTests/`)
Write unit tests for all new or modified use cases, ViewModels, mappers, and formatters.
Follow `skills/ios-unit-test/SKILL.md` for framework, naming, and coverage rules.

### 3. Integration tests (`NotesTakingAppiOSTests/` or `NotesTakingAppiOSUITests/` loopback boundary)
Write integration tests if an API is involved. Test success, 4xx, 5xx, malformed payload, timeout, and unknown enum fallback per endpoint.
Follow `skills/ios-integration-test/SKILL.md` — use shared JSON scenarios, do not inline mock data. When the test
target owns a loopback server, start it before `XCUIApplication.launch()`, drive the shipped `URLSession` client,
assert redacted request receipts and decoded results, and fail if the listener or endpoint setup is unavailable.

### 4. UI tests (`NotesTakingAppiOSUITests/`)
Write UI tests only when simulator runtime or real UI rendering is required.
Follow `skills/ios-ui-test/SKILL.md` — use `accessibilityIdentifier`, not static text; no `sleep()`.

### 5. Run and record results
Run changed cases while iterating and isolate a timed-out case with a method selector before repeating
its suite. Reuse one build per source and build configuration. Run the approved test and regression
sets on the final revision.

```bash
set -euo pipefail
destination="platform=iOS Simulator,id=${SIMULATOR_UDID:?Set the simulator UDID}"
test_args=(-project NotesTakingAppiOS.xcodeproj -scheme NotesTakingAppiOS -destination "$destination" -derivedDataPath Build)
python3 harness/scripts/check-test-simulator.py "$destination"
xcodebuild build-for-testing "${test_args[@]}"
xcodebuild test-without-building "${test_args[@]}" \
  -only-testing:"${UI_TEST_SELECTOR:?Set Target/Class or Target/Class/method}" \
  -test-timeouts-enabled YES -default-test-execution-time-allowance 180 \
  -maximum-test-execution-time-allowance 180 -resultBundlePath "${UI_RESULT_BUNDLE:?Set a unique result path}"

xcodebuild test "${test_args[@]}" -only-testing:NotesTakingAppiOSTests \
  -enableCodeCoverage YES -resultBundlePath "${UNIT_RESULT_BUNDLE:?Set a unique result path}"
bash harness/scripts/check-coverage.sh "$UNIT_RESULT_BUNDLE"
```

Start with a 180-second per-test allowance for focused UI debugging and adjust to observed test
durations. Give the wrapper a separate whole-command deadline sized for the selected tests and
simulator startup. A timeout fails the run. Retain its log and any partial result bundle for diagnosis.
For tests with a declared motion state, use the wrapper to set, verify and restore that state on the
selected simulator.

The checker excludes SwiftUI views, DesignSystem rendering components, review previews, and UI-test-only app
composition from unit-test coverage by default. Keep the explicit `--exclude-target` option for a third-party target only when that target appears in the
`.xcresult` report.

Keep the final runs' `.xcresult` (`-resultBundlePath`, or a copy) in
`$FEATURE_DIR/evidence/test-results/ios/`: the gates find each tagged test's result there.
Record the exact command and selectors, simulator UDID, required motion state, elapsed time, exit
code, test count, result path and applicable coverage percentage in the stage evidence. Link verbose
logs and reports from the summary.

For the harness workflow, after writing tests and before leaving this stage, run the
acceptance-test traceability checker (a common gate) in evaluation mode from the common harness root:
```bash
bash harness/scripts/check-acceptance-test-traceability.sh --platform ios "$FEATURE_DIR" --evaluate "$FEATURE_ID"
```
The gate requires every selected acceptance Test ID to have a tagged test in its layer. A shared
scenario declared by that Test ID must be referenced from that test. For a required production
journey, also run `bash harness/scripts/check-journey-test-contract.sh --platform ios` with the
tagged test's file, method, and the production entry point; the source checker must find the real navigation,
gestures, return boundary, and visible post-return assertion.

---

## Output

New or updated test files.
New or updated shared JSON scenarios in `sharedContracts/test-scenarios/`.

Bug fix: the `bug-fixing testing` gate records the Testing stage when it passes. Sliced lane: record `python3 harness/scripts/record-stage.py "$FEATURE_DIR" --stage Test --slice <feature_id> --platform ios -- <the traceability check>`. Write the test count and coverage in `$FEATURE_DIR/summary.md` (the slice's `## Slice <ID>` section in the sliced lane); never edit the Stage Progress table.

---

## Done When

**This stage is complete when all of the following are true — all must be mechanically verifiable:**
- [ ] Every required `xcodebuild test` or `test-without-building` invocation exits 0
- [ ] Coverage gate passes: overall project-owned coverage ≥ 80%, new classes ≥ 90% (via `harness/scripts/check-coverage.sh` and `--min-file` thresholds)
- [ ] Total test count `> 0` (not `0/0` — this is a gate failure)
- [ ] At least one integration test per new or changed API endpoint (when API is in scope), owned by the lowest useful target; a UI-test loopback boundary is valid when the real app process is part of the claim
- [ ] Shared JSON scenarios used — no inline mock response data in test files (when API is in scope)
- [ ] UI tests pass (if added)
- [ ] Every `Required` Rule Applicability row from the canonical specification has the planned verification evidence
- [ ] Harness workflow: acceptance-test traceability gate passes for the selected slice

**APPROVED →** Return to the active workflow file and proceed to the next stage defined there.

**REVISION REQUIRED →**
- If `total_tests == 0` → return to the Testing stage, add missing tests
- If coverage < 80% → return to the Testing stage, add missing unit tests
- If test failures exist → fix the failing tests (which may require fixing application code)
- If a compilation error was introduced → return to the stage that caused it

**Iteration cap:** 2 rounds of test revision. If still failing, surface the specific failure to the user.
