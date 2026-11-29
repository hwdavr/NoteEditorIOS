#!/usr/bin/env bash
# Locate the common (platform-neutral) harness that owns workflows, common rules/skills,
# templates, and common scripts. This app is a submodule of mobile-harness-engineering, so the
# common harness is normally two directories above the app root.
#
# Source this file; it exports:
#   HARNESS_COMMON_ROOT     root of the common harness (override by exporting it first)
#   HARNESS_COMMON_SCRIPTS  "$HARNESS_COMMON_ROOT/harness/scripts"
# It fails loudly when the common harness cannot be found: a platform gate that needs a
# common script must never pass without running it.

_harness_app_root="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"

_harness_is_common_root() {
  [ -f "$1/AGENTS.md" ] \
    && [ -d "$1/.agents/workflows" ] \
    && [ -f "$1/harness/scripts/check-feature-lifecycle.sh" ]
}

if [ -n "${HARNESS_COMMON_ROOT:-}" ]; then
  _harness_is_common_root "$HARNESS_COMMON_ROOT" || {
    echo "FAIL: HARNESS_COMMON_ROOT=$HARNESS_COMMON_ROOT is not a common harness checkout" >&2
    return 1 2>/dev/null || exit 1
  }
elif _harness_is_common_root "$_harness_app_root/../.."; then
  HARNESS_COMMON_ROOT="$(cd "$_harness_app_root/../.." && pwd)"
else
  echo "FAIL: common harness not found above $_harness_app_root; check out mobile-harness-engineering" >&2
  echo "      with this app as a submodule, or export HARNESS_COMMON_ROOT=<path to it>" >&2
  return 1 2>/dev/null || exit 1
fi

HARNESS_COMMON_ROOT="$(cd "$HARNESS_COMMON_ROOT" && pwd)"
HARNESS_COMMON_SCRIPTS="$HARNESS_COMMON_ROOT/harness/scripts"
export HARNESS_COMMON_ROOT HARNESS_COMMON_SCRIPTS
unset _harness_app_root

# Product docs (tracker, design system, journey registry, reference components) live in the common
# harness. A project root that carries its own docs/product/ (e.g. a contract fixture) keeps using it;
# the app roots have no docs/product/.
harness_product_root() {
  if [ -d "$1/docs/product" ]; then
    (cd "$1" && pwd)
  else
    printf '%s\n' "$HARNESS_COMMON_ROOT"
  fi
}
