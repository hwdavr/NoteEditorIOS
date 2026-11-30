#!/usr/bin/env bash
# Contract test for the repository-wide source-rule bundle.
# It proves the bundle forces --all scans and still runs every checker after a
# violation, instead of reproducing the old changed-file false pass.

set -euo pipefail
. "$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)/ios-targets.sh"   # IOS_* Xcode names from harness/platform_adapter.py
. "$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)/harness-common.sh"

REPO_ROOT="$(cd "$(dirname "$0")/../../.." && pwd)"
BUNDLE="$REPO_ROOT/harness/scripts/check-full-source-rules.sh"
fixture_root="$(mktemp -d "${TMPDIR:-/tmp}/full-source-rules-test.XXXXXX")"
trap 'rm -rf "$fixture_root"' EXIT

fail() {
  echo "FAIL: $1" >&2
  exit 1
}

[ -x "$BUNDLE" ] || fail "bundle is missing or not executable"
[ -f "${BUNDLE%.sh}.ps1" ] || fail "native PowerShell bundle is missing"
[ -f "${BUNDLE%.sh}.cmd" ] || fail "native Command Prompt bundle is missing"
grep -Fq 'check-full-source-rules.ps1' "${BUNDLE%.sh}.cmd" \
  || fail "Command Prompt launcher does not invoke the PowerShell bundle"
grep -Fq '$ErrorActionPreference = "Continue"' "${BUNDLE%.sh}.ps1" \
  || fail "PowerShell bundle would stop before aggregating checker failures"

for required_file in \
  "$REPO_ROOT/AGENTS.md" \
  "$HARNESS_COMMON_ROOT/.agents/workflows/sliced-lane-generator.md" \
  "$HARNESS_COMMON_ROOT/.agents/workflows/harness-evaluation.md" \
  "$HARNESS_COMMON_ROOT/.agents/workflows/harness-fix.md" \
  "$HARNESS_COMMON_ROOT/.agents/skills/code-quality-fix/SKILL.md" \
  "$REPO_ROOT/.agents/skills/ios-code-quality-checks/SKILL.md" \
  "$REPO_ROOT/.agents/skills/ios-code-review/SKILL.md" \
  "$REPO_ROOT/.agents/gates/ci-checks.md" \
  "$REPO_ROOT/.agents/gates/review-checklist.md" \
  "$HARNESS_COMMON_ROOT/harness/templates/code-review-template.md" \
  "$HARNESS_COMMON_ROOT/harness/templates/summary-template.md" \
  "$HARNESS_COMMON_ROOT/harness/templates/clean-state-checklist-template.md" \
  "$HARNESS_COMMON_ROOT/harness/templates/evaluator-rubric-template.md" \
  "$HARNESS_COMMON_ROOT/.agents/gates/ci-checks.md"; do
  # No .harness/README.md in the split layout.
  [ -f "$required_file" ] || fail "missing source-rule integration file: $required_file"
  grep -Fq 'check-full-source-rules.sh' "$required_file" \
    || fail "source-rule bundle is not wired into: $required_file"
done

for checker in \
  check-architecture-rules.sh \
  check-swiftui-rules.sh \
  check-localization-rules.sh; do
  grep -Fq "$checker" "$BUNDLE" || fail "bundle does not invoke $checker"
done
grep -Fq -- '--all' "$BUNDLE" || fail "bundle does not force full-source scans"
grep -Fq 'failed=0' "$BUNDLE" || fail "bundle does not aggregate checker failures"
grep -Fq 'check-ai-security-rules.sh' "$BUNDLE" \
  || fail "bundle does not invoke the AI security evaluator"
grep -Fq 'check-ui-test-http-boundary.sh' "$BUNDLE" \
  || fail "bundle does not invoke the UI-test HTTP boundary checker"
grep -Fq 'ai-security-rules-contract-test.sh' "$BUNDLE" \
  || fail "bundle does not invoke the AI security contract test"

security_rule="$REPO_ROOT/.agents/rules/ios-security.md"
[ -f "$security_rule" ] || fail "iOS security code rules file is missing"
grep -Fq 'untrusted' "$security_rule" \
  || fail "iOS security code rules do not define an untrusted-input boundary"
grep -Fq 'App Transport Security' "$security_rule" \
  || fail "iOS security code rules do not define ATS policy"
grep -Fq 'WKWebView' "$security_rule" \
  || fail "iOS security code rules do not define WKWebView policy"
grep -Fq 'check-ai-security-rules.sh' "$security_rule" \
  || fail "iOS security code rules do not identify the mechanical evaluator"
grep -Fq 'rule `SEC`' "$REPO_ROOT/AGENTS.md" \
  || fail "root context map does not index iOS security code rules"
COMMON_ROOT="$(cd "$REPO_ROOT/.." && pwd)"
[ -f "$COMMON_ROOT/harness/scripts/resolve-rules.py" ] \
  || fail "common harness rule resolver is missing; check out ios inside mobile-harness-engineering"
[ "$(python3 "$COMMON_ROOT/harness/scripts/resolve-rules.py" --platform ios SEC)" = "ios/.agents/rules/ios-security.md" ] \
  || fail "rule registry does not resolve iOS rule SEC to ios-security.md"
grep -Fq 'rule `SEC`' "$REPO_ROOT/.agents/skills/security-and-hardening/SKILL.md" \
  || fail "security hardening skill does not defer to iOS security code rules"
grep -Fq 'rule `SEC`' "$REPO_ROOT/.agents/gates/review-checklist.md" \
  || fail "review checklist does not require iOS security code rules when triggered"

mkdir -p "$fixture_root/${IOS_APP_TARGET}/Views"
mkdir -p "$fixture_root/${IOS_UNIT_TEST_TARGET}"

cat > "$fixture_root/${IOS_APP_TARGET}/Views/ExistingViolation.swift" <<'SWIFT'
import SwiftUI

struct ExistingViolation: View {
    var body: some View {
        VStack { ForEach(items) { _ in Button("Tap") {} } }
        Color.red
    }
}
SWIFT

# Commit the violating source so a changed-file scan would see zero files. The
# bundle must still find it because it explicitly requests a full baseline scan.
git -C "$fixture_root" init -q
git -C "$fixture_root" config user.email harness-contract@example.invalid
git -C "$fixture_root" config user.name harness-contract
git -C "$fixture_root" add ${IOS_APP_TARGET}
git -C "$fixture_root" commit -qm baseline

if output=$(bash "$BUNDLE" --project-root "$fixture_root" 2>&1); then
  echo "$output" >&2
  fail "bundle accepted a full-source violation"
fi

for expected in \
  "Architecture rules (full source)" \
  "SwiftUI rules (full source)" \
  "Localization rules (full source)" \
  "Navigation rules (full source)" \
  "Test assertion rules (full test source)" \
  "UI-test HTTP boundary" \
  "UI-test HTTP boundary contract" \
  "AI security rules" \
  "AI security rule contract"; do
  printf '%s\n' "$output" | grep -Fq ">> $expected" \
    || { echo "$output" >&2; fail "bundle did not run $expected"; }
done

printf '%s\n' "$output" | grep -Fq 'full-source rules bundle (one or more checkers failed)' \
  || { echo "$output" >&2; fail "bundle did not report an aggregate failure"; }

echo "PASS: full-source rules bundle scans untouched source and aggregates all checker failures."
