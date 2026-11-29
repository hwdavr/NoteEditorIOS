#!/usr/bin/env bash
# Contract test for the iOS screen-frame review-capture rule in check-ui-contract.py: a screen-frame
# state's review capture must launch the shipped app, take a full-screen simulator screenshot, and keep
# it as an XCTAttachment. A placeholder capture file without the method is left to the existence check.
set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../.." && pwd)"
FIXTURE="$(mktemp -d "${TMPDIR:-/tmp}/ui-screen-frame-capture.XXXXXX")"
trap 'rm -rf "$FIXTURE"' EXIT
mkdir -p "$FIXTURE/NotesTakingAppiOSUITests"

python3 - "$REPO_ROOT/harness/scripts/check-ui-contract.py" "$FIXTURE" <<'PY'
import importlib.util
import sys
from pathlib import Path

checker_path, root = Path(sys.argv[1]), Path(sys.argv[2])
spec = importlib.util.spec_from_file_location("check_ui_contract", checker_path)
module = importlib.util.module_from_spec(spec)
spec.loader.exec_module(module)
target = "NotesTakingAppiOSUITests/EditorReviewCaptureTests.swift#testEditorEmpty"
source = root / "NotesTakingAppiOSUITests/EditorReviewCaptureTests.swift"

VALID = '''import XCTest

final class EditorReviewCaptureTests: XCTestCase {
    func testEditorEmpty() {
        let app = XCUIApplication()
        app.launchArguments += ["-fixture", "editor-empty"]
        app.launch()
        XCTAssertTrue(app.otherElements["editor_root"].waitForExistence(timeout: 5))
        let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
'''


def expect(text, message):
    source.write_text(text)
    try:
        module.validate_screen_frame_capture(root, target, "editor-empty", "Empty editor; toolbar")
    except ValueError as error:
        if message is None or message not in str(error):
            sys.exit(f"FAIL: unexpected rejection: {error}")
        return
    if message is not None:
        sys.exit(f"FAIL: capture without {message!r} was accepted")


expect(VALID, None)
expect(VALID.replace("        app.launch()\n", "").replace("let app = XCUIApplication()", "let app = hostApp"),
       "does not launch the shipped app")
expect(VALID.replace("XCUIScreen.main.screenshot()", "app.otherElements[\"editor_root\"].label"),
       "must take a full-screen simulator screenshot")
expect(VALID.replace("XCTAttachment(screenshot: ", "String(describing: ").replace("add(attachment)", "print(attachment)"),
       "must keep the screenshot as an XCTAttachment")
# A capture file that does not declare the method yet is left to the test-source existence check.
source.write_text("import XCTest\n\nfinal class EditorReviewCaptureTests: XCTestCase {}\n")
module.validate_screen_frame_capture(root, target, "editor-empty", "Empty editor")
print("PASS: iOS screen-frame captures must launch the shipped app and keep a full-screen screenshot attachment.")
PY
