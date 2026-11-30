#!/usr/bin/env python3
"""Source-level evidence contracts for iOS test methods (XCTest / XCUITest / Swift Testing).

iOS counterpart of the Android `kotlin_ast_checker.py` journey, rendered-output, and ime-boundary
modes. Swift sources are scanned with comment- and string-aware token matching, not a full parser:
the contracts below only need to know which calls a test method makes.

Modes:
  journey          A navigation regression uses the shipped app: XCUIApplication launch, a real
                   gesture, a return boundary, then a post-return element query with an assertion.
  rendered-output  A rich-text appearance claim asserts the rendered attributed-string styles.
  ime-boundary     An IME (software keyboard) geometry claim drives the real keyboard in the shipped
                   app and measures controls against the keyboard frame.
"""
import argparse
import re
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import swift_test_source  # noqa: E402

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
import platform_adapter  # noqa: E402  (harness/platform_adapter.py: the app's Xcode names)

UI_TEST_TARGET = platform_adapter.UI_TEST_TARGET
TEST_TARGETS = (platform_adapter.UNIT_TEST_TARGET, UI_TEST_TARGET)

RENDERED_RICH_TEXT_CLAIM_PATTERN = re.compile(
    r"(?:"
    r"\bvisibl\w*\b.{0,120}\b(?:bold|italic|underline|strikethrough|code|monospace|text|style|appearance)\b|"
    r"\brender\w*\s+(?:the\s+)?(?:bold|italic|underline|strikethrough|code|monospace|styled|formatted|marked|"
    r"rich[\s-]+text|inline[\s-]+(?:marks?|formatting)|text\s+appearance|appearance)\b|"
    r"\b(?:bold|italic|underline|strikethrough|code|monospace)\b.{0,120}\b(?:style|appearance|render\w*|"
    r"visibl\w*|display\w*|shown|font|weight)\b|"
    r"\b(?:text|range)\s+(?:differs|changes)\b|"
    r"\b(?:marked|formatted|styled)\s+text\b|"
    r"\btext\b.{0,80}\b(?:appearance|style|pixel)\w*\b|"
    r"\b(?:rich[\s-]+text|inline[\s-]+marks?|inline[\s-]+formatting?)\b.{0,120}\b(?:render|appear|style|visual|pixel)\w*\b"
    r")",
    re.IGNORECASE,
)


class Result:
    def __init__(self):
        self.violations = []

    def add(self, path, line, message):
        self.violations.append(f"{path}:{line}: {message}")

    def finish(self, label):
        for violation in self.violations:
            print(f"  ✗ {violation}")
        if self.violations:
            print(f"FAIL: {label} ({len(self.violations)} violation(s))")
            return 1
        print(f"PASS: {label}")
        return 0


def strip_comments_and_strings(source: str) -> str:
    """Blank out comments and string literal contents so tokens inside them never count as calls."""
    out, i, n = [], 0, len(source)
    while i < n:
        if source.startswith("//", i):
            j = source.find("\n", i)
            j = n if j < 0 else j
            out.append(" " * (j - i)); i = j
        elif source.startswith("/*", i):
            j = source.find("*/", i + 2)
            j = n if j < 0 else j + 2
            out.append(re.sub(r"[^\n]", " ", source[i:j])); i = j
        elif source.startswith('"""', i):
            j = source.find('"""', i + 3)
            j = n if j < 0 else j + 3
            out.append('"' + re.sub(r"[^\n]", " ", source[i + 1:j - 1]) + '"'); i = j
        elif source[i] == '"':
            j = i + 1
            while j < n and source[j] != '"' and source[j] != "\n":
                j += 2 if source[j] == "\\" else 1
            j = min(j + 1, n)
            out.append('"' + " " * max(j - i - 2, 0) + '"'); i = j
        else:
            out.append(source[i]); i += 1
    return "".join(out)


class SwiftTest:
    """One test method: its line, attributes, enclosing type text, and body (comments/strings blanked)."""

    def __init__(self, path: Path, method: str):
        self.path = path
        raw = path.read_text(encoding="utf-8")
        self.code = strip_comments_and_strings(raw)
        self.raw = raw
        match = re.search(
            rf"(?m)^[ \t]*((?:@\w+(?:\([^)]*\))?\s+)*)(?:(?:public|private|internal|fileprivate|final|override|"
            rf"static|class|nonisolated|@MainActor)\s+)*func\s+{re.escape(method)}\s*\(", self.code)
        self.found = match is not None
        if not match:
            return
        self.line = self.code[:match.start()].count("\n") + 1
        preceding = "\n".join(self.code[:match.start()].splitlines()[-6:])
        self.attributes = match.group(1) + "\n" + preceding
        open_brace = self.code.find("{", match.end())
        depth, end = 0, len(self.code)
        for index in range(open_brace, len(self.code)):
            if self.code[index] == "{":
                depth += 1
            elif self.code[index] == "}":
                depth -= 1
                if depth == 0:
                    end = index
                    break
        self.body = self.code[open_brace + 1:end]
        self.body_offset = open_brace + 1
        self.is_xctest = method.startswith("test") and re.search(r":\s*XCTestCase\b", self.code) is not None
        self.is_swift_testing = re.search(r"@Test\b", self.attributes) is not None

    def helpers_text(self) -> str:
        """Body of the test plus every same-file helper function it calls (one level of indirection)."""
        names = set(re.findall(r"\b([a-z]\w*)\s*\(", self.body))
        texts = [self.body]
        for name in names:
            helper = re.search(rf"func\s+{re.escape(name)}\s*\([^{{]*\{{", self.code)
            if helper:
                depth, start = 0, helper.end() - 1
                for index in range(start, len(self.code)):
                    if self.code[index] == "{":
                        depth += 1
                    elif self.code[index] == "}":
                        depth -= 1
                        if depth == 0:
                            texts.append(self.code[start + 1:index])
                            break
        return "\n".join(texts)


def load_test(root: Path, test_file: str, method: str, result: Result, require_ui_target: bool):
    path = Path(test_file)
    path = (path if path.is_absolute() else root / path).resolve()
    try:
        relative = path.relative_to(root.resolve()).as_posix()
    except ValueError:
        result.add(path, 1, "test file must stay inside the project")
        return None
    targets = (UI_TEST_TARGET,) if require_ui_target else TEST_TARGETS
    if not any(relative.startswith(f"{target}/") for target in targets) or not relative.endswith(".swift"):
        result.add(relative, 1, f"test must be a Swift source under {' or '.join(targets)}/")
    if not path.is_file():
        result.add(relative, 1, "test file is missing")
        return None
    test = SwiftTest(path, method)
    if not test.found:
        result.add(relative, 1, f"test method '{method}' is missing")
        return None
    ok, reason, _line = swift_test_source.analyze(root, relative, method)
    if not ok:
        result.add(relative, test.line, reason)
    return test


def first_index(text: str, pattern: str) -> int:
    match = re.search(pattern, text)
    return match.start() if match else -1


LAUNCH = r"\bXCUIApplication\s*\(|\bapp\.launch\s*\(|\.launch\s*\(\s*\)"
GESTURES = r"\.(?:tap|doubleTap|press|typeText|swipe(?:Up|Down|Left|Right)|pinch|rotate|adjust|twoFingerTap)\s*\("
RETURNS = (r"navigationBars\b[^\n]*\.buttons\b[^\n]*\.(?:tap|firstMatch)|\bbackButton\b|\.swipeRight\s*\(|"
           r"buttons\s*\[\s*\"Back\"\s*\]|\bpopToRoot|\bdismiss\s*\(")
FINDERS = (r"\b(?:buttons|staticTexts|otherElements|textFields|textViews|cells|images|navigationBars|"
           r"switches|sheets|alerts|descendants|collectionViews|tables|scrollViews)\s*[\[(.]")
ASSERTIONS = r"\bXCTAssert\w*\s*\(|#expect\s*\(|#require\s*\(|\bXCTFail\s*\(|\bwaitForExistence\s*\("
ISOLATED_HOST = re.compile(r"launch(?:Arguments|Environment)\b[^\n]*(?:host|preview|isolated|fixtureScreen|screenUnderTest)",
                           re.IGNORECASE)


def run_journey(args) -> int:
    root = args.project_root.resolve()
    result = Result()
    print("== Production Journey Contract (iOS) ==")
    test = load_test(root, args.test_file, args.test_method, result, require_ui_target=True)
    if test is not None:
        body = test.helpers_text()
        rel = Path(args.test_file).as_posix()
        if not re.search(LAUNCH, body) and not re.search(LAUNCH, test.code):
            result.add(rel, test.line, "journey must launch the shipped app with XCUIApplication().launch()")
        # XCUITest always starts the shipped @main entry; the iOS equivalent of replacing production
        # content is a launch argument/environment that boots an isolated screen host or preview.
        if ISOLATED_HOST.search(test.raw):
            result.add(rel, test.line, "journey must not replace the production entry with an isolated screen host "
                                       "(launch argument/environment selecting a host, preview, or isolated screen)")
        gesture = first_index(test.body, GESTURES)
        if gesture < 0:
            result.add(rel, test.line, "journey must perform a real UI gesture (tap, typeText, swipe, press)")
        else:
            after_gesture = test.body[gesture + 1:]
            explicit = first_index(after_gesture, RETURNS)
            second = first_index(after_gesture, GESTURES)
            boundary = explicit if explicit >= 0 else second
            if boundary < 0:
                result.add(rel, test.line, "journey must prove a return boundary with back/dismiss or a second UI gesture")
            else:
                post = after_gesture[boundary + 1:]
                finder = first_index(post, FINDERS)
                if finder < 0:
                    result.add(rel, test.line, "journey must query a visible post-return element")
                if first_index(post[max(finder, 0):], ASSERTIONS) < 0:
                    result.add(rel, test.line, "journey must assert the visible result after returning")
    return result.finish("production journey contract")


def run_rendered_output(args) -> int:
    claim = args.claim or ""
    has_claim = RENDERED_RICH_TEXT_CLAIM_PATTERN.search(claim) is not None
    if not args.require_source and not has_claim:
        print(f"SKIP: {args.test_file}#{args.test_method} has no explicit rich-text rendered-appearance claim.")
        return 0
    root = args.project_root.resolve()
    result = Result()
    print("== Rendered Output Contract (iOS) ==")
    test = load_test(root, args.test_file, args.test_method, result, require_ui_target=False)
    if test is not None and has_claim:
        body = test.helpers_text()
        style_evidence = re.search(
            r"\bAttributedString\b|\bNSAttributedString\b|\.runs\b|\binlinePresentationIntent\b|\bInlinePresentationIntent\b|"
            r"\.symbolicTraits\b|\.traitBold\b|\.traitItalic\b|\bunderlineStyle\b|\bstrikethroughStyle\b|"
            r"NSAttributedString\.Key\b|\.font\b", body)
        if not re.search(ASSERTIONS, body) or not style_evidence:
            result.add(Path(args.test_file).as_posix(), test.line,
                       "rendered appearance claims must assert the rendered attributed-string styles (runs / "
                       "inlinePresentationIntent / font traits); pixel goldens are retired")
    return result.finish("rendered rich-text appearance contract")


def run_ime_boundary(args) -> int:
    root = args.project_root.resolve()
    result = Result()
    print("== IME Production Boundary (iOS) ==")
    test = load_test(root, args.test_file, args.test_method, result, require_ui_target=True)
    if test is not None:
        rel = Path(args.test_file).as_posix()
        proof = test.helpers_text()

        def reject(message):
            result.add(rel, test.line, message)

        if not re.search(LAUNCH, proof) and not re.search(LAUNCH, test.code):
            reject("IME boundary must launch the shipped app with XCUIApplication().launch()")
        if ISOLATED_HOST.search(test.raw):
            reject("IME boundary must not replace production content with an isolated screen host")
        if re.search(r"\bXCTSkip\b|\bthrow\s+XCTSkip|\.disabled\s*\(|@Test\s*\([^)]*\.disabled", test.code):
            reject("IME boundary cannot skip the declared runtime")
        if not re.search(r"\bkeyboards\b", proof):
            reject("IME boundary must observe the real software keyboard (app.keyboards)")
        if not re.search(r"\bwaitForExistence\s*\(|\bwaitForNonExistence\s*\(|XCTNSPredicateExpectation|\bexpectation\s*\(", proof):
            reject("IME boundary must wait for keyboard visibility explicitly")
        if not re.search(r"\.frame\b", proof):
            reject("IME boundary must measure production controls in window coordinates (element .frame)")
        if args.transition == "open":
            if not re.search(r"\.tap\s*\(", proof):
                reject("IME open boundary must focus the real input with a UI gesture")
            if not re.search(ASSERTIONS, proof) or not re.search(r"(?:<=|>=|<|>)", proof):
                reject("IME open boundary must assert control bounds against the real keyboard edge")
        else:
            if not re.search(r"typeText\s*\(\s*\"\\n\"|keyboards\b[^\n]*buttons|\.swipeDown\s*\(|"
                             r"resignFirstResponder|\.tap\s*\(", proof):
                reject("IME dismissal boundary must dismiss the real keyboard")
            if not re.search(r"\bXCTAssert(?:Equal|EqualWithAccuracy|True|False)\s*\(|#expect\s*\(", proof):
                reject("IME dismissal boundary must assert restored geometry")
    return result.finish("IME production boundary")


def main():
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    sub = parser.add_subparsers(dest="mode", required=True)
    for name in ("journey", "rendered-output", "ime-boundary"):
        p = sub.add_parser(name)
        p.add_argument("--project-root", type=Path, default=Path(__file__).resolve().parents[2])
        p.add_argument("--test-file", required=True)
        p.add_argument("--test-method", required=True)
        if name == "journey":
            p.add_argument("--production-entry", default="")
        if name == "rendered-output":
            p.add_argument("--claim", default="")
            p.add_argument("--require-source", action="store_true")
        if name == "ime-boundary":
            p.add_argument("--production-entry", default="")
            p.add_argument("--transition", choices=("open", "dismiss"), default="open")
    args = parser.parse_args()
    return {"journey": run_journey, "rendered-output": run_rendered_output, "ime-boundary": run_ime_boundary}[args.mode](args)


if __name__ == "__main__":
    sys.exit(main())
