#!/usr/bin/env bash
# Contract test for check-quick-change.sh: valid quick changes of every kind pass; each out-of-lane case fails.
set -euo pipefail
. "$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)/harness-common.sh"

SCRIPT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)/check-quick-change.sh"
ARCHIVE="$HARNESS_COMMON_SCRIPTS/archive-change.py"
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT

fail() { echo "FAIL: $1" >&2; exit 1; }

# write_intent <dir> <status> <kind> <scenario> <entry-box> [tests-body]
write_intent() {
  mkdir -p "$1"
  local RA=""
  [ "$3" = behavior ] && RA="$RA_TABLE"
  [ "$3" = appearance ] && RA="$APPEARANCE_BLOCK"
  local tests="${6:-- \`EditorViewModelTest.rule\` — preserved behavior
  - GREEN: testDebugUnitTest → 12 passed}"
  cat > "$1/intent.md" <<MD
# qc-1 — tweak

**Lane**: quick-change
**Kind**: $3
**Status**: $2
**Input**: "tweak"

## Intent

Change the rule.

## Entry Check

- $5 Logic only
- [x] No new screen
- [x] Scenario rule
- [x] UI components
- [x] Bug reproduction
- [x] File limit
$RA
## Scenario Affected

$4

## Files

- \`NotesTakingAppiOS/ViewModels/EditorViewModel.swift\` — rule

## Tests

$tests

## Result

testDebugUnitTest exit 0, 12 tests
MD
}
RED_GREEN='- `EditorViewModelTest.rule` — AC-004
  - RED: testDebugUnitTest → 1 failed
  - GREEN: testDebugUnitTest → 12 passed'
OK="Approved — user, 2026-11-15"
RA_TABLE='
## Rule Applicability

| Rule ID | Decision | Reason |
|---|---|---|
| ARCH | Required | layers |
| IMPL | Required | branches |
| TEST | Required | tests |
| SUI | Required | screen edit |
| L10N | Required | copy |
| NAV | Not applicable — no route change | |
| API | Not applicable — no API | |
| OBS | Not applicable — no boundary | |
| ANL | Not applicable — analytics: none | |
| SEC | Not applicable — no security boundary | |

## Approach

- Repository sorts brushes; ViewModel exposes `sortOrder` in UiState
- Screen adds a toggle from the registered `SegmentedToggle`
'
APPEARANCE_BLOCK='
**Design source**: `UX/editor.fig` node `12:34` (default)

## Differences

| State | Element | Reference value | Current code value | File |
|---|---|---|---|---|
| default | toolbar gap | 16dp (`spacing.md`) | 12dp | `EditorScreen.swift` |
'
STRUCT_TESTS='- `EditorStructureTest.default` — structural check of tags
  - GREEN: testDebugUnitTest → 12 passed'
UI_TESTS='- `EditorViewModelTest.rule` — AC-004
  - RED: testDebugUnitTest → 1 failed
  - GREEN: testDebugUnitTest → 12 passed
- `EditorStructureTest.default` — structural check of tags'
added() { # <file> <n-requirements> <n-new-scenarios>
  { printf '# Drawing — delta\n\n## ADDED Requirements\n'
    local i j ac=10
    for ((i = 1; i <= $2; i++)); do
      printf '\n### Requirement: FR-02%s New\nThe app SHALL y.\n' "$i"
      for ((j = 0; j < $3; j++)); do printf '\n#### Scenario: AC-0%s new\n- **WHEN** c\n- **THEN** d\n' "$ac"; ac=$((ac + 1)); done
    done; } > "$1"
}

new_repo() { # <name> -> repo path with one base commit on main, working branch checked out
  local r="$TMP/$1"
  mkdir -p "$r/NotesTakingAppiOS/Views" "$r/NotesTakingAppiOS/ViewModels" "$r/NotesTakingAppiOS/Data" "$r/NotesTakingAppiOSTests" "$r/docs/product/requirements"
  git -C "$r" init -q -b main
  git -C "$r" config user.email t@t; git -C "$r" config user.name t
  echo "final class EditorViewModel" > "$r/NotesTakingAppiOS/ViewModels/EditorViewModel.swift"
  printf '# Drawing\n\n## Requirements\n\n### Requirement: FR-002 Brush\nThe app SHALL x.\n\n#### Scenario: AC-004 size\n- **WHEN** a\n- **THEN** b\n' \
    > "$r/docs/product/requirements/drawing.md"
  git -C "$r" add -A; git -C "$r" commit -qm base
  git -C "$r" checkout -qb work
  echo "$r"
}

expect_pass() { "$SCRIPT" "$@" >/dev/null 2>&1 || { "$SCRIPT" "$@" || true; fail "expected PASS: $*"; }; }
expect_fail() { # <pattern> <args...>
  local pat="$1"; shift
  local out
  if out="$("$SCRIPT" "$@" 2>&1)"; then fail "expected FAIL ($pat): $*"; fi
  printf '%s' "$out" | grep -q -- "$pat" || fail "wrong failure for $pat: $out"
}
delta() { # <file> <extra-scenarios...>
  { printf '# Drawing — delta\n\n## MODIFIED Requirements\n\n### Requirement: FR-002 Brush\nThe app SHALL x.\n\n#### Scenario: AC-004 size\n- **WHEN** a\n- **THEN** b\n'
    for ac in "${@:2}"; do printf '\n#### Scenario: %s extra\n- **WHEN** c\n- **THEN** d\n' "$ac"; done; } > "$1"
}

# 1. valid refactor passes scope, then completes with Archived + recorded self-check
R="$(new_repo ok)"; C="$R/.scratch/2026-11-15-qc-1"
echo "final class EditorViewModel { let x = 1 }" > "$R/NotesTakingAppiOS/ViewModels/EditorViewModel.swift"
echo "final class EditorViewModelTest" > "$R/NotesTakingAppiOSTests/EditorViewModelTest.swift"
write_intent "$C" "$OK" refactor "None — refactor" "[x]"
expect_pass "$C" --base main
expect_fail "Archived" "$C" --base main --complete
sed -i.bak 's/^\*\*Status\*\*:.*/**Status**: Archived — 2026-11-15/' "$C/intent.md"
expect_fail "Self-check" "$C" --base main --complete
printf 'Self-check: pass\n' >> "$C/intent.md"
expect_pass "$C" --base main --complete

# 2. record shape: draft, unchecked entry, missing lane marker, unknown kind
R="$(new_repo record)"; C="$R/.scratch/2026-11-15-qc-1"
write_intent "$C" "Draft" refactor "None — refactor" "[x]"
expect_fail "Approved or Archived" "$C" --base main
write_intent "$C" "$OK" refactor "None — refactor" "[ ]"
expect_fail "unchecked" "$C" --base main
write_intent "$C" "$OK" hotfix "None — refactor" "[x]"
expect_fail "Kind" "$C" --base main
write_intent "$C" "$OK" refactor "None — refactor" "[x]"
sed -i.bak '/^\*\*Lane\*\*/d' "$C/intent.md"
expect_fail "Lane" "$C" --base main

# 3. scope: resources, SwiftUI views, file cap
R="$(new_repo scope)"; C="$R/.scratch/2026-11-15-qc-1"
write_intent "$C" "$OK" refactor "None — refactor" "[x]"
echo "{}" > "$R/NotesTakingAppiOS/Localizable.xcstrings"
expect_fail "outside quick-change scope" "$C" --base main
rm -rf "$R/NotesTakingAppiOS/Localizable.xcstrings" "$R/NotesTakingAppiOS/Assets.xcassets"
printf 'struct Screen: View {\n    var body: some View { EmptyView() }\n}\n' > "$R/NotesTakingAppiOS/Views/Screen.swift"
expect_fail "contains a SwiftUI view" "$C" --base main
rm "$R/NotesTakingAppiOS/Views/Screen.swift"
for i in 1 2 3 4 5 6; do echo "final class U$i" > "$R/NotesTakingAppiOS/Views/U$i.swift"; done
expect_fail "limit 5" "$C" --base main

# 4. data-layer logic passes; DAO, entity, migration, Retrofit, and DTO changes fail
R="$(new_repo data)"; C="$R/.scratch/2026-11-15-qc-1"
write_intent "$C" "$OK" refactor "None — refactor" "[x]"
echo "final class PhotoRepository { func sorted() -> Int { 1 } }" > "$R/NotesTakingAppiOS/Data/PhotoRepository.swift"
expect_pass "$C" --base main
for code in '@Model final class Photo { var id = 0 }' 'enum PhotoSchemaV2: VersionedSchema {}' 'enum PhotoMigrationPlan: SchemaMigrationPlan {}' 'let request = URLRequest(url: endpoint)'; do
  printf '%s\n' "$code" > "$R/NotesTakingAppiOS/Data/Contract.swift"
  expect_fail "outside quick-change scope" "$C" --base main
done
rm "$R/NotesTakingAppiOS/Data/Contract.swift"
echo "struct PhotoDTO: Decodable { let id: Int }" > "$R/NotesTakingAppiOS/Data/PhotoDTO.swift"
expect_fail "DTO/API contract" "$C" --base main

# 5. behavior: one capability delta (<=1 ADDED requirement, MODIFIED allowed, <=3 new scenarios),
#    RED/GREEN recorded, ten Rule Applicability rows with NAV/API/SEC not Required
R="$(new_repo behavior)"; C="$R/.scratch/2026-11-15-qc-1"
write_intent "$C" "$OK" behavior "drawing.md#AC-004" "[x]" "$RED_GREEN"
expect_fail "exactly one specs" "$C" --base main
mkdir -p "$C/specs"
added "$C/specs/drawing.md" 1 2
expect_pass "$C" --base main
added "$C/specs/drawing.md" 2 1
expect_fail "limit 1" "$C" --base main
printf '# Drawing — delta\n\n## REMOVED Requirements\n\n### Requirement: FR-002 Brush\n' > "$C/specs/drawing.md"
expect_fail "may not REMOVE" "$C" --base main
delta "$C/specs/drawing.md" AC-010 AC-011 AC-012
expect_pass "$C" --base main
delta "$C/specs/drawing.md" AC-010 AC-011 AC-012 AC-013
expect_fail "limit 3" "$C" --base main
delta "$C/specs/drawing.md" AC-010
sed -i.bak '/^| SEC |/d' "$C/intent.md"
expect_fail "missing the SEC row" "$C" --base main
write_intent "$C" "$OK" behavior "drawing.md#AC-004" "[x]" "$RED_GREEN"
sed -i.bak 's/^| NAV | Not applicable — no route change |/| NAV | Required |/' "$C/intent.md"
expect_fail "NAV is Required" "$C" --base main
write_intent "$C" "$OK" behavior "drawing.md#AC-004" "[x]" "$RED_GREEN"
sed -i.bak 's/^| OBS | Not applicable — no boundary |/| OBS | maybe |/' "$C/intent.md"
expect_fail "OBS: decision must be" "$C" --base main
write_intent "$C" "$OK" behavior "drawing.md#AC-004" "[x]" "$RED_GREEN"
sed -i.bak '/^## Rule Applicability/,/^| SEC |/d' "$C/intent.md"
expect_fail "must record '## Rule Applicability'" "$C" --base main
write_intent "$C" "$OK" behavior "drawing.md#AC-004" "[x]" "$RED_GREEN"
sed -i.bak '/^## Approach/,/^- Screen adds/d' "$C/intent.md"
expect_fail "must record '## Approach'" "$C" --base main
write_intent "$C" "$OK" behavior "drawing.md#AC-004" "[x]" "$RED_GREEN"
sed -i.bak 's/^- Repository sorts.*/- <data flow>/; s/^- Screen adds.*/- <components>/' "$C/intent.md"
expect_fail "no filled bullet" "$C" --base main
write_intent "$C" "$OK" behavior "drawing.md#AC-004" "[x]"
expect_fail "RED:" "$C" --base main
write_intent "$C" "$OK" refactor "None — refactor" "[x]"
expect_fail "must not have specs" "$C" --base main

# 5b. closing a behavior change: hand-set Archived fails until archive-change.py merges the delta
R="$(new_repo archive)"; C="$R/.scratch/2026-11-15-qc-1"
mkdir -p "$C/specs"; added "$C/specs/drawing.md" 1 1
write_intent "$C" "$OK" behavior "drawing.md#AC-010" "[x]" "$RED_GREEN"
printf 'Self-check: pass\n' >> "$C/intent.md"
cp "$C/intent.md" "$C/intent.approved"
sed -i.bak 's/^\*\*Status\*\*:.*/**Status**: Archived — 2026-11-15/' "$C/intent.md"
expect_fail "run archive-change.py" "$C" --base main --complete
mv "$C/intent.approved" "$C/intent.md"
python3 "$ARCHIVE" "$C" --project-root "$R" >/dev/null 2>&1 || { python3 "$ARCHIVE" "$C" --project-root "$R" || true; fail "archive-change.py failed on fixture"; }
grep -q 'FR-021' "$R/docs/product/requirements/drawing.md" || fail "archive-change.py did not merge FR-021"
expect_pass "$C" --base main --complete

# 6. bug-fix: cites the violated scenario, RED/GREEN recorded, no specs
R="$(new_repo bugfix)"; C="$R/.scratch/2026-11-15-qc-1"
echo "final class EditorViewModel { let fixed = true }" > "$R/NotesTakingAppiOS/ViewModels/EditorViewModel.swift"
write_intent "$C" "$OK" bug-fix "drawing.md#AC-004" "[x]" "$RED_GREEN"
expect_pass "$C" --base main
write_intent "$C" "$OK" bug-fix "drawing.md#AC-004" "[x]"
expect_fail "RED:" "$C" --base main
write_intent "$C" "$OK" bug-fix "None — refactor" "[x]" "$RED_GREEN"
expect_fail "AC-###" "$C" --base main
write_intent "$C" "$OK" bug-fix "drawing.md#AC-004" "[x]" "$RED_GREEN"
mkdir -p "$C/specs"; delta "$C/specs/drawing.md"
expect_fail "must not have specs" "$C" --base main

# 7. test-only: tests pass; any production change fails
R="$(new_repo testonly)"; C="$R/.scratch/2026-11-15-qc-1"
echo "final class EditorViewModelTest" > "$R/NotesTakingAppiOSTests/EditorViewModelTest.swift"
write_intent "$C" "$OK" test-only "None — test-only" "[x]"
expect_pass "$C" --base main
echo "final class EditorViewModel { let x = 2 }" > "$R/NotesTakingAppiOS/ViewModels/EditorViewModel.swift"
expect_fail "test-only change must not modify production" "$C" --base main

# 8. behavior on existing screens: existing Composable + strings pass with a structural test;
#    new SwiftUI view file, NavigationStack, missing structural test, and >12 files fail; refactor still may not
R="$(new_repo ui)"; C="$R/.scratch/2026-11-15-qc-1"
git -C "$R" checkout -q main
printf 'struct EditorScreen: View {\n    var body: some View { EmptyView() }\n}\n' > "$R/NotesTakingAppiOS/Views/EditorScreen.swift"
git -C "$R" add -A; git -C "$R" commit -qm screen
git -C "$R" checkout -qB work main
mkdir -p "$C/specs"; delta "$C/specs/drawing.md" AC-010
printf 'struct EditorScreen: View {\n    var body: some View { Toggle() }\n}\n' > "$R/NotesTakingAppiOS/Views/EditorScreen.swift"
echo "{}" > "$R/NotesTakingAppiOS/Localizable.xcstrings"
write_intent "$C" "$OK" behavior "drawing.md#AC-010" "[x]" "$UI_TESTS"
expect_pass "$C" --base main
write_intent "$C" "$OK" behavior "drawing.md#AC-010" "[x]" "$RED_GREEN"
expect_fail "structural accessibility test" "$C" --base main
write_intent "$C" "$OK" behavior "drawing.md#AC-010" "[x]" "$UI_TESTS"
printf 'struct NewPanel: View {\n    var body: some View { EmptyView() }\n}\n' > "$R/NotesTakingAppiOS/Views/NewPanel.swift"
expect_fail "new SwiftUI view file" "$C" --base main
rm "$R/NotesTakingAppiOS/Views/NewPanel.swift"
printf 'struct Graph: View {\n    var body: some View { NavigationStack { EditorScreen() } }\n}\n' > "$R/NotesTakingAppiOS/Views/Nav.swift"
expect_fail "NavigationStack" "$C" --base main
rm "$R/NotesTakingAppiOS/Views/Nav.swift"
for i in $(seq 1 12); do echo "final class V$i" > "$R/NotesTakingAppiOS/Views/V$i.swift"; done
expect_fail "limit 12" "$C" --base main
rm "$R"/NotesTakingAppiOS/Views/V*.swift
rm -rf "$C/specs" "$R/NotesTakingAppiOS/Localizable.xcstrings" "$R/NotesTakingAppiOS/Assets.xcassets"
write_intent "$C" "$OK" refactor "None — refactor" "[x]"
expect_fail "only a behavior or appearance quick change" "$C" --base main

# 9. appearance: existing Views/ SwiftUI views + String Catalog/asset catalogs pass with design source, Differences,
#    and a structural test; logic files, new files, DesignSystem without approval, NavigationStack, specs, and a
#    close without an approved ui_verification.json fail
R="$(new_repo appearance)"; C="$R/.scratch/2026-11-23-qc-1"
git -C "$R" checkout -q main
printf 'struct EditorScreen: View {\n    var body: some View { EmptyView() }\n}\n' > "$R/NotesTakingAppiOS/Views/EditorScreen.swift"
mkdir -p "$R/NotesTakingAppiOS/DesignSystem"; echo "let gap: CGFloat = 12" > "$R/NotesTakingAppiOS/DesignSystem/Spacing.swift"
git -C "$R" add -A; git -C "$R" commit -qm screen
git -C "$R" checkout -qB work main
printf 'struct EditorScreen: View {\n    var body: some View { Spacer(minLength: 16) }\n}\n' > "$R/NotesTakingAppiOS/Views/EditorScreen.swift"
mkdir -p "$R/NotesTakingAppiOS/Assets.xcassets/ic_brush.imageset"
echo "{}" > "$R/NotesTakingAppiOS/Localizable.xcstrings"; echo "{}" > "$R/NotesTakingAppiOS/Assets.xcassets/ic_brush.imageset/Contents.json"
write_intent "$C" "$OK" appearance "None — appearance" "[x]" "$STRUCT_TESTS"
expect_pass "$C" --base main
write_intent "$C" "$OK" appearance "None — appearance" "[x]"
expect_fail "structural accessibility test" "$C" --base main
write_intent "$C" "$OK" appearance "None — appearance" "[x]" "$STRUCT_TESTS"
sed -i.bak '/^\*\*Design source\*\*/d' "$C/intent.md"
expect_fail "Design source" "$C" --base main
write_intent "$C" "$OK" appearance "None — appearance" "[x]" "$STRUCT_TESTS"
sed -i.bak 's/^| default | toolbar gap.*/| <state> | <element> | <ref> | <code> | <path> |/' "$C/intent.md"
expect_fail "no filled row" "$C" --base main
write_intent "$C" "$OK" appearance "drawing.md#AC-004" "[x]" "$STRUCT_TESTS"
expect_fail "None — appearance" "$C" --base main
write_intent "$C" "$OK" appearance "None — appearance" "[x]" "$STRUCT_TESTS"
echo "final class EditorViewModel { let y = 2 }" > "$R/NotesTakingAppiOS/ViewModels/EditorViewModel.swift"
expect_fail "SwiftUI views under Views/ or DesignSystem/ only" "$C" --base main
git -C "$R" checkout -q -- NotesTakingAppiOS/ViewModels/EditorViewModel.swift
printf 'struct NewPanel: View {\n    var body: some View { EmptyView() }\n}\n' > "$R/NotesTakingAppiOS/Views/NewPanel.swift"
expect_fail "new file" "$C" --base main
rm "$R/NotesTakingAppiOS/Views/NewPanel.swift"
echo "let gap: CGFloat = 16" > "$R/NotesTakingAppiOS/DesignSystem/Spacing.swift"
expect_fail "Shared change" "$C" --base main
printf '**Shared change**: Approved — user, 2026-11-23\n' >> "$C/intent.md"
expect_pass "$C" --base main
git -C "$R" checkout -q -- NotesTakingAppiOS/DesignSystem/Spacing.swift
printf 'struct EditorScreen: View {\n    var body: some View { NavigationStack { EmptyView() } }\n}\n' > "$R/NotesTakingAppiOS/Views/EditorScreen.swift"
expect_fail "NavigationStack" "$C" --base main
printf 'struct EditorScreen: View {\n    var body: some View { Spacer(minLength: 16) }\n}\n' > "$R/NotesTakingAppiOS/Views/EditorScreen.swift"
mkdir -p "$C/specs"; delta "$C/specs/drawing.md"
expect_fail "must not have specs" "$C" --base main
rm -r "$C/specs"
write_intent "$C" "$OK" appearance "None — appearance" "[x]" "$STRUCT_TESTS"
printf 'Self-check: pass\n' >> "$C/intent.md"
sed -i.bak 's/^\*\*Status\*\*:.*/**Status**: Archived — 2026-11-23/' "$C/intent.md"
expect_fail "ui_verification.json" "$C" --base main --complete
printf '{"state_results": [{"state_id": "default", "review_decision": "changes_requested", "result": "FAIL"}]}' > "$C/ui_verification.json"
expect_fail "not approved and PASS" "$C" --base main --complete
printf '{"state_results": [{"state_id": "default", "review_decision": "approved", "result": "PASS"}]}' > "$C/ui_verification.json"
expect_pass "$C" --base main --complete

# 10. split layout: the change record lives in the common harness repo while the code lives in an
#     app submodule repo. The diff must come from the app repo (the current repo when it is nested
#     inside the docs repo, or HARNESS_PROJECT_ROOT); otherwise production edits go uncounted.
D="$(new_repo split-docs)"; C="$D/.scratch/2026-11-15-qc-1"
A="$D/ios/App"
mkdir -p "$A/NotesTakingAppiOS/ViewModels" "$A/NotesTakingAppiOSTests"
git -C "$A" init -q -b main
git -C "$A" config user.email t@t; git -C "$A" config user.name t
echo "final class EditorViewModel" > "$A/NotesTakingAppiOS/ViewModels/EditorViewModel.swift"
git -C "$A" add -A; git -C "$A" commit -qm base
git -C "$A" checkout -qb work
echo "final class EditorViewModelTest" > "$A/NotesTakingAppiOSTests/EditorViewModelTest.swift"
write_intent "$C" "$OK" test-only "None — test-only" "[x]"
(cd "$A" && expect_pass "$C" --base main) || exit 1
echo "final class EditorViewModel { let x = 2 }" > "$A/NotesTakingAppiOS/ViewModels/EditorViewModel.swift"
(cd "$A" && expect_fail "test-only change must not modify production" "$C" --base main) || exit 1
HARNESS_PROJECT_ROOT="$A" expect_fail "test-only change must not modify production" "$C" --base main

echo "PASS: quick-change contract (refactor, behavior incl. existing-screen UI, appearance, bug-fix, test-only, and data-logic changes accepted; record, scope, contract-code, file-cap, delta, scenario-count, Rule Applicability, Approach, design-source, Differences, logic-file, theme-approval, ui_verification, central-spec merge, structural-test, RED/GREEN, and test-only violations rejected)."
