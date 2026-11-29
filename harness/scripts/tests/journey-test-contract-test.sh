#!/usr/bin/env bash
# Contract test for the iOS production journey boundary checker (swift_contract_checker.py journey).
# The negative fixtures mirror the misleading editor test (it mutates a ViewModel directly and never
# launches the shipped app) and an isolated screen host that bypasses the production entry.

set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../.." && pwd)"
VALIDATOR="$REPO_ROOT/harness/scripts/check-journey-test-contract.sh"
STAGE_GATE="$REPO_ROOT/harness/scripts/check-stage-artifacts.sh"
fixture_root="$(mktemp -d "${TMPDIR:-/tmp}/journey-test-contract.XXXXXX")"
trap 'rm -rf "$fixture_root"' EXIT

fail_test() {
  echo "FAIL: $1" >&2
  exit 1
}

expect_failure() {
  local expected="$1"
  shift
  local output
  if output=$("$@" 2>&1); then
    fail_test "validator unexpectedly accepted fixture"
  fi
  printf '%s\n' "$output" | grep -Fq "$expected" || {
    echo "$output" >&2
    fail_test "validator did not report '$expected'"
  }
}

check() {
  bash "$VALIDATOR" --project-root "$fixture_root" --test-file "$fixture_root/NotesTakingAppiOSUITests/$1.swift" \
    --test-method "$2" --production-entry NotesTakingAppiOSApp
}

mkdir -p "$fixture_root/NotesTakingAppiOSUITests"

# Picker selection pops back to the editor: the second gesture is the return boundary.
cat > "$fixture_root/NotesTakingAppiOSUITests/FixtureJourneyTests.swift" <<'SWIFT'
import XCTest

final class FixtureJourneyTests: XCTestCase {
    func testPickerSelectionReturnsToEditor() {
        let app = XCUIApplication()
        app.launch()
        app.buttons["editor_link_action"].tap()
        app.buttons["note_link_picker_note_target"].tap()
        XCTAssertTrue(app.staticTexts["editor_note_link_link-1"].waitForExistence(timeout: 5))
    }
}
SWIFT
check FixtureJourneyTests testPickerSelectionReturnsToEditor

# System back from the navigation bar is an explicit return boundary (Swift Testing style).
cat > "$fixture_root/NotesTakingAppiOSUITests/BackNavigationJourneyTests.swift" <<'SWIFT'
import Testing
import XCTest

@MainActor
struct BackNavigationJourneyTests {
    @Test
    func pickerCancellationKeepsPlacementVisible() {
        let app = XCUIApplication()
        app.launch()
        app.buttons["replace_background"].tap()
        app.navigationBars.buttons.element(boundBy: 0).tap()
        #expect(app.otherElements["placement_controls"].waitForExistence(timeout: 5))
    }
}
SWIFT
check BackNavigationJourneyTests pickerCancellationKeepsPlacementVisible

# Direct ViewModel mutation never launches the shipped app.
cat > "$fixture_root/NotesTakingAppiOSUITests/MisleadingEditorTests.swift" <<'SWIFT'
import XCTest

final class MisleadingEditorTests: XCTestCase {
    func testLinkSurvivesReturn() {
        let viewModel = EditorViewModel()
        viewModel.load("source-note")
        viewModel.applyLinkToSelection("target-note", title: "Target")
        XCTAssertEqual("target-note", viewModel.linkTargetId)
    }
}
SWIFT
expect_failure "must launch the shipped app with XCUIApplication().launch()" check MisleadingEditorTests testLinkSurvivesReturn
expect_failure "must perform a real UI gesture" check MisleadingEditorTests testLinkSurvivesReturn

# An isolated screen host replaces the production entry.
cat > "$fixture_root/NotesTakingAppiOSUITests/IsolatedHostJourneyTests.swift" <<'SWIFT'
import XCTest

final class IsolatedHostJourneyTests: XCTestCase {
    func testPickerReturnsInHost() {
        let app = XCUIApplication()
        app.launchArguments += ["-uiTestHost", "NoteLinkPickerScreen"]
        app.launch()
        app.buttons["note_link_picker_note_target"].tap()
        app.navigationBars.buttons.element(boundBy: 0).tap()
        XCTAssertTrue(app.staticTexts["editor_note_link_link-1"].exists)
    }
}
SWIFT
expect_failure "must not replace the production entry with an isolated screen host" check IsolatedHostJourneyTests testPickerReturnsInHost

# A gesture without a return boundary or post-return assertion proves nothing about returning.
cat > "$fixture_root/NotesTakingAppiOSUITests/NoReturnJourneyTests.swift" <<'SWIFT'
import XCTest

final class NoReturnJourneyTests: XCTestCase {
    func testOpensPicker() {
        let app = XCUIApplication()
        app.launch()
        app.buttons["editor_link_action"].tap()
    }
}
SWIFT
expect_failure "must prove a return boundary" check NoReturnJourneyTests testOpensPicker

# Gestures inside comments or strings do not count.
cat > "$fixture_root/NotesTakingAppiOSUITests/CommentOnlyJourneyTests.swift" <<'SWIFT'
import XCTest

final class CommentOnlyJourneyTests: XCTestCase {
    func testCommentedJourney() {
        let app = XCUIApplication()
        app.launch()
        // app.buttons["editor_link_action"].tap()
        let note = "app.buttons[\"x\"].tap()"
        XCTAssertFalse(note.isEmpty)
    }
}
SWIFT
expect_failure "must perform a real UI gesture" check CommentOnlyJourneyTests testCommentedJourney

# The bug-fixing Testing gate runs the journey checker for a NAV-scoped plan.
mkdir -p "$fixture_root/.scratch/2026-11-09-journey-fix"
printf '%s\n' '# Summary' > "$fixture_root/.scratch/2026-11-09-journey-fix/summary.md"
printf '%s\n' \
  '# Implementation Plan' \
  '' \
  '## Root Cause & Reproduction' \
  '' \
  '- **Root cause**: back stack loses the restored note.' \
  '' \
  '## Rule Applicability' \
  '' \
  '| Rule ID | Rule document | Decision | Evidence |' \
  '|---|---|---|---|' \
  '| NAV | navigation-rules.md | Required | production journey |' \
  > "$fixture_root/.scratch/2026-11-09-journey-fix/implementation-plan.md"
printf '%s\n' \
  '# Test Plan' \
  '' \
  'Canonical decisions: [`implementation-plan.md#rule-applicability`](implementation-plan.md#rule-applicability).' \
  '' \
  '## Rule Applicability Test Reconciliation' \
  '' \
  '| Rule ID | Rule document | Decision | Test/evidence |' \
  '|---|---|---|---|' \
  '| NAV | navigation-rules.md | Required | production journey |' \
  '' \
  '## Production Journey Boundary' \
  '' \
  '- Test file: `NotesTakingAppiOSUITests/FixtureJourneyTests.swift`' \
  '- Test method: `testPickerSelectionReturnsToEditor`' \
  '- Production entry point: `NotesTakingAppiOSApp`' \
  '- User actions: open the link picker and select the target note' \
  '- Return boundary: selecting the target pops the picker destination' \
  '- Post-return assertion: the linked label is visible in the editor' \
  > "$fixture_root/.scratch/2026-11-09-journey-fix/test-plan.md"

(cd "$fixture_root" && HARNESS_PROJECT_ROOT="$fixture_root" bash "$STAGE_GATE" bug-fixing testing .scratch/2026-11-09-journey-fix)

sed 's/FixtureJourneyTests.swift/MisleadingEditorTests.swift/; s/testPickerSelectionReturnsToEditor/testLinkSurvivesReturn/' \
  "$fixture_root/.scratch/2026-11-09-journey-fix/test-plan.md" > "$fixture_root/.scratch/2026-11-09-journey-fix/test-plan.tmp"
mv "$fixture_root/.scratch/2026-11-09-journey-fix/test-plan.tmp" "$fixture_root/.scratch/2026-11-09-journey-fix/test-plan.md"
expect_failure "must launch the shipped app" \
  bash -c "cd '$fixture_root' && HARNESS_PROJECT_ROOT='$fixture_root' bash '$STAGE_GATE' bug-fixing testing .scratch/2026-11-09-journey-fix"

sed '/^## Production Journey Boundary/,$d' \
  "$fixture_root/.scratch/2026-11-09-journey-fix/test-plan.md" \
  > "$fixture_root/.scratch/2026-11-09-journey-fix/test-plan.tmp"
mv "$fixture_root/.scratch/2026-11-09-journey-fix/test-plan.tmp" "$fixture_root/.scratch/2026-11-09-journey-fix/test-plan.md"
expect_failure "requires a '## Production Journey Boundary' section" \
  bash -c "cd '$fixture_root' && HARNESS_PROJECT_ROOT='$fixture_root' bash '$STAGE_GATE' bug-fixing testing .scratch/2026-11-09-journey-fix"

echo "PASS: iOS production journey contract accepts launch/gesture/return evidence and rejects direct-ViewModel, isolated-host, and comment-only false passes."
