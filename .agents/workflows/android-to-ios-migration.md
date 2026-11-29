---
description: Migrate Android behavior, logic, and UI interactions to iOS with verified parity, on the common harness artifacts.
---

# Workflow: Android → iOS Migration

## When to use
- Porting an Android feature's behavior from `android/NoteEditorAndroid/` to the iOS app: ViewModels, use
  cases, repository behavior, screen interactions, loading/empty/error states, navigation, visible controls.
- Preserving the iOS architecture (`View → ViewModel → Domain ← Data`) and the shared design system.
- For any affected SwiftUI screen, also invoke `android-to-ios-ui-migration` and verify interactions/states.
- Not for API contract changes (`api-contract-update`) or new behavior with no Android source
  (common `harness-planning`).

## Core Principles

- **Android source is the behavior authority.** Every Android class/method affecting the feature is read and
  mapped; iOS architecture rules constrain how the behavior is re-implemented.
- **Parity tests before production code.** Migrated tests encode Android-parity behavior and must be RED
  against the current iOS API before implementation starts.
- **Common artifacts.** One dated workspace in the common harness, `.scratch/<YYYY-MM-DD>-<feature-id>/`,
  with the common `intent.md`, `design.md`, `specs/` deltas, `implementation-plan.md`, `test-plan.md`
  (+ `tasks.md`, `feature_list.json` in the sliced lane), plus the migration's `android_logic_map.md`.
- **Clarify before specifying.** Ask every material open question before writing the spec.
- **Every stage gate must pass before advancing**; gates run from this app's root on the absolute workspace path.

Pipeline: Android Behavior Analysis → Specify (common `harness-planning`) → [User Approval] → Plan & Analyze
(common) → [User Approval] → Parity Tests (RED) → Implementation (GREEN) → Testing & UI Verification →
Code Quality Fix → Product Document Update.

---

## Stage Execution

### Stage 1 — Android Behavior Analysis
Create the workspace and its Harness Feature Tracker row (Notes: `iOS — Android migration`). Load the Android
sources for the feature (ViewModels, repositories, DAOs/contracts, UI models, screens, callbacks, navigation,
loading/refresh, action sheets), `sharedContracts/openapi.yaml`, and the L1 rules. If screens or visible
interactions are affected, **INVOKE** `android-to-ios-ui-migration`; do not classify the work as logic-only
merely because the ViewModel is the main surface.

Write `android_logic_map.md`: one table row per Android class/method/behavior with its source path (file +
line), iOS equivalent, parity decision (`exact port` / `platform adaptation` / `deferred` / `out of scope`),
and any data-layer or contract gap. Record every source-rendered UI component's presence separately from its
behavior; `deferred` describes action behavior and never authorizes removing a visible component.

Gate: `bash harness/scripts/check-stage-artifacts.sh android-to-ios-migration android-analysis "$FEATURE_DIR"`.

### Stage 2 — Specify ⛔ STOP
Ask the user every material open question (scope, repository wiring, fixture policy, navigation handoff,
data-layer gaps from Stage 1). Then run the common `harness-planning` Specify stage: `intent.md`, `specs/`
deltas with FR/AC IDs and Android-parity edge cases, and `design.md` only when visible UI changes (plus the
UX design and UI-contract stages for UI scope).

Gate: `check-stage-artifacts.sh harness-planning specify "$FEATURE_DIR"` (and `ui-contract` / `ux-design` for UI).
**STOP — obtain explicit scope approval.**

### Stage 3 — Plan & Analyze ⛔ STOP
Run the common `harness-planning` plan stage: `implementation-plan.md` (all ten Rule Applicability rows),
`test-plan.md`, and for the sliced lane `tasks.md` + `feature_list.json`. The plan maps every parity decision
in `android_logic_map.md` to files and change types, fixes the Stage 1 data-layer gaps explicitly, defines the
iOS API the parity tests target, and orders work tests-first. A `delete` of a source-rendered component must
cite the approved rationale.

Gate: `check-stage-artifacts.sh harness-planning analyze "$FEATURE_DIR"` and `… implementation-plan "$FEATURE_DIR"`.
**STOP — no tests or production code until the user approves the plan.**

### Stage 4 — Parity Tests (RED)
**INVOKE** `ios-testing` (and `ui-verification` for UI). Encode the Android behavior as tests before production
changes: Swift Testing unit tests for projections, validation, and state transitions; integration tests for
ViewModel + fake repository and data-layer fixes, backed by `sharedContracts/test-scenarios/`; XCUITests for
every mapped user-facing state and control, asserting presence separately from enabled/action behavior and
using stable `accessibilityIdentifier`s. Run `xcodebuild build-for-testing` / the selected tests and record
the RED result (failing assertions or a non-compiling target against the current API) in
`$FEATURE_DIR/evidence/red_parity_tests.txt`. Production code stays untouched.

### Stage 5 — Implementation (GREEN)
**INVOKE** `ios-implementation`: data-layer gap fixes, framework-free domain helpers, ViewModel projections
and actions (no data-layer imports), then UI that preserves semantic tokens, registered components, and
identifiers. Gate: `xcodebuild … build` passes and the parity tests turn GREEN.

### Stage 6 — Testing & UI Verification
Run the common single/sliced-lane Testing stage gates (`check-acceptance-test-traceability.sh`,
`check-stage-artifacts.sh <lane> testing`) and, for UI scope, the conformance review
(`check-visual-evidence-contract.sh "$FEATURE_DIR" --evaluate`). Coverage ≥ 80% overall, ≥ 90% new
ViewModel/domain logic (`check-coverage.sh` on the `.xcresult`).

### Stage 7 — Code Quality Fix
**INVOKE** `code-quality-fix`: `swiftlint` and `bash harness/scripts/check-full-source-rules.sh` exit 0.

### Stage 8 — Product Document Update
Run `archive-change.py` from the common root, update the tracker row, and record Android→iOS adaptations in
`summary.md` and, when reusable, `docs/knowledge/`.

## Rollback Routes

| Failure | Return to |
|---------|-----------|
| Open question or rejected scope | Specify |
| Plan rejection | Plan & Analyze |
| RED cannot be produced (tests pass against current API) | Android Behavior Analysis — the mapping or test target is wrong |
| Build failure | Implementation (GREEN) |
| Test failure or coverage gap | Testing (fix implementation, then re-test) |
| Quality violation | Code Quality Fix |
