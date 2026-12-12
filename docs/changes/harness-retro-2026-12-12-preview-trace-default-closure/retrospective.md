# Harness Retrospective — iOS preview helper tracing (2026-12-12)

## Incident

- **Trigger**: after the user approved eight refreshed iOS captures, the runtime visual contract
  rejected the `folders-tree-ready` screen-frame preview.
- **Observed evidence**: the named preview called `treeReviewPreview`, which reached the production
  `MainTabsScreen` through `FoldersReviewScene.content` and `reviewTabsContent`. The iOS tracer
  stopped at `reviewTabsContent` because it treated the default `onSignOut: {}` closure in that
  function's parameter list as the function body.
- **Affected stage**: UI conformance and Test, iOS, slice US-2.

## Classification

`HARNESS_ENVIRONMENT` — the screen-frame validator produced a false failure when tracing a valid
preview through a helper with a default closure parameter.

## Invariant

When tracing a Swift helper, the validator must skip the entire parameter list before locating the
function body, including nested function types and closure default values.

## Harness change

- `ios/harness/platform_adapter.py` now finds the matching closing parenthesis before scanning for
  the body brace.
- `harness/scripts/tests/platform/ios/ui-screen-frame-capture-contract-test.sh` adds a helper with a
  default closure; the valid production screen is accepted and a component-only replacement is
  rejected.
- No application source or UI behavior changed.

## Verification

- `bash harness/scripts/tests/platform/ios/ui-screen-frame-capture-contract-test.sh` — PASS.
- `bash harness/scripts/check-visual-evidence-contract.sh --platform ios .scratch/2026-12-12-jscpd-refactor --evaluate`
  — PASS; 9 complete screen-frame states and approved captures.
- The full iOS Code Quality Fix gate is recorded in the feature workspace's stage receipts.

## Remaining risk

The lightweight Swift source tracer handles balanced parentheses and braces; it is not a full Swift
parser. The contract test covers the closure-default pattern that triggered this incident.
