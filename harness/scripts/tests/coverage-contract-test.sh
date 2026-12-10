#!/usr/bin/env bash

set -euo pipefail
. "$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)/ios-targets.sh"   # IOS_* Xcode names from harness/platform_adapter.py

REPO_ROOT="$(cd "$(dirname "$0")/../../.." && pwd)"
CHECKER="$REPO_ROOT/harness/scripts/check-coverage.sh"
fixture_root=$(mktemp -d "${TMPDIR:-/tmp}/coverage-contract-test.XXXXXX")
fake_bin="$fixture_root/bin"
result_bundle="$fixture_root/Test.xcresult"
mkdir -p "$fake_bin" "$result_bundle"
trap 'rm -rf "$fixture_root"' EXIT

fixture_json='{
  "targets": [
    {
      "name": "'"${IOS_APP_TARGET}"'.app",
      "lineCoverage": 0.70,
      "files": [
        {"name": "NewViewModel.swift", "path": "/project/'"${IOS_APP_TARGET}"'/ViewModels/NewViewModel.swift", "coveredLines": 9, "executableLines": 10},
        {"name": "AppSupport.swift", "path": "/project/'"${IOS_APP_TARGET}"'/AppSupport.swift", "coveredLines": 5, "executableLines": 10},
        {"name": "HomeScreen.swift", "path": "/project/'"${IOS_APP_TARGET}"'/Views/HomeScreen.swift", "coveredLines": 0, "executableLines": 50},
        {"name": "StatusProgressView.swift", "path": "/project/'"${IOS_APP_TARGET}"'/DesignSystem/StatusProgressView.swift", "coveredLines": 35, "executableLines": 41},
        {"name": "ReviewPreview.swift", "path": "/project/'"${IOS_APP_TARGET}"'/ReviewPreviews/ReviewPreview.swift", "coveredLines": 0, "executableLines": 20},
        {"name": "UITestComposition.swift", "path": "/project/'"${IOS_APP_TARGET}"'/Support/UITestComposition.swift", "coveredLines": 0, "executableLines": 20}
      ]
    },
    {
      "name": "'"${IOS_UNIT_TEST_TARGET}"'.xctest",
      "lineCoverage": 1.0,
      "files": [
        {"name": "NewViewModelTests.swift", "path": "/project/'"${IOS_UNIT_TEST_TARGET}"'/NewViewModelTests.swift", "coveredLines": 10, "executableLines": 10}
      ]
    },
    {
      "name": "SwiftMath",
      "lineCoverage": 0.0,
      "files": [
        {"name": "ThirdParty.swift", "path": "/packages/SwiftMath/ThirdParty.swift", "coveredLines": 0, "executableLines": 100}
      ]
    }
  ]
}'

printf '%s\n' \
  '#!/usr/bin/env bash' \
  'printf "%s\\n" "$COVERAGE_FIXTURE_JSON"' \
  > "$fake_bin/xcrun"
chmod +x "$fake_bin/xcrun"

expect_failure() {
  local expected="$1"
  shift
  local output
  if output=$(PATH="$fake_bin:$PATH" COVERAGE_FIXTURE_JSON="$fixture_json" "$@" 2>&1); then
    echo "FAIL: coverage checker unexpectedly passed" >&2
    exit 1
  fi
  printf '%s\n' "$output" | grep -Fq "$expected" || {
    echo "FAIL: coverage checker did not report '$expected'" >&2
    printf '%s\n' "$output" >&2
    exit 1
  }
}

PATH="$fake_bin:$PATH" COVERAGE_FIXTURE_JSON="$fixture_json" \
  bash "$CHECKER" "$result_bundle" --exclude-target SwiftMath \
  --min-overall 70 --min-file NewViewModel.swift=90

PATH="$fake_bin:$PATH" COVERAGE_FIXTURE_JSON="$fixture_json" \
  bash "$CHECKER" "$result_bundle" --exclude-target-if-present SwiftMath \
  --exclude-target-if-present AbsentDependency --min-overall 70
expect_failure "overall project-owned non-UI line coverage 70.00% is below" \
  bash "$CHECKER" "$result_bundle" --exclude-target-if-present SwiftMath
duplicate_fixture=$(jq -c '.targets += [.targets[] | select(.name == "SwiftMath")]' <<< "$fixture_json")
expect_failure "optional excluded target appeared more than once: SwiftMath" \
  env PATH="$fake_bin:$PATH" COVERAGE_FIXTURE_JSON="$duplicate_fixture" \
  bash "$CHECKER" "$result_bundle" --exclude-target-if-present SwiftMath

expect_failure "overall project-owned non-UI line coverage 70.00% is below" \
  bash "$CHECKER" "$result_bundle" --exclude-target SwiftMath

expect_failure "excluded target was not found exactly once: MissingTarget" \
  bash "$CHECKER" "$result_bundle" --exclude-target MissingTarget

expect_failure "file NewViewModel.swift coverage 90.00% is below" \
  bash "$CHECKER" "$result_bundle" --exclude-target SwiftMath \
  --min-overall 70 --min-file NewViewModel.swift=95

expect_failure "expected exactly one coverage file matching 'HomeScreen.swift', found 0" \
  bash "$CHECKER" "$result_bundle" --exclude-target SwiftMath --min-overall 70 --min-file HomeScreen.swift=80
expect_failure "expected exactly one coverage file matching 'StatusProgressView.swift', found 0" \
  bash "$CHECKER" "$result_bundle" --exclude-target SwiftMath --min-overall 70 --min-file StatusProgressView.swift=80

fixture_without_views=$(jq -c --arg target "${IOS_APP_TARGET}.app" '
  .targets |= map(if .name == $target then .files |= map(select(.name != "HomeScreen.swift")) else . end)
' <<< "$fixture_json")
expect_failure "default unit-coverage exclusion matched no source files: /NotesTakingAppiOS/Views/" \
  env PATH="$fake_bin:$PATH" COVERAGE_FIXTURE_JSON="$fixture_without_views" \
  bash "$CHECKER" "$result_bundle" --exclude-target SwiftMath --min-overall 70

fixture_without_design_system=$(jq -c --arg target "${IOS_APP_TARGET}.app" '
  .targets |= map(if .name == $target then .files |= map(select(.name != "StatusProgressView.swift")) else . end)
' <<< "$fixture_json")
expect_failure "default unit-coverage exclusion matched no source files: /NotesTakingAppiOS/DesignSystem/" \
  env PATH="$fake_bin:$PATH" COVERAGE_FIXTURE_JSON="$fixture_without_design_system" \
  bash "$CHECKER" "$result_bundle" --exclude-target SwiftMath --min-overall 70

# Swift package checkouts are third-party code: excluded without any option, even from a Views/ folder.
fixture_with_package=$(jq -c '.targets += [{"name": "Auth0", "lineCoverage": 0, "files": [
    {"name": "Auth0.swift", "path": "/project/Build/SourcePackages/checkouts/Auth0.swift/Auth0/Auth0.swift",
     "coveredLines": 0, "executableLines": 900}]}]' <<< "$fixture_json")
package_output=$(PATH="$fake_bin:$PATH" COVERAGE_FIXTURE_JSON="$fixture_with_package" \
  bash "$CHECKER" "$result_bundle" --exclude-target SwiftMath --min-overall 70)
grep -Fq "Third-party package targets excluded by default: Auth0" <<< "$package_output"
grep -Fq "line coverage: 70.00% (14/20)" <<< "$package_output"
# A caller that still names the package keeps working.
PATH="$fake_bin:$PATH" COVERAGE_FIXTURE_JSON="$fixture_with_package" \
  bash "$CHECKER" "$result_bundle" --exclude-target SwiftMath --exclude-target-if-present Auth0 --min-overall 70
# A package that is part of this repository is project code and stays measured.
fixture_with_local_package=$(jq -c '.targets += [{"name": "LocalKit", "lineCoverage": 0, "files": [
    {"name": "Kit.swift", "path": "/project/Packages/LocalKit/Sources/Kit.swift",
     "coveredLines": 0, "executableLines": 900}]}]' <<< "$fixture_json")
expect_failure "is below the required 70%" env PATH="$fake_bin:$PATH" \
  COVERAGE_FIXTURE_JSON="$fixture_with_local_package" \
  bash "$CHECKER" "$result_bundle" --exclude-target SwiftMath --min-overall 70

echo "PASS: coverage checker excludes SwiftUI views/design-system/review/test-support source, enforces weighted thresholds, explicit target exclusions, and per-file thresholds."
