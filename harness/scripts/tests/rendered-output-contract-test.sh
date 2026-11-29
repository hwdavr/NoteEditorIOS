#!/usr/bin/env bash
# Contract test for the iOS rendered rich-text evidence checker (swift_contract_checker.py rendered-output).

set -euo pipefail

REPO_ROOT="$(cd "$(dirname "$0")/../../.." && pwd)"
VALIDATOR="$REPO_ROOT/harness/scripts/check-rendered-output-contract.sh"
FIXTURE_ROOT="$(mktemp -d "${TMPDIR:-/tmp}/rendered-output-contract.XXXXXX")"
trap 'rm -rf "$FIXTURE_ROOT"' EXIT

SOURCE_DIR="$FIXTURE_ROOT/NotesTakingAppiOSTests"
SOURCE_FILE="$SOURCE_DIR/RenderedOutputTests.swift"
mkdir -p "$SOURCE_DIR"

expect_failure() {
  local expected="$1"
  shift
  local output
  if output=$("$@" 2>&1); then
    echo "FAIL: rendered-output validator unexpectedly accepted fixture" >&2
    exit 1
  fi
  printf '%s\n' "$output" | grep -Fq "$expected" || {
    echo "$output" >&2
    echo "FAIL: validator did not report '$expected'" >&2
    exit 1
  }
}

check() {
  bash "$VALIDATOR" --project-root "$FIXTURE_ROOT" --test-file "$SOURCE_FILE" --test-method "$1" --claim "$2" "${@:3}"
}

# State-only: the model's marks are not the rendered text.
cat > "$SOURCE_FILE" <<'SWIFT'
import XCTest

final class RenderedOutputTests: XCTestCase {
    func testMarkedTextIsRendered() {
        let marks = ["bold"]
        XCTAssertTrue(marks.contains("bold"))
    }
}
SWIFT
expect_failure "must assert the rendered attributed-string styles" check testMarkedTextIsRendered "following text visibly inherits Bold"
expect_failure "must assert the rendered attributed-string styles" check testMarkedTextIsRendered "renders rich text"

# Style APIs mentioned only in comments or strings are not evidence.
cat > "$SOURCE_FILE" <<'SWIFT'
import XCTest

final class RenderedOutputTests: XCTestCase {
    func testMarkedTextIsRendered() {
        // text.runs and inlinePresentationIntent in a comment are not evidence.
        let note = "AttributedString runs"
        XCTAssertFalse(note.isEmpty)
    }
}
SWIFT
expect_failure "must assert the rendered attributed-string styles" check testMarkedTextIsRendered "marked text appearance differs"

# A pixel difference between two screenshots is not style evidence.
cat > "$SOURCE_FILE" <<'SWIFT'
import XCTest

final class RenderedOutputTests: XCTestCase {
    func testMarkedTextIsRendered() {
        let app = XCUIApplication()
        let plain = app.staticTexts["plain"].screenshot().pngRepresentation
        let marked = app.staticTexts["marked"].screenshot().pngRepresentation
        XCTAssertNotEqual(plain, marked)
    }
}
SWIFT
expect_failure "pixel goldens are retired" check testMarkedTextIsRendered "marked text appearance differs"

# The rendered attributed string's runs carry the claimed style (Swift Testing).
cat > "$SOURCE_FILE" <<'SWIFT'
import Foundation
import Testing

struct RenderedOutputTests {
    @Test
    func markedTextIsRendered() throws {
        let rendered = try AttributedString(markdown: "**bold** tail")
        #expect(rendered.runs.contains { $0.inlinePresentationIntent == .stronglyEmphasized })
    }
}
SWIFT
check markedTextIsRendered "marked text appearance differs" >/dev/null

# Unrelated UI claims are not over-blocked.
cat > "$SOURCE_FILE" <<'SWIFT'
import XCTest

final class RenderedOutputTests: XCTestCase {
    func testToolbarIsVisible() {
        XCTAssertTrue(true)
    }
}
SWIFT
check testToolbarIsVisible "toolbar is visible" --require-source >/dev/null
check testToolbarIsVisible "The toolbar pixel screenshot matches the approved chrome" --require-source >/dev/null
check testToolbarIsVisible "newly typed text inherits exactly Bold" --require-source >/dev/null

# A non-test method is rejected when source evidence is required.
cat > "$SOURCE_FILE" <<'SWIFT'
import XCTest

final class RenderedOutputTests: XCTestCase {
    func helperIsNotATest() {}
}
SWIFT
expect_failure "is not an XCTest" check helperIsNotATest "toolbar is visible" --require-source

echo "PASS: iOS rendered-output contract rejects state-only, comment-only, and pixel-diff evidence; accepts attributed-string run assertions; does not over-block unrelated UI claims."
