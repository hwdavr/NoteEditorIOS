#!/usr/bin/env bash

set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../.." && pwd)"
VALIDATOR="$REPO_ROOT/harness/scripts/check-acceptance-test-traceability.sh"
FIXTURE_ROOT=$(mktemp -d "${TMPDIR:-/tmp}/acceptance-traceability-test.XXXXXX")
FEATURE_DIR="$FIXTURE_ROOT/.scratch/2026-09-01-fixture"
trap 'rm -rf "$FIXTURE_ROOT"' EXIT

fail_test() {
  echo "FAIL: $1" >&2
  exit 1
}

expect_failure() {
  local expected="$1"
  shift
  local output
  if output=$(HARNESS_PROJECT_ROOT="$FIXTURE_ROOT" "$@" 2>&1); then
    fail_test "validator unexpectedly accepted fixture"
  fi
  printf '%s\n' "$output" | grep -Fq "$expected" || {
    echo "$output" >&2
    fail_test "validator did not report '$expected'"
  }
}

write_fixture() {
  rm -rf "$FEATURE_DIR"
  mkdir -p "$FEATURE_DIR" "$FIXTURE_ROOT/NotesTakingAppiOSTests" "$FIXTURE_ROOT/sharedContracts/test-scenarios"

  printf '%s\n' \
    '{' \
    '  "features": [{' \
    '    "id": "US-1",' \
    '    "status": "passing",' \
    '    "acceptance_test_ids": ["TC-US-1-01"],' \
    '    "evidence": [{' \
    '      "test_id": "TC-US-1-01",' \
    '      "executed_command": "xcodebuild test -project NotesTakingAppiOS.xcodeproj -scheme NotesTakingAppiOS -only-testing:NotesTakingAppiOSTests/FixtureIntegrationTest",' \
    '      "exit_status": 0,' \
    '      "result": "Fixture test passed"' \
    '    }]' \
    '  }]' \
    '}' \
    > "$FEATURE_DIR/feature_list.json"

  printf '%s\n' \
    '# Sprint Contract' \
    '' \
    '## Acceptance Test Cases' \
    '' \
    '| Test ID | Covers AC | Test layer | Test file and method | Shared scenario(s) | Setup and action | Required assertions | Exact command |' \
    '|---|---|---|---|---|---|---|---|' \
    '| TC-US-1-01 | AC-US-1-01 | JVM integration | NotesTakingAppiOSTests/FixtureIntegrationTest.swift#loadsSharedScenario | sharedContracts/test-scenarios/fixture_001.json | Load the shared response through the production fixture path. | The shared scenario is decoded and the domain result is asserted. | xcodebuild test -project NotesTakingAppiOS.xcodeproj -scheme NotesTakingAppiOS -only-testing:NotesTakingAppiOSTests/FixtureIntegrationTest |' \
    > "$FEATURE_DIR/test-plan.md"

  printf '%s\n' \
    '' \
    '' \
    'import XCTest' \
    '' \
    'final class FixtureIntegrationTest: XCTestCase {' \
    '  @Test' \
    '  func loadsSharedScenario() {' \
    '    let scenario = "fixture_001.json"' \
    '    XCTAssertFalse(scenario.isEmpty)' \
    '  }' \
    '}' \
    > "$FIXTURE_ROOT/NotesTakingAppiOSTests/FixtureIntegrationTest.swift"
  printf '%s\n' '{"id":"fixture_001"}' > "$FIXTURE_ROOT/sharedContracts/test-scenarios/fixture_001.json"
}

write_fixture
HARNESS_PROJECT_ROOT="$FIXTURE_ROOT" bash "$VALIDATOR" .scratch/2026-09-01-fixture --planning
HARNESS_PROJECT_ROOT="$FIXTURE_ROOT" bash "$VALIDATOR" .scratch/2026-09-01-fixture --test US-1
HARNESS_PROJECT_ROOT="$FIXTURE_ROOT" bash "$VALIDATOR" .scratch/2026-09-01-fixture --evaluate

sed 's/func loadsSharedScenario()/func missingSharedScenario()/' \
  "$FIXTURE_ROOT/NotesTakingAppiOSTests/FixtureIntegrationTest.swift" \
  > "$FIXTURE_ROOT/NotesTakingAppiOSTestsFixtureIntegrationTest.tmp"
mv "$FIXTURE_ROOT/NotesTakingAppiOSTestsFixtureIntegrationTest.tmp" \
  "$FIXTURE_ROOT/NotesTakingAppiOSTests/FixtureIntegrationTest.swift"
expect_failure "declared test method is missing" \
  bash "$VALIDATOR" .scratch/2026-09-01-fixture --test US-1

write_fixture
sed 's/fixture_001.json/other_fixture.json/' \
  "$FIXTURE_ROOT/NotesTakingAppiOSTests/FixtureIntegrationTest.swift" \
  > "$FIXTURE_ROOT/NotesTakingAppiOSTestsFixtureIntegrationTest.tmp"
mv "$FIXTURE_ROOT/NotesTakingAppiOSTestsFixtureIntegrationTest.tmp" \
  "$FIXTURE_ROOT/NotesTakingAppiOSTests/FixtureIntegrationTest.swift"
expect_failure "does not reference declared shared scenario fixture_001.json" \
  bash "$VALIDATOR" .scratch/2026-09-01-fixture --test US-1

write_fixture
sed 's#-only-testing:NotesTakingAppiOSTests/FixtureIntegrationTest##' "$FEATURE_DIR/feature_list.json" \
  > "$FEATURE_DIR/feature_list.tmp"
mv "$FEATURE_DIR/feature_list.tmp" "$FEATURE_DIR/feature_list.json"
expect_failure "has no successful evidence command scoped to FixtureIntegrationTest" \
  bash "$VALIDATOR" .scratch/2026-09-01-fixture --evaluate

# Rendered rich-text evidence regression: a state-only mark assertion must not
# satisfy an acceptance row that claims visible text styling.
write_rendered_fixture() {
  rm -rf "$FEATURE_DIR"
  mkdir -p "$FEATURE_DIR" "$FIXTURE_ROOT/NotesTakingAppiOSTests"

  printf '%s\n' \
    '{' \
    '  "features": [{' \
    '    "id": "US-1",' \
    '    "status": "passing",' \
    '    "acceptance_test_ids": ["TC-US-1-01"],' \
    '    "evidence": [{' \
    '      "test_id": "TC-US-1-01",' \
    '      "executed_command": "xcodebuild test -project NotesTakingAppiOS.xcodeproj -scheme NotesTakingAppiOS -only-testing:NotesTakingAppiOSTests/RenderedOutputTest/markedTextIsRendered",' \
    '      "exit_status": 0,' \
    '      "result": "Rendered-output fixture passed"' \
    '    }]' \
    '  }]' \
    '}' \
    > "$FEATURE_DIR/feature_list.json"

  printf '%s\n' \
    '# Sprint Contract' \
    '' \
    '## Acceptance Test Cases' \
    '' \
    '| Test ID | Covers AC | Test layer | Test file and method | Shared scenario(s) | Setup and action | Required assertions | Exact command |' \
    '|---|---|---|---|---|---|---|---|' \
    '| TC-US-1-01 | AC-US-1-01 | JVM visual | `NotesTakingAppiOSTests/RenderedOutputTest.swift#markedTextIsRendered` | N/A — no API | Render marked text in the deterministic editor fixture. | Following text visibly inherits Bold (span style on the rendered node). | xcodebuild test -project NotesTakingAppiOS.xcodeproj -scheme NotesTakingAppiOS -only-testing:NotesTakingAppiOSTests/RenderedOutputTest/markedTextIsRendered |' \
    > "$FEATURE_DIR/test-plan.md"
}

write_rendered_fixture
printf '%s\n' \
  '' \
  '' \
  'import XCTest' \
  'import XCTest' \
  '' \
  'final class RenderedOutputTest: XCTestCase {' \
  '  @Test' \
  '  func markedTextIsRendered() {' \
  '    let marks = ["bold"]' \
  '    XCTAssertTrue(marks.contains("bold"))' \
  '  }' \
  '}' \
  > "$FIXTURE_ROOT/NotesTakingAppiOSTests/RenderedOutputTest.swift"
expect_failure "must assert the rendered attributed-string styles" \
  bash "$VALIDATOR" .scratch/2026-09-01-fixture --test US-1

write_rendered_fixture
printf '%s\n' \
  '' \
  '' \
  'import XCTest' \
  '' \
  'final class RenderedOutputTest: XCTestCase {' \
  '  @Test' \
  '  func markedTextIsRendered() {' \
  '    let text = AttributedString(markdown: "**bold** tail")' \
  '    XCTAssertTrue(text.runs.contains { $0.inlinePresentationIntent == .stronglyEmphasized })' \
  '  }' \
  '}' \
  > "$FIXTURE_ROOT/NotesTakingAppiOSTests/RenderedOutputTest.swift"
HARNESS_PROJECT_ROOT="$FIXTURE_ROOT" bash "$VALIDATOR" \
  .scratch/2026-09-01-fixture --test US-1 >/dev/null
HARNESS_PROJECT_ROOT="$FIXTURE_ROOT" bash "$VALIDATOR" \
  .scratch/2026-09-01-fixture --evaluate >/dev/null

# A screenshot-recording run is never acceptance evidence.
write_rendered_fixture
sed -i.bak 's#xcodebuild test -project NotesTakingAppiOS.xcodeproj -scheme NotesTakingAppiOS -only-testing:NotesTakingAppiOSTests/RenderedOutputTest/markedTextIsRendered#SNAPSHOT_RECORD=1 xcodebuild test -project NotesTakingAppiOS.xcodeproj -scheme NotesTakingAppiOS -only-testing:NotesTakingAppiOSTests/RenderedOutputTest/markedTextIsRendered#' "$FEATURE_DIR/test-plan.md"
rm -f "$FEATURE_DIR/test-plan.md.bak"
expect_failure "records a screenshot golden" \
  env HARNESS_PROJECT_ROOT="$FIXTURE_ROOT" bash "$VALIDATOR" .scratch/2026-09-01-fixture --test US-1

# Route-open ownership regression: an acceptance row that claims opening or
# navigating to a route must be the named production-journey owner.
write_journey_fixture() {
  rm -rf "$FEATURE_DIR"
  mkdir -p "$FEATURE_DIR"

  printf '%s\n' \
    '{' \
    '  "features": [{' \
    '    "id": "US-1",' \
    '    "acceptance_test_ids": ["TC-US-1-01", "TC-US-1-02"],' \
    '    "production_journey": {' \
    '      "required": true,' \
    '      "reason": "This slice crosses the production picker and returns to the editor.",' \
    '      "acceptance_test_id": "TC-US-1-01",' \
    '      "production_entry_point": "AppNavigationHost",' \
    '      "test_file": "NotesTakingAppiOSUITests/JourneyTest.swift",' \
    '      "test_method": "returnsToEditor",' \
    '      "user_actions": "Open the picker and select a target note.",' \
    '      "return_boundary": "Selecting the target pops back to the editor.",' \
    '      "post_return_assertion": "The linked label is visible in the editor after return."' \
    '    }' \
    '  }]' \
    '}' \
    > "$FEATURE_DIR/feature_list.json"

  printf '%s\n' \
    '# Sprint Contract' \
    '' \
    '## Acceptance Test Cases' \
    '' \
    '| Test ID | Covers AC | Test layer | Test file and method | Shared scenario(s) | Setup and action | Required assertions | Exact command |' \
    '|---|---|---|---|---|---|---|---|' \
    '| TC-US-1-01 | AC-US-1-01 | Instrumented UI | NotesTakingAppiOSUITests/JourneyTest.swift#returnsToEditor | N/A — no API | Open the picker, select a target, and return to the editor. | The linked label is visible after return. | xcodebuild test -project NotesTakingAppiOS.xcodeproj -scheme NotesTakingAppiOS -only-testing:NotesTakingAppiOSUITests/JourneyTest/returnsToEditor |' \
    '| TC-US-1-02 | AC-US-1-02 | Instrumented UI | NotesTakingAppiOSUITests/LinkScreenTest.swift#opensTarget | N/A — no API | Render a valid inserted link and tap its semantic link node. | Label is tappable and styled. | xcodebuild test -project NotesTakingAppiOS.xcodeproj -scheme NotesTakingAppiOS -only-testing:NotesTakingAppiOSUITests/LinkScreenTest/opensTarget |' \
    > "$FEATURE_DIR/test-plan.md"
}

ROUTE_OPEN_CLAIM='and opens the existing target Editor route'

# The named journey owner may claim the route-open outcome.
write_journey_fixture
sed "s/The linked label is visible after return./The linked label is visible after return $ROUTE_OPEN_CLAIM./" \
  "$FEATURE_DIR/test-plan.md" \
  > "$FEATURE_DIR/sprint-contract.tmp"
mv "$FEATURE_DIR/sprint-contract.tmp" "$FEATURE_DIR/test-plan.md"
HARNESS_PROJECT_ROOT="$FIXTURE_ROOT" bash "$VALIDATOR" .scratch/2026-09-01-fixture --planning

# A non-owner row claiming the same outcome must be rejected.
write_journey_fixture
sed "s/Label is tappable and styled./Label is tappable $ROUTE_OPEN_CLAIM./" \
  "$FEATURE_DIR/test-plan.md" \
  > "$FEATURE_DIR/sprint-contract.tmp"
mv "$FEATURE_DIR/sprint-contract.tmp" "$FEATURE_DIR/test-plan.md"
expect_failure "TC-US-1-02 claims an open/navigate-to-route outcome but is not the named production-journey owner" \
  bash "$VALIDATOR" .scratch/2026-09-01-fixture --planning

# Control: the identical row without route-open language stays accepted.
write_journey_fixture
HARNESS_PROJECT_ROOT="$FIXTURE_ROOT" bash "$VALIDATOR" .scratch/2026-09-01-fixture --planning

# A command that selects the wrong test bundle is rejected for UI acceptance cases.
write_journey_fixture
sed 's|-only-testing:NotesTakingAppiOSUITests/JourneyTest/returnsToEditor|-only-testing:NotesTakingAppiOSTests/JourneyTest/returnsToEditor|' \
  "$FEATURE_DIR/test-plan.md" > "$FEATURE_DIR/sprint-contract.tmp"
mv "$FEATURE_DIR/sprint-contract.tmp" "$FEATURE_DIR/test-plan.md"
expect_failure "must select -only-testing:NotesTakingAppiOSUITests/JourneyTest" \
  bash "$VALIDATOR" .scratch/2026-09-01-fixture --planning

echo "PASS: acceptance traceability validator rejects missing methods, scenario drift, and unscoped evidence."

# Single-lane plans have flat test IDs and no feature_list.json.
write_fixture
rm "$FEATURE_DIR/feature_list.json"
printf '%s\n' '**Lane**: single' > "$FEATURE_DIR/implementation-plan.md"
sed 's/TC-US-1-01/TC-01/g' "$FEATURE_DIR/test-plan.md" > "$FEATURE_DIR/test-plan.tmp"
mv "$FEATURE_DIR/test-plan.tmp" "$FEATURE_DIR/test-plan.md"
mkdir -p "$FIXTURE_ROOT/reports"
printf '%s\n' '<testsuite tests="1"><testcase classname="example.FixtureIntegrationTest" name="loadsSharedScenario"/></testsuite>' > "$FIXTURE_ROOT/reports/test.xml"
printf '%s\n' '[{"test_id":"TC-01","executed_command":"xcodebuild test -project NotesTakingAppiOS.xcodeproj -scheme NotesTakingAppiOS -only-testing:NotesTakingAppiOSTests/FixtureIntegrationTest","exit_status":0,"test_count":1,"junit_xml":"reports/test.xml"}]' > "$FEATURE_DIR/acceptance-evidence.json"
HARNESS_PROJECT_ROOT="$FIXTURE_ROOT" bash "$VALIDATOR" .scratch/2026-09-01-fixture --planning
HARNESS_PROJECT_ROOT="$FIXTURE_ROOT" bash "$VALIDATOR" .scratch/2026-09-01-fixture --test fixture
HARNESS_PROJECT_ROOT="$FIXTURE_ROOT" bash "$VALIDATOR" .scratch/2026-09-01-fixture --evaluate fixture
printf '%s\n' '<testsuite tests="1"><testcase classname="example.FixtureIntegrationTest" name="loadsSharedScenario"><skipped/></testcase></testsuite>' > "$FIXTURE_ROOT/reports/test.xml"
expect_failure "has no passing JUnit test case" bash "$VALIDATOR" .scratch/2026-09-01-fixture --evaluate fixture
rm "$FEATURE_DIR/acceptance-evidence.json"
expect_failure "invalid acceptance-evidence.json" bash "$VALIDATOR" .scratch/2026-09-01-fixture --evaluate fixture
echo "PASS: single-lane traceability validates evidence without sliced-lane metadata."
