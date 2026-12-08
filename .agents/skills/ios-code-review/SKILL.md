---
name: ios-code-review
description: Review iOS code for architecture, correctness, SwiftUI patterns, and maintainability.
---

# Skill — iOS Code Review

## Purpose

Independently review implementation correctness, architecture, security, maintainability, and
static quality after Test Review. The canonical report structure and per-rule checklist live in the
`# Code Review` part of `harness/templates/review-template.md`; do not reproduce them in this skill.

## Load

- L1 rules already loaded for the session; do not reload them.
- `skills/code-review-and-quality/SKILL.md` and `skills/ios-code-quality-checks/SKILL.md`.
- `harness/templates/review-template.md` (`# Code Review` part) and `gates/review-checklist.md`.
- The approved Rule Applicability matrix — in `intent.md` (fast, standard) or `implementation-plan.md`
  (rigorous) — and exact conditional rule paths selected from it.
- rule `TEST-PRACTICES`; add rule `RUNTIME-EVIDENCE` when a runtime claim is in
  scope.
- rule `SEC` only when the approved scope or diff touches a security boundary.
- The active diff, merge base/reviewed commit, changed production files, and mapped tests.
- Fast or standard baseline: `$CHANGE_DIR/intent.md`, its `specs/` deltas or cited `AC-###`, any
  `UI_contract.md`, and the test review.
- Bug-fix baseline: `implementation-plan.md` (Root Cause & Reproduction, `## Verification`),
  `summary.md` (`## Tests`, `## Test Evidence`), and the `review.md` Test Review part.
- Sliced-lane baseline: `intent.md`, `specs/` deltas, `implementation-plan.md` (the slice's `## Slices`
  row and Acceptance Coverage), its `tasks.md` section, its `summary.md` slice section, and the
  `review.md` Test Review part.

## Execute

### 1. Establish scope and evidence provenance

Record the current commit, merge base or reviewed baseline, and changed files. Distinguish fresh
commands from recorded stage evidence, stale results, planned tasks, and skipped checks. A
pre-existing failure remains a failed global gate; classification does not turn it green.

### 2. Rule Applicability Reconciliation

Reconcile ARCH, IMPL, TEST, SUI, L10N, NAV, API, OBS, ANL, and SEC against the submitted diff. Load and
apply each Required or excepted rule. If the diff triggers a rule marked Not applicable, load it
and record a blocking planning defect. An exception without cited user approval is blocking.

For `SEC: Required` or an exception, require the approved trust-boundary and real-runtime evidence;
unavailable required evidence remains failed or blocked.

### 3. Run mechanical gates

```bash
xcodebuild -project NotesTakingAppiOS.xcodeproj -scheme NotesTakingAppiOS -destination 'platform=iOS Simulator,name=iPhone 16e' build
swiftlint
bash harness/scripts/check-full-source-rules.sh
xcodebuild -project NotesTakingAppiOS.xcodeproj -scheme NotesTakingAppiOS -destination 'platform=iOS Simulator,name=iPhone 16e' -derivedDataPath Build test -enableCodeCoverage YES
bash harness/scripts/check-coverage.sh "$(find Build/Logs/Test -maxdepth 1 -type d -name '*.xcresult' -print -quit)"
```

Fast/standard: also `bash harness/scripts/check-quick-change.sh --platform ios "$CHANGE_DIR"` (common root).

The coverage checker applies the shared TEST rule's non-UI unit-coverage scope by default, excluding SwiftUI views,
DesignSystem rendering components, review previews, and UI-test-only app composition. Add an explicit target
exclusion only for a third-party target present in the `.xcresult` report.

The full-source bundle is mandatory and scans all production and test sources. Record command,
exit code, commit, evidence path, and actionable failure details. Reuse a previous successful
result only when `bash harness/scripts/check-evidence-receipt.sh ...` accepts all fingerprints.

### 4. Trace requirements to production

Complete the template's Requirement-to-Production and State Completion tables for every FR, AC,
and edge case. Trace each input through state, Task/async boundary, cleanup, and final observable
result. Verify completion methods have reachable production call sites; test-only invocation does
not prove production wiring.

Treat placeholders, no-op handlers, unreachable branches, stale flags, ignored callback results,
missing cleanup, and unimplemented completion paths as `REVISION REQUIRED`.

### 5. Review applicable rules

Use the canonical template rows. Automated checker results prove mechanically
detectable rules; review semantic concerns only when the diff introduces their
trigger:

- Architecture: business-logic ownership, layer boundaries, state/event design,
  mapping placement, and DI scope/lifetime.
- Implementation: every reachable production branch implements the requirement; no placeholder,
  dummy, suppression, or no-op path is accepted without explicit documented approval.
- SwiftUI/localization: apply only when UI or user-visible copy is triggered; reconcile scripted,
  evaluator, and human-owned rows in the report.
- Navigation/API/observability/analytics: apply only when Required, excepted, or triggered by the
  diff; otherwise record the approved N/A rationale.
- Security/release: audit secrets, sensitive/user-generated logging, untrusted inputs, Keychain,
  ATS, WKWebView boundaries, compatibility, and required runtime proof when triggered.

Every loaded rule receives a report result; do not invent a per-rule approval checklist.

### 6. Verify UI/runtime claims conditionally

Run UI verification when the slice says `affects_ui`, or when the diff changes a SwiftUI View despite
that flag. Record a planning defect for the mismatch and continue verification. When visual
verification is required, run every declared visual command and validator; require the approved
conformance review per state (Swiftshot review capture at the Viewport, passing structural check,
registered components, user approval) and attributed-string run assertions for rich-text appearance
claims. No screenshot golden or pixel-similarity score is evidence.

For UI changes without a visual owner, run the mapped automated acceptance tests and name the
slice that owns final visual verification. Do not capture an unrelated screen.

## Output

Fill the `# Code Review` part of `harness/templates/review-template.md` completely, except where noted:

- Standard: where the review goes and how it is labelled follow `standard-change` (Completion
  checklist, Review); a review by the implementing agent is always self-review.
- Independent review, every mode: the `# Code Review` part of `review.md` in the workspace
  ([`review-template.md`](../../../../harness/templates/review-template.md)).

## Done When

- All mandatory mechanical gates exit 0 or the verdict is non-passing.
- Rule Applicability Reconciliation and every applicable template section are complete.
- Every FR, AC, edge case, state transition, callback, cleanup, and asynchronous completion path
  has reachable production evidence.
- Required UI, visual, platform, and security evidence is source-fed and passes its validator.
- No non-zero, skipped, unavailable, fake-only, or stale result is labelled passing.
- The verdict is evidence-based and unscored (no open blocking finding; non-blocking ones listed);
  human-owned rows remain explicit.

Return to the active workflow only when required rows and gates pass. Rigorous: route
implementation defects to Implementation, evidence gaps to Testing. Fast/standard: fix, rerun.
