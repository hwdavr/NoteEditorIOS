#!/usr/bin/env bash

set -e

REPO_ROOT="$(pwd)"
VALIDATOR="$REPO_ROOT/harness/scripts/check-platform-evidence.sh"
fixture_root=$(mktemp -d "${TMPDIR:-/tmp}/platform-evidence-test.XXXXXX")
trap 'rm -rf "$fixture_root"' EXIT

write_matrix() {
  local feature_dir="$1"
  local status="$2"
  {
    printf '%s\n' '# Platform Capability Matrix'
    printf '%s\n' '' '## Scope' '' '- Minimum API: 24' '- Target API: 34'
    printf '%s\n' '' '## Runtime Matrix' '' '| Runtime/API | Capability | Required behavior | Test ID / exact command | Environment evidence | Status |'
    printf '%s\n' '|---|---|---|---|---|---|' "| API 24 | capability | fallback | TC-US-REAL | fixture | $status |"
    printf '%s\n' '' '## Unsupported Environment Policy' '' 'Policy: fail_loudly. Missing environments must return non-zero or Blocked/Revise.'
  } > "$feature_dir/platform-capability-matrix.md"
}

write_contract() {
  local feature_dir="$1"
  {
    printf '%s\n' '# Sprint Contract' '' '## US-1: Platform behavior' '' '| Test ID | Covers AC | Test layer | Test file and method | Setup and action | Required assertions | Exact command |'
    printf '%s\n' '| TC-US-REAL | AC-US-1-01 | Instrumented UI | NotesTakingAppiOSUITests/PlatformTest.swift#realBoundary | fixture | real result | xcodebuild test -project NotesTakingAppiOS.xcodeproj -scheme NotesTakingAppiOS -only-testing:NotesTakingAppiOSUITests/PlatformTest/realBoundary |'
  } > "$feature_dir/test-plan.md"
}

write_feature_list() {
  local feature_dir="$1"
  {
    printf '%s\n' '{'
    printf '%s\n' '  "platform_validation": {'
    printf '%s\n' '    "required": true,'
    printf '%s\n' '    "capability_matrix": "platform-capability-matrix.md",'
    printf '%s\n' '    "unsupported_environment_policy": "fail_loudly",'
    printf '%s\n' '    "real_boundary_test_required": true,'
    printf '%s\n' '    "real_boundary_test_ids": ["TC-US-REAL"],'
    printf '%s\n' '    "real_boundary_test_files": ["NotesTakingAppiOSUITests/PlatformTest.swift"],'
    printf '%s\n' '    "real_boundary_test_signal": "SpeechRecognizer"'
    printf '%s\n' '  },'
    printf '%s\n' '  "features": [{'
    printf '%s\n' '    "id": "US-1",'
    printf '%s\n' '    "acceptance_test_ids": ["TC-US-REAL"],'
    printf '%s\n' '    "evidence": [{'
    printf '%s\n' '      "test_id": "TC-US-REAL",'
    printf '%s\n' '      "exit_status": 0,'
    printf '%s\n' '      "executed_command": "xcodebuild test -project NotesTakingAppiOS.xcodeproj -scheme NotesTakingAppiOS -only-testing:NotesTakingAppiOSUITests/PlatformTest/realBoundary"'
    printf '%s\n' '    }]'
    printf '%s\n' '  }]'
    printf '%s\n' '}'
  } > "$feature_dir/feature_list.json"
}

expect_failure() {
  local command_output
  local expected="$1"
  shift
  if command_output=$("$@" 2>&1); then
    echo "FAIL: validator unexpectedly accepted fixture" >&2
    exit 1
  fi
  printf '%s\n' "$command_output" | grep -Fq "$expected" || {
    echo "FAIL: validator did not report '$expected'." >&2
    printf '%s\n' "$command_output" >&2
    exit 1
  }
}

missing_matrix="$fixture_root/missing-matrix"
mkdir -p "$missing_matrix"
write_contract "$missing_matrix"
write_feature_list "$missing_matrix"
expect_failure "platform capability matrix is missing" bash "$VALIDATOR" "$missing_matrix" --planning

pending_runtime="$fixture_root/pending-runtime"
mkdir -p "$pending_runtime/NotesTakingAppiOSUITests"
write_contract "$pending_runtime"
write_feature_list "$pending_runtime"
write_matrix "$pending_runtime" "Pending"
printf '%s\n' 'final class PlatformTest: XCTestCase { let recognizer = SFSpeechRecognizer(locale: Locale(identifier: "en-US")) }' > "$pending_runtime/NotesTakingAppiOSUITests/PlatformTest.swift"
expect_failure "pending/unavailable/blocked/skipped" bash "$VALIDATOR" "$pending_runtime" --evaluate

deferred_slice="$fixture_root/deferred-slice"
mkdir -p "$deferred_slice"
write_contract "$deferred_slice"
write_feature_list "$deferred_slice"
write_matrix "$deferred_slice" "Planned"
jq '.features[0].acceptance_test_ids = []' "$deferred_slice/feature_list.json" > "$deferred_slice/feature_list.json.tmp"
mv "$deferred_slice/feature_list.json.tmp" "$deferred_slice/feature_list.json"
(cd "$deferred_slice" && bash "$VALIDATOR" . --evaluate --slice US-1) | \
  grep -Fq "slice US-1 does not own a declared real platform boundary test"

owner_missing_evidence="$fixture_root/owner-missing-evidence"
mkdir -p "$owner_missing_evidence/NotesTakingAppiOSUITests"
write_contract "$owner_missing_evidence"
write_feature_list "$owner_missing_evidence"
write_matrix "$owner_missing_evidence" "Verified"
printf '%s\n' 'final class PlatformTest: XCTestCase { let recognizer = SFSpeechRecognizer(locale: Locale(identifier: "en-US")) }' > \
  "$owner_missing_evidence/NotesTakingAppiOSUITests/PlatformTest.swift"
jq '.features[0].evidence = []' "$owner_missing_evidence/feature_list.json" > \
  "$owner_missing_evidence/feature_list.json.tmp"
mv "$owner_missing_evidence/feature_list.json.tmp" "$owner_missing_evidence/feature_list.json"
expect_failure "has no successful direct-runner evidence" bash "$VALIDATOR" "$owner_missing_evidence" --evaluate --slice US-1

fake_only="$fixture_root/fake-only"
mkdir -p "$fake_only/NotesTakingAppiOSUITests"
write_contract "$fake_only"
write_feature_list "$fake_only"
write_matrix "$fake_only" "Verified"
printf '%s\n' 'final class PlatformTest: XCTestCase { let recognizer = FakeTranscriptRecognizer() }' > "$fake_only/NotesTakingAppiOSUITests/PlatformTest.swift"
expect_failure "no real-platform signal" bash "$VALIDATOR" "$fake_only" --evaluate

# The signal is a grep -E pattern, not prose, and must be a valid pattern
prose_signal="$fixture_root/prose-signal"
mkdir -p "$prose_signal/NotesTakingAppiOSUITests"
write_contract "$prose_signal"
write_feature_list "$prose_signal"
write_matrix "$prose_signal" "Verified"
printf '%s\n' 'final class PlatformTest: XCTestCase { let recognizer = SFSpeechRecognizer(locale: Locale(identifier: "en-US")) }' > \
  "$prose_signal/NotesTakingAppiOSUITests/PlatformTest.swift"
jq '.platform_validation.real_boundary_test_signal = "SpeechRecognizer, system Back and destination return"' \
  "$prose_signal/feature_list.json" > "$prose_signal/feature_list.json.tmp"
mv "$prose_signal/feature_list.json.tmp" "$prose_signal/feature_list.json"
expect_failure "looks like prose" bash "$VALIDATOR" "$prose_signal" --evaluate
jq '.platform_validation.real_boundary_test_signal = "Speech(Recognizer"' \
  "$prose_signal/feature_list.json" > "$prose_signal/feature_list.json.tmp"
mv "$prose_signal/feature_list.json.tmp" "$prose_signal/feature_list.json"
expect_failure "not a valid grep -E pattern" bash "$VALIDATOR" "$prose_signal" --evaluate

# required: false — the common case — needs no matrix artifact; the JSON
# declaration plus an explicit reason is the whole contract
not_platform="$fixture_root/not-platform"
mkdir -p "$not_platform"
write_contract "$not_platform"
write_feature_list "$not_platform"
jq '.platform_validation = {"required": false, "unsupported_environment_policy": "fail_loudly", "reason": "standard SwiftUI and SwiftData on-device only"}' \
  "$not_platform/feature_list.json" > "$not_platform/feature_list.json.tmp"
mv "$not_platform/feature_list.json.tmp" "$not_platform/feature_list.json"
(cd "$not_platform" && bash "$VALIDATOR" . --planning) | grep -Fq "explicitly not required"
(cd "$not_platform" && bash "$VALIDATOR" . --evaluate)

# required: false without a reason must fail at the JSON level
not_platform_no_reason="$fixture_root/not-platform-no-reason"
mkdir -p "$not_platform_no_reason"
write_contract "$not_platform_no_reason"
write_feature_list "$not_platform_no_reason"
jq '.platform_validation = {"required": false, "unsupported_environment_policy": "fail_loudly"}' \
  "$not_platform_no_reason/feature_list.json" > "$not_platform_no_reason/feature_list.json.tmp"
mv "$not_platform_no_reason/feature_list.json.tmp" "$not_platform_no_reason/feature_list.json"
expect_failure "must explain why platform validation is not required" bash "$VALIDATOR" "$not_platform_no_reason" --planning

# legacy workspaces that already shipped a matrix for a non-platform feature still pass
not_platform_legacy="$fixture_root/not-platform-legacy-matrix"
mkdir -p "$not_platform_legacy"
write_contract "$not_platform_legacy"
write_feature_list "$not_platform_legacy"
write_matrix "$not_platform_legacy" "Planned"
jq '.platform_validation.required = false | .platform_validation.reason = "standard SwiftUI and SwiftData on-device only"' \
  "$not_platform_legacy/feature_list.json" > "$not_platform_legacy/feature_list.json.tmp"
mv "$not_platform_legacy/feature_list.json.tmp" "$not_platform_legacy/feature_list.json"
(cd "$not_platform_legacy" && bash "$VALIDATOR" . --evaluate)

# platform-bound features must still declare the matrix field
platform_missing_matrix_field="$fixture_root/platform-missing-matrix-field"
mkdir -p "$platform_missing_matrix_field"
write_contract "$platform_missing_matrix_field"
write_feature_list "$platform_missing_matrix_field"
jq 'del(.platform_validation.capability_matrix)' \
  "$platform_missing_matrix_field/feature_list.json" > "$platform_missing_matrix_field/feature_list.json.tmp"
mv "$platform_missing_matrix_field/feature_list.json.tmp" "$platform_missing_matrix_field/feature_list.json"
expect_failure "capability_matrix is required" bash "$VALIDATOR" "$platform_missing_matrix_field" --planning

valid="$fixture_root/valid"
mkdir -p "$valid/NotesTakingAppiOSUITests"
write_contract "$valid"
write_feature_list "$valid"
write_matrix "$valid" "Verified"
printf '%s\n' 'final class PlatformTest: XCTestCase { let recognizer = SFSpeechRecognizer(locale: Locale(identifier: "en-US")) }' > "$valid/NotesTakingAppiOSUITests/PlatformTest.swift"
(cd "$valid" && bash "$VALIDATOR" . --evaluate)

unscoped_runner="$fixture_root/legacy-runner"
cp -R "$valid" "$unscoped_runner"
sed 's|-only-testing:NotesTakingAppiOSUITests/PlatformTest/realBoundary||' \
  "$unscoped_runner/test-plan.md" > "$unscoped_runner/sprint-contract.tmp"
mv "$unscoped_runner/sprint-contract.tmp" "$unscoped_runner/test-plan.md"
jq '.features[0].evidence[0].executed_command = "xcodebuild test -project NotesTakingAppiOS.xcodeproj -scheme NotesTakingAppiOS"' \
  "$unscoped_runner/feature_list.json" > "$unscoped_runner/feature_list.json.tmp"
mv "$unscoped_runner/feature_list.json.tmp" "$unscoped_runner/feature_list.json"
expect_failure "must run with xcodebuild test -only-testing:NotesTakingAppiOSUITests/<Class>" bash "$VALIDATOR" "$unscoped_runner" --evaluate

# two slices that each own a real boundary test: a slice is judged only on its own test, the
# full-feature evaluation still requires both, and a slice with no evidence of its own still fails
two_owners="$fixture_root/two-owners"
mkdir -p "$two_owners/NotesTakingAppiOSUITests"
write_contract "$two_owners"
write_feature_list "$two_owners"
write_matrix "$two_owners" "Verified"
printf '%s\n' 'final class PlatformTest: XCTestCase { let recognizer = SFSpeechRecognizer(locale: Locale(identifier: "en-US")) }' > \
  "$two_owners/NotesTakingAppiOSUITests/PlatformTest.swift"
printf '%s\n' '| TC-US-2-REAL | AC-US-2-01 | Instrumented UI | NotesTakingAppiOSUITests/LaterPlatformTest.swift#laterBoundary | fixture | real result | xcodebuild test -project NotesTakingAppiOS.xcodeproj -scheme NotesTakingAppiOS -only-testing:NotesTakingAppiOSUITests/LaterPlatformTest/laterBoundary |' >> "$two_owners/test-plan.md"
jq '.platform_validation.real_boundary_test_ids += ["TC-US-2-REAL"]
  | .platform_validation.real_boundary_test_files += ["NotesTakingAppiOSUITests/LaterPlatformTest.swift"]
  | .features += [{"id": "US-2", "acceptance_test_ids": ["TC-US-2-REAL"], "evidence": []}]' \
  "$two_owners/feature_list.json" > "$two_owners/feature_list.json.tmp"
mv "$two_owners/feature_list.json.tmp" "$two_owners/feature_list.json"
(cd "$two_owners" && bash "$VALIDATOR" . --evaluate --slice US-1) | grep -Fq "real platform boundary evidence are present"
expect_failure "TC-US-2-REAL has no successful direct-runner evidence" bash "$VALIDATOR" "$two_owners" --evaluate
expect_failure "TC-US-2-REAL has no successful direct-runner evidence" bash "$VALIDATOR" "$two_owners" --evaluate --slice US-2

echo "PASS: platform evidence validator accepts reason-only non-platform features, defers non-owning slices, scopes owning slices to their own boundary tests, and rejects missing matrices, unavailable runtimes, fake-only tests, and boundary owners without evidence."
