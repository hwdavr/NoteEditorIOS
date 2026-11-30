"""iOS platform facts for the common workflow gates (mobile-harness-engineering/harness/scripts).

The common gates own the workflow logic; this module owns what is iOS-specific: Swift source and
test-target paths, `xcodebuild test -only-testing` commands, xcresult / JUnit result parsing, and
the Swift source checker. It is loaded by harness/scripts/lib/harness_platform.py in the common harness,
which puts this app's harness/scripts/ on sys.path (for swift_test_source).

Messages are part of the contract: the common contract tests assert them.
"""

import json
import re
import subprocess
import xml.etree.ElementTree as ET
from pathlib import Path

NAME = "ios"
LANGUAGE = "Swift"
# Source checker in harness/scripts/ (journey, rendered-output, ime-boundary subcommands).
SOURCE_CHECKER = "swift_contract_checker.py"
UI_COMPARISON_SCRIPT = "ui-comparison.py"
# The one place this app's Xcode names are written down. Every iOS harness script (here and in the
# common harness) reads them from this module; run `python3 harness/platform_adapter.py <NAME>`.
APP_TARGET = "NotesTakingAppiOS"
UNIT_TEST_TARGET = f"{APP_TARGET}Tests"
UI_TEST_TARGET = f"{APP_TARGET}UITests"
XCODE_PROJECT = f"{APP_TARGET}.xcodeproj"
XCODE_SCHEME = APP_TARGET
TEST_TARGETS = (UNIT_TEST_TARGET, UI_TEST_TARGET)
MAIN_SOURCE_DIR = APP_TARGET
ASSET_ROOTS = [f"{APP_TARGET}/assets", f"{APP_TARGET}/Resources"]
ASSET_URL_PREFIX = "file:///android_asset/"
# No single routes file yet: --check-coverage needs --destinations-file.
DESTINATIONS_FILE = ""
XCODEBUILD_DESTINATION = ["-project", XCODE_PROJECT, "-scheme", XCODE_SCHEME,
                          "-destination", "platform=iOS Simulator,name=iPhone 16"]

_GOLDEN = re.compile(r"record(?:ing)?Snapshot|isRecording\s*=\s*true|SNAPSHOT_RECORD")
_FUNC = re.compile(r"^\s*(?:@[A-Za-z]+[^ ]*\s+)*(?:(?:public|private|internal|fileprivate|final|override|static)\s+)*"
                   r"func\s+[A-Za-z_][A-Za-z0-9_]*\s*\(")


def asset_candidates(relative_path):
    """Paths (relative to the app root) where a declared file:///android_asset/ path may live."""
    candidates = [f"{root}/{relative_path}" for root in ASSET_ROOTS]
    return candidates + [f"{APP_TARGET}/Resources/Mermaid/{Path(relative_path).name}"]


def _only_testing(test_file, method):
    bundle, suite = test_file.split("/", 1)[0], Path(test_file).stem
    return rf"-only-testing:{re.escape(bundle)}/{re.escape(suite)}(?:/{re.escape(method)}(?:\(\))?)?(?:[\s\"'`]|$)"


def _xcresult_cases(bundle):
    """(test bundle, identifier, result) for every test case in an .xcresult bundle."""
    raw = subprocess.run(["xcrun", "xcresulttool", "get", "test-results", "tests", "--path", str(bundle)],
                         capture_output=True, text=True)
    if raw.returncode:
        raise ValueError(f"cannot read xcresult {bundle}: {raw.stderr.strip()}")
    cases = []

    def walk(node, name):
        if node.get("nodeType", "").endswith("test bundle"):
            name = node.get("name", "")
        if node.get("nodeType") == "Test Case":
            cases.append((name, node.get("nodeIdentifier", ""), node.get("result", "")))
        for child in node.get("children", []):
            walk(child, name)

    for node in json.loads(raw.stdout).get("testNodes", []):
        walk(node, "")
    return cases


# ---------------------------------------------------------------------------------------------
# Acceptance-test traceability (sliced lane: check-acceptance-test-traceability.sh)
# ---------------------------------------------------------------------------------------------
ACCEPTANCE_TARGET_EXAMPLE = f"{UNIT_TEST_TARGET}/.../ClassTests.swift#method"


def acceptance_target_error(test_id, test_file):
    if not re.fullmatch(rf"(?:{UNIT_TEST_TARGET}|{UI_TEST_TARGET})/.*\.swift", test_file):
        return f"{test_id} test file must be under {UNIT_TEST_TARGET}/ or {UI_TEST_TARGET}/"
    return None


def acceptance_command_error(test_id, test_file, test_method, command):
    bundle, suite = test_file.split("/", 1)[0], Path(test_file).stem
    if not re.search(r"(?:^|\s)xcodebuild\s", command):
        return f"{test_id} exact command must run xcodebuild"
    if not re.search(r"\stest(?:\s|$)", command):
        return f"{test_id} exact command must run the xcodebuild test action"
    if not re.search(_only_testing(test_file, test_method), command):
        return f"{test_id} exact command must select -only-testing:{bundle}/{suite}"
    if _GOLDEN.search(command):
        return (f"{test_id} records a screenshot golden; visual approval is the ui-verification "
                "conformance review, not a pixel gate")
    return None


def acceptance_evidence_matches(test_file, test_method, command):
    return re.search(_only_testing(test_file, test_method), command) is not None


def _method_line(lines, method):
    pattern = re.compile(rf"^\s*(?:@[A-Za-z]+(?:\([^)]*\))?\s+)*"
                         rf"(?:(?:public|private|internal|fileprivate|final|override|static|nonisolated)\s+)*"
                         rf"func\s+{re.escape(method)}\s*\(")
    return next((index for index, line in enumerate(lines) if pattern.search(line)), None)


def test_method_source_error(root, test_id, test_file, test_method):
    """The declared method exists and is an XCTest (test… in an XCTestCase subclass) or @Test."""
    import swift_test_source
    lines = (Path(root) / test_file).read_text(encoding="utf-8").splitlines()
    if _method_line(lines, test_method) is None:
        return f"{test_id} declared test method is missing: {test_file}#{test_method}"
    ok, reason, _line = swift_test_source.analyze(Path(root), test_file, test_method)
    if not ok:
        return (f"{test_id} declared method is not an XCTest (test… in an XCTestCase subclass) or @Test: "
                f"{test_file}#{test_method} ({reason})")
    return None


def test_method_source(root, test_file, test_method):
    """Source of the method, up to the next function declaration."""
    lines = (Path(root) / test_file).read_text(encoding="utf-8").splitlines()
    index = _method_line(lines, test_method)
    if index is None:
        return ""
    body = [lines[index]]
    for line in lines[index + 1:]:
        if _FUNC.search(line):
            break
        body.append(line)
    return "\n".join(body)


# ---------------------------------------------------------------------------------------------
# Single-lane acceptance traceability (check-single-lane-traceability.py)
# ---------------------------------------------------------------------------------------------
SINGLE_LANE_RENDERED_OUTPUT = False


def single_lane_target(test_id, filename, method):
    if not re.fullmatch(rf"({'|'.join(TEST_TARGETS)})/[\w/]+\.swift", filename) or not re.fullmatch(r"[A-Za-z_]\w*", method):
        return f"{test_id} has invalid test target (expected <TestTarget>/…/<Suite>.swift#<method>)"
    return None


def single_lane_command_error(test_id, filename, method, command):
    target, suite = filename.split("/", 1)[0], Path(filename).stem
    if not re.search(r"(?:^|\s)xcodebuild\s", command) or not re.search(r"\stest(?:\s|$)", command) \
            or not re.search(_only_testing(filename, method), command):
        return f"{test_id} must use an xcodebuild test command scoped with -only-testing:{target}/{suite}"
    if _GOLDEN.search(command):
        return f"{test_id} records a screenshot golden"
    return None


def single_lane_method_body(root, test_id, filename, method):
    """(error, body): the XCTest / Swift Testing method and its body up to the next function."""
    import swift_test_source
    source = (Path(root) / filename).read_text()
    ok, reason, _line = swift_test_source.analyze(Path(root), filename, method)
    if not ok:
        return f"{test_id} declared test method is missing or is not an XCTest/Swift Testing test ({reason})", ""
    match = swift_test_source.method_match(source, method)
    body = source[match.end():]
    body = re.split(r"\n\s*(?:@\w+[^\n]*\n\s*)*(?:(?:public|private|internal|fileprivate|final|override)\s+)*func\s+\w+\s*\(",
                    body, maxsplit=1)[0]
    return None, body


def single_lane_evidence_scoped(test_id, filename, method, executed):
    target, suite = filename.split("/", 1)[0], Path(filename).stem
    if not re.search(_only_testing(filename, method), executed):
        return f"{test_id} evidence command is not scoped to {target}/{suite}"
    return None


def single_lane_result_error(root, test_id, filename, method, entry):
    """Passing evidence from an .xcresult bundle, or a JUnit report converted from one."""
    target, suite = filename.split("/", 1)[0], Path(filename).stem
    root = Path(root)
    if entry.get("xcresult"):
        bundle = Path(entry["xcresult"])
        if bundle.is_absolute() or ".." in bundle.parts:
            return f"{test_id} has invalid xcresult path"
        try:
            found = _xcresult_cases(root / bundle)
        except (OSError, ValueError) as exc:
            return f"cannot read xcresult {bundle}: {exc}"
        wanted = (f"{suite}/{method}()", f"{suite}/{method}")
        cases = [result for tgt, ident, result in found if tgt == target and ident.endswith(wanted)]
        if len(cases) != 1 or cases[0] != "Passed":
            return f"{test_id} has no passing {target}/{suite}/{method} test case in {bundle}"
        return None
    report = Path(entry.get("junit_xml", ""))
    if not entry.get("junit_xml") or report.is_absolute() or ".." in report.parts:
        return f"{test_id} needs an xcresult or junit_xml evidence path"
    try:
        tree = ET.parse(root / report)
        cases = [case for case in tree.iter("testcase")
                 if case.get("name", "").removesuffix("()") == method
                 and case.get("classname", "").split(".")[-1] == suite]
    except (OSError, ET.ParseError, ValueError):
        return f"{test_id} JUnit report is missing or invalid"
    if len(cases) != 1 or any(cases[0].find(name) is not None for name in ("failure", "error", "skipped")):
        return f"{test_id} has no passing JUnit test case"
    return None


# ---------------------------------------------------------------------------------------------
# Stage artifacts (check-stage-artifacts.sh)
# ---------------------------------------------------------------------------------------------
IME_PRODUCTION_ENTRY = "Production activity (the shipped app scene/root view)"


def reproduction_file_error(reproduction_file):
    if not re.fullmatch(rf"(?:{UNIT_TEST_TARGET}|{UI_TEST_TARGET})/.+\.swift", reproduction_file):
        return (f"reproduction tests must be Swift sources under {UNIT_TEST_TARGET}/ or {UI_TEST_TARGET}/: "
                f"{reproduction_file}")
    return None


# ---------------------------------------------------------------------------------------------
# Platform evidence (check-platform-evidence.sh) and journey planning
# ---------------------------------------------------------------------------------------------
REAL_BOUNDARY_TEST_FILE_PATTERN = rf"{UI_TEST_TARGET}/[A-Za-z0-9_./-]+\.swift"
REAL_BOUNDARY_ROW_RULES = [
    ("-Eq", f"{UI_TEST_TARGET}/", f"real platform test {{test_id}} must be an XCUITest under {UI_TEST_TARGET}/"),
    ("-Eq", rf"xcodebuild[^|]*[[:space:]]test[^|]*-only-testing:{UI_TEST_TARGET}/",
     f"real platform test {{test_id}} must run with xcodebuild test -only-testing:{UI_TEST_TARGET}/<Class>"),
]
REAL_BOUNDARY_EVIDENCE_PATTERN = rf"xcodebuild.*[[:space:]]test.*-only-testing:{UI_TEST_TARGET}/"


def real_boundary_rules():
    return ["\t".join(rule) for rule in REAL_BOUNDARY_ROW_RULES]


def real_boundary_test_file_error(test_file):
    if not test_file.startswith(f"{UI_TEST_TARGET}/"):
        return f"real platform test file must be under {UI_TEST_TARGET}/: {test_file}"
    return None


def journey_test_file_error(feature_id, test_file):
    if not re.fullmatch(rf"{UI_TEST_TARGET}/.*\.swift", test_file):
        return (f"{feature_id} production journey test file must be an XCUITest under {UI_TEST_TARGET}/: "
                f"{test_file}")
    if not test_file.endswith(("Tests.swift", "Test.swift")):
        return f"{feature_id} production journey test file must end in Tests.swift: {test_file}"
    return None


# ---------------------------------------------------------------------------------------------
# Journey registry (check-journey-registry.sh)
# ---------------------------------------------------------------------------------------------
JOURNEY_SELECTOR_KEY = "xcode_selector"
JOURNEY_TEST_SUFFIX = "Tests.swift"


def journey_registry_entry_errors(entry_desc, test_file, test_content, method, selector):
    violations = []
    if method and not re.search(rf"func\s+{re.escape(method)}\s*\(", test_content):
        violations.append(f"{entry_desc}: test_method '{method}' not found in {test_file}")
    if selector:
        if "/" not in selector:
            violations.append(f"{entry_desc}: xcode_selector '{selector}' must be in format <Target>/<Class>/<method>")
        else:
            parts = selector.split("/")
            meth_part, cls_part = parts[-1], parts[-2]
            if method and meth_part != method:
                violations.append(f"{entry_desc}: xcode_selector method '{meth_part}' does not match test_method '{method}'")
            declared = re.search(rf"\b(?:class|extension)\s+{re.escape(cls_part)}\b", test_content)
            if cls_part not in test_file and not declared:
                violations.append(f"{entry_desc}: xcode_selector class '{cls_part}' "
                                  f"does not match file name or declaration in '{test_file}'")
    return violations


def journey_destinations(content):
    """Swift enum cases declared as route destinations."""
    return sorted(set(re.findall(r"case\s+([A-Za-z0-9_]+)", content)))


def journey_commands(entries):
    """One xcodebuild test run selecting every journey with -only-testing."""
    cmd = ["xcodebuild", "test", *XCODEBUILD_DESTINATION]
    cmd += [f"-only-testing:{entry[JOURNEY_SELECTOR_KEY]}" for entry in entries]
    return [(cmd, [entry["test_method"] for entry in entries])]


def journey_methods_executed(project_root, start_ns, output, expected_methods):
    """Registered methods xcodebuild did not report as executed test cases."""
    return [method for method in expected_methods
            if not re.search(rf"Test case '.*\.{re.escape(method)}\(\)' ", output)]


def journey_runner_label(cmd):
    return "xcodebuild"


# ---------------------------------------------------------------------------------------------
# Quick change (check-quick-change.sh)
# ---------------------------------------------------------------------------------------------
class QUICK_CHANGE:
    PROD_SOURCE = re.compile(rf"^{APP_TARGET}/.*\.swift$")
    ALLOWED = [PROD_SOURCE, re.compile(rf"^{APP_TARGET}(?:UI)?Tests/")]
    STRINGS = re.compile(rf"^{APP_TARGET}/.*(?:\.xcstrings|/[\w-]+\.lproj/Localizable\.strings)$")
    EXTRA_ALLOWED = {
        "behavior": [STRINGS],
        "appearance": [STRINGS, re.compile(rf"^{APP_TARGET}/.*\.xcassets/"), re.compile(rf"^{APP_TARGET}/.*/Fonts?/[^/]+$")],
    }
    APPEARANCE_FORBIDDEN = re.compile(r"ViewModel|UiState|UIState|Mapper|UseCase|/Data/|/Domain/|/Services/|Navigation")
    CONTRACT_PATH = re.compile(r"(^|/)(?:DTOs?|Remote)/|DTOs?\.swift$|Dto\.swift$")
    CONTRACT_CODE = re.compile(r"@Model\b|\bVersionedSchema\b|\bSchemaMigrationPlan\b|\bMigrationStage\b|\bURLRequest\(|"
                               r"\bNavigationStack\s*[({]|\.navigationDestination\s*\(")
    SWIFTUI_VIEW = re.compile(r":\s*(?:some\s+)?View\b[^\n]*\{|\bvar\s+body\s*:\s*some\s+View\b")
    SCOPE = f"{APP_TARGET} Swift{{extra}}, test targets"
    EXTRA_LABELS = {"behavior": ", String Catalog", "appearance": ", String Catalog, asset catalogs, fonts"}
    APPEARANCE_PATH_MESSAGE = ("an appearance change edits SwiftUI views under Views/ or DesignSystem/ only (no ViewModel, "
                               "UI state, mapper, use case, data, domain, service, or navigation file)")
    NEW_APPEARANCE_FILE = "new file; an appearance change edits existing SwiftUI view files only"
    NOT_UI_FILE = "not a SwiftUI view file; an appearance change edits SwiftUI views only"
    CONTAINS_UI = "contains a SwiftUI view; only a behavior or appearance quick change may edit existing screens"
    NEW_UI_FILE = ("new SwiftUI view file; quick change edits existing screens only "
                   "(new screens/components use harness-planning)")
    CONTRACT_CODE_SCOPE = "SwiftData schema/migration, API, or navigation changes are outside quick-change scope"
    STRUCTURAL_TEST = "structural accessibility test"

    @staticmethod
    def appearance_path_ok(path):
        return not QUICK_CHANGE.APPEARANCE_FORBIDDEN.search(path) and re.search(r"/(?:Views|DesignSystem)/", path) is not None

    @staticmethod
    def is_theme(path):
        return "/DesignSystem/" in path

    @staticmethod
    def is_ui_source(source):
        return QUICK_CHANGE.SWIFTUI_VIEW.search(source) is not None


# ---------------------------------------------------------------------------------------------
# UI contract (check-ui-contract.py)
# ---------------------------------------------------------------------------------------------
def _xcodebuild_selects(command, target):
    """True when an xcodebuild test command selects <Target>/<Class>[/<method>] for a Swift test#method."""
    file, _, method = target.partition("#")
    return re.search(r"(?:^|\s)xcodebuild\s", command) is not None and \
        re.search(_only_testing(file, method), command) is not None


class UI_CONTRACT:
    DESCRIPTION = "the Pen frame's pt size and density on the iOS Simulator, structural check on the accessibility tree"
    REGISTRY_HEADING = "iOS Component Registry"
    REGISTRY_COLUMNS = ["Component", "Pen component", "SwiftUI view", "Required accessibilityIdentifier", "Wraps SwiftUI"]
    REGISTRY_VIEW_COLUMN = "SwiftUI view"
    VIEW_SUFFIX = ".swift"
    # XCUITest (on-device UI) and unit-test targets; review captures are simulator screenshots taken by UI tests.
    INSTRUMENTED_TARGET = re.compile(rf"{UI_TEST_TARGET}/[A-Za-z0-9_./]+Tests?\.swift#[A-Za-z_][A-Za-z0-9_]*$")
    UNIT_TARGET = re.compile(rf"{UNIT_TEST_TARGET}/[A-Za-z0-9_./]+Tests?\.swift#[A-Za-z_][A-Za-z0-9_]*$")
    REVIEW_TARGET = re.compile(rf"{UI_TEST_TARGET}/[A-Za-z0-9_./]*?[A-Za-z0-9_]+ReviewCaptureTests?\.swift#[A-Za-z_][A-Za-z0-9_]*$")
    IME_TARGET_MESSAGE = f"IME {{column}} requires an XCUITest {UI_TEST_TARGET}/…Tests.swift#method target"
    IME_ENTRY_MESSAGE = "IME Production activity must name the shipped app scene or root view"
    IME_MISSING_RESULT = "missing IME result: {ref}; runtime is Blocked"

    @staticmethod
    def ime_command_error(item):
        for column in ("Open test", "Dismiss test"):
            if not _xcodebuild_selects(item["Command"], item[column]):
                return f"IME Command must run xcodebuild test -only-testing:{UI_TEST_TARGET}/<Class>/<method> for {item[column]}"
        return None

    @staticmethod
    def ime_result_present(path):
        return path.exists()

    @staticmethod
    def ime_result_error(project_root, item, result_path):
        """Each Open/Dismiss test passed in the .xcresult bundle (or a JUnit report converted from one)."""
        root = None
        if result_path.suffix != ".xcresult":
            try:
                root = ET.parse(result_path).getroot()
            except ET.ParseError as error:
                return f"invalid IME result XML: {error}"
        for column in ("Open test", "Dismiss test"):
            file, method = item[column].split("#")
            class_name = Path(file).stem
            if root is None:
                wanted = (f"{class_name}/{method}()", f"{class_name}/{method}")
                try:
                    found = _xcresult_cases(result_path)
                except ValueError as error:
                    return str(error)
                cases = [result for bundle, ident, result in found if bundle == UI_TEST_TARGET and ident.endswith(wanted)]
                passed = len(cases) == 1 and cases[0] == "Passed"
            else:
                cases = [case for case in root.iter("testcase")
                         if case.get("name", "").removesuffix("()") == method
                         and case.get("classname", "").split(".")[-1] == class_name]
                passed = bool(cases) and not any(any(case.find(tag) is not None for tag in ("failure", "error", "skipped"))
                                                 for case in cases)
            if not passed:
                return f"IME runtime {class_name}#{method} did not pass with a non-zero executed count"
        return None

    @staticmethod
    def review_target_error(stage, review, command):
        if not UI_CONTRACT.REVIEW_TARGET.fullmatch(review):
            return f"UI state {stage} review capture must be {UI_TEST_TARGET}/…/<Feature>ReviewCaptureTests.swift#<method>"
        return None

    @staticmethod
    def structural_target_error(stage, structural):
        if not (UI_CONTRACT.UNIT_TARGET.fullmatch(structural) or UI_CONTRACT.INSTRUMENTED_TARGET.fullmatch(structural)):
            return f"UI state {stage} structural check must be a unit or XCUITest …Tests.swift#method target"
        return None

    @staticmethod
    def target_command_error(stage, target, command):
        if not _xcodebuild_selects(command.replace("`", ""), target):
            return f"UI state {stage} command must run xcodebuild test -only-testing for {target}"
        return None

    @staticmethod
    def structural_runner_error(stage, structural, command):
        return None

    _LAUNCH = re.compile(r"\bXCUIApplication\s*\(|\.launch\s*\(\s*\)")
    _SCREENSHOT = re.compile(r"XCUIScreen\.main\.screenshot\s*\(|\bapp\.screenshot\s*\(|\.screenshot\s*\(\s*\)")
    _ATTACHMENT = re.compile(r"\bXCTAttachment\s*\(|\.add\s*\(\s*attachment|\bpngRepresentation\b")

    @staticmethod
    def screen_frame_capture_error(project_root, review_target, state_id, state_controls):
        """A screen-frame design is a whole screen: its capture must be a real simulator screenshot of the
        shipped app. The simulator draws the real status bar, safe areas, and sheet/dialog dimming, so no
        simulated chrome is needed (unlike the Android Robolectric capture)."""
        path, _, method = review_target.partition("#")
        source = (Path(project_root) / path).read_text(encoding="utf-8")
        if not re.search(rf"func\s+{re.escape(method)}\s*\(", source):
            return None
        if not UI_CONTRACT._LAUNCH.search(source):
            return (f"UI state {state_id} is a screen-frame, but its review capture {method} does not launch the shipped app "
                    "(XCUIApplication().launch()); a hosted component is not a screen")
        if not UI_CONTRACT._SCREENSHOT.search(source):
            return (f"UI state {state_id} review capture {method} must take a full-screen simulator screenshot "
                    "(XCUIScreen.main.screenshot())")
        if not UI_CONTRACT._ATTACHMENT.search(source):
            return f"UI state {state_id} review capture {method} must keep the screenshot as an XCTAttachment"
        return None


if __name__ == "__main__":
    # Name lookup for shell scripts: python3 harness/platform_adapter.py APP_TARGET
    import sys
    names = ("APP_TARGET", "UNIT_TEST_TARGET", "UI_TEST_TARGET", "XCODE_PROJECT", "XCODE_SCHEME")
    if len(sys.argv) != 2 or sys.argv[1] not in names:
        sys.exit(f"usage: platform_adapter.py {{{'|'.join(names)}}}")
    print(globals()[sys.argv[1]])
