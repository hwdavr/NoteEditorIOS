"""iOS platform facts for the common workflow gates (mobile-harness-engineering/harness/scripts).

The common gates own the workflow logic; this module owns what is iOS-specific: Swift source and
test-target paths, `xcodebuild test -only-testing` commands, xcresult / JUnit result parsing, and
the Swift source checker. It is loaded by harness/scripts/lib/harness_platform.py in the common harness,
which puts this app's harness/scripts/ on sys.path (for swift_test_source).

Messages are part of the contract: the common contract tests assert them.
"""

import json
import os
import re
import subprocess
import xml.etree.ElementTree as ET
from pathlib import Path

# The app's own names: the one file to change for another app.
APP_CONFIG = json.loads(Path(__file__).with_name("app.json").read_text(encoding="utf-8"))

NAME = "ios"
LANGUAGE = "Swift"
# Source checker in harness/scripts/ (journey, rendered-output, ime-boundary subcommands).
SOURCE_CHECKER = "swift_contract_checker.py"
UI_COMPARISON_SCRIPT = "ui-comparison.py"
# This app's Xcode names, from app.json. Every iOS harness script (here and in the
# common harness) reads them from this module; run `python3 harness/platform_adapter.py <NAME>`.
APP_TARGET = APP_CONFIG["app_target"]
UNIT_TEST_TARGET = f"{APP_TARGET}Tests"
UI_TEST_TARGET = f"{APP_TARGET}UITests"
XCODE_PROJECT = f"{APP_TARGET}.xcodeproj"
XCODE_SCHEME = APP_TARGET
TEST_TARGETS = (UNIT_TEST_TARGET, UI_TEST_TARGET)
MAIN_SOURCE_DIR = APP_TARGET
ASSET_ROOTS = [f"{APP_TARGET}/assets", f"{APP_TARGET}/Resources"]
ASSET_URL_PREFIX = "file:///android_asset/"
# The structure tests compare frames with the 390 x 844 pt design frames, so the default simulator is 390 pt wide
# (iPhone 16e); harness/scripts/check-test-simulator.py checks that before a run.
# No single routes file yet: --check-coverage needs --destinations-file.
DESTINATIONS_FILE = ""
XCODEBUILD_DESTINATION = ["-project", XCODE_PROJECT, "-scheme", XCODE_SCHEME,
                          "-destination", os.environ.get("HARNESS_IOS_DESTINATION", f"platform=iOS Simulator,name={APP_CONFIG['simulator']}")]
# Third-party targets are excluded only if present in the fresh coverage result.
COVERAGE_OPTIONAL_EXCLUDED_TARGETS = APP_CONFIG["coverage_optional_excluded_targets"]
# Feature-owned paths (from the app root) -> journey destination; see lib/journey_impact.py.
JOURNEY_AREAS = APP_CONFIG["journey_areas"]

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
# Bug-fix (single lane) acceptance traceability (check-single-lane-traceability.py)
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


def parallel_testing_args():
    """Opt-in parallel simulator clones for UI-test runs: HARNESS_IOS_PARALLEL_WORKERS=<n>, n >= 2."""
    workers = os.environ.get("HARNESS_IOS_PARALLEL_WORKERS", "").strip()
    if not workers:
        return []
    if not workers.isdigit() or int(workers) < 2:
        raise ValueError(f"HARNESS_IOS_PARALLEL_WORKERS must be an integer >= 2 (got '{workers}')")
    return ["-parallel-testing-enabled", "YES", "-parallel-testing-worker-count", workers]


def journey_commands(entries):
    """One xcodebuild test run selecting every journey with -only-testing."""
    cmd = ["xcodebuild", "test", *XCODEBUILD_DESTINATION]
    cmd += parallel_testing_args()
    cmd += [f"-only-testing:{entry[JOURNEY_SELECTOR_KEY]}" for entry in entries]
    return [(cmd, [entry["test_method"] for entry in entries])]


def journey_methods_executed(project_root, start_ns, output, expected_methods):
    """Registered methods xcodebuild did not report as passed test cases.

    Xcode reports Objective-C style (`Test Case '-[Target.Class method]' passed`) and Swift style
    (`Test case 'Class.method()' passed`); both name the method, optionally with `()` and a closing `]`.
    """
    return [method for method in expected_methods
            if not re.search(rf"Test [Cc]ase '[^']*\b{re.escape(method)}(?:\(\))?\]?' passed", output)]


def journey_runner_label(cmd):
    return "xcodebuild"


# ---------------------------------------------------------------------------------------------
# Tests found by the tags in their comments (lib/test_tags.py)
# ---------------------------------------------------------------------------------------------
class TEST_TAGS:
    ROOTS = [UNIT_TEST_TARGET, UI_TEST_TARGET]
    SUFFIX = ".swift"
    CLASS = re.compile(r"^([ \t]*)(?:@\w+(?:\([^)]*\))?\s+)*(?:(?:final|public|internal|private)\s+)*"
                       r"(?:class(?!\s+(?:func|var)\b)|struct|actor|extension)\s+(\w+)")
    FUNCTION = re.compile(r"^([ \t]*)(?:@\w+(?:\([^)]*\))?\s+)*"
                          r"(?:(?:public|private|internal|fileprivate|final|override|static|nonisolated|class)\s+)*"
                          r"func\s+(\w+)\s*\(")
    RESULT_KINDS = ".xcresult bundle (or a JUnit report converted from one)"
    PRODUCTION_ENTRY = APP_TARGET

    @staticmethod
    def is_test(declaration, method):
        return method.startswith("test") or "@Test" in declaration

    @staticmethod
    def is_ui_test(path):
        return path.startswith(f"{UI_TEST_TARGET}/")

    @staticmethod
    def is_review_capture(path):
        return path.startswith(f"{UI_TEST_TARGET}/") and path.endswith(("ReviewCaptureTests.swift", "ReviewCaptureTest.swift"))

    @staticmethod
    def preview_target(project_root, state_id):
        """Review captures are named #Previews: the preview's name is the state ID."""
        root = Path(project_root)
        declared = re.compile(rf"#Preview\s*\(\s*\"{re.escape(state_id)}\"")
        return [f"{path.relative_to(root).as_posix()}#{state_id}"
                for path in sorted((root / APP_TARGET).rglob("ReviewPreviews/*ReviewPreviews.swift"))
                if declared.search(path.read_text(encoding="utf-8"))]

    @staticmethod
    def key(test):
        return f"{test.cls}#{test.method}"

    @staticmethod
    def command(test):
        bundle = test.path.split("/", 1)[0]
        return (f"xcodebuild test -project {XCODE_PROJECT} -scheme {XCODE_SCHEME} "
                f"-only-testing:{bundle}/{test.cls}/{test.method}")

    @staticmethod
    def results(folder):
        # Swift Testing names a test with its argument labels: `pin()`, or `pin(_:_:)` when it takes arguments.
        labels = re.compile(r"\([^()]*\)$")
        found = []
        for bundle in sorted(Path(folder).rglob("*.xcresult")):
            for _target, identifier, result in _xcresult_cases(bundle):
                parts = labels.sub("", identifier).split("/")
                found.append((f"{parts[-2] if len(parts) > 1 else ''}#{parts[-1]}", result == "Passed"))
        for path in sorted(Path(folder).rglob("*.xml")):
            if any(part.endswith(".xcresult") for part in path.parts):
                continue
            for case in ET.parse(path).getroot().iter("testcase"):
                failed = any(case.find(tag) is not None for tag in ("failure", "error", "skipped"))
                found.append((f'{case.get("classname", "").split(".")[-1]}#{labels.sub("", case.get("name", ""))}',
                              not failed))
        return found


# ---------------------------------------------------------------------------------------------
# Quick change (check-quick-change.sh)
# ---------------------------------------------------------------------------------------------
class QUICK_CHANGE:
    PROD_SOURCE = re.compile(rf"^{APP_TARGET}/.*\.swift$")
    ALLOWED = [PROD_SOURCE, re.compile(rf"^{APP_TARGET}(?:UI)?Tests/")]
    STRINGS = re.compile(rf"^{APP_TARGET}/.*(?:\.xcstrings|/[\w-]+\.lproj/Localizable\.strings)$")
    EXTRA_ALLOWED = {
        "behavior": [STRINGS],
        "screen": [STRINGS],
        "appearance": [STRINGS, re.compile(rf"^{APP_TARGET}/.*\.xcassets/"), re.compile(rf"^{APP_TARGET}/.*/Fonts?/[^/]+$")],
    }
    APPEARANCE_FORBIDDEN = re.compile(r"ViewModel|UiState|UIState|Mapper|UseCase|/Data/|/Domain/|/Services/|Navigation")
    CONTRACT_PATH = re.compile(r"(^|/)(?:DTOs?|Remote)/|DTOs?\.swift$|Dto\.swift$")
    CONTRACT_CODE = re.compile(r"@Model\b|\bVersionedSchema\b|\bSchemaMigrationPlan\b|\bMigrationStage\b|\bURLRequest\(|"
                               r"\bNavigationStack\s*[({]|\.navigationDestination\s*\(")
    SWIFTUI_VIEW = re.compile(r":\s*(?:some\s+)?View\b[^\n]*\{|\bvar\s+body\s*:\s*some\s+View\b")
    SCOPE = f"{APP_TARGET} Swift{{extra}}, test targets"
    EXTRA_LABELS = {"behavior": ", String Catalog", "screen": ", String Catalog",
                    "appearance": ", String Catalog, asset catalogs, fonts",
                    "config": ", Package.resolved and package versions, Config/*.xcconfig values"}
    # config kind: Swift package version bumps and changes to existing values only. Each changed line must
    # match one pattern of its file; the gate requires the same `key`s before and after, so a new package
    # pin, build setting, or file reference is out of scope (pbxproj accepts version lines only).
    _RESOLVED_LINE = re.compile(r'^\s*"(?:revision|version|originHash)"\s*:\s*"[^"]*",?\s*$')
    _PBXPROJ_VERSION_LINE = re.compile(
        r'^\s*(?:minimumVersion|maximumVersion|version|revision|MARKETING_VERSION|CURRENT_PROJECT_VERSION)'
        r'\s*=\s*[^;]+;\s*$')
    _XCCONFIG_LINE = re.compile(r'^(?P<key>[A-Z][A-Z0-9_]*)\s*=.*$')
    CONFIG_FILES = [
        (re.compile(rf"^{APP_TARGET}\.xcodeproj/.*/Package\.resolved$"), [_RESOLVED_LINE]),
        (re.compile(rf"^{APP_TARGET}\.xcodeproj/project\.pbxproj$"), [_PBXPROJ_VERSION_LINE]),
        (re.compile(r"^Config/(?!Secrets)[^/]+\.xcconfig$"), [_XCCONFIG_LINE]),
    ]
    # screen kind (a low-risk new screen): an existing NavigationStack may gain one destination; the change may
    # not add a stack or split view or handle URLs (counted against the base); the app entry and root view stay out.
    SCREEN_NAV_CODE = re.compile(r"\bNavigationStack\s*[({]|\.navigationDestination\s*\(")
    SCREEN_FORBIDDEN_ADDED = re.compile(r"\bNavigationStack\s*[({]|\bNavigationSplitView\b|\.onOpenURL\b|"
                                        r"\.handlesExternalEvents\b")
    SCREEN_ROOT_NAV = re.compile(rf"^{APP_TARGET}/(?:{APP_TARGET}App|ContentView)\.swift$")
    SCREEN_NEW_FILE_FORBIDDEN = re.compile(r"/Data/|/Services/")
    APPEARANCE_PATH_MESSAGE = ("an appearance change edits SwiftUI views under Views/ or DesignSystem/ only (no ViewModel, "
                               "UI state, mapper, use case, data, domain, service, or navigation file)")
    NEW_APPEARANCE_FILE = "new file; an appearance change edits existing SwiftUI view files only"
    NOT_UI_FILE = "not a SwiftUI view file; an appearance change edits SwiftUI views only"
    CONTAINS_UI = "contains a SwiftUI view; only a behavior or appearance quick change may edit existing screens"
    NEW_UI_FILE = ("new SwiftUI view file; quick change edits existing screens only "
                   "(a low-risk new screen uses the screen kind; new components use harness-planning)")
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
# Rule triggers (.agents/project-rules.yml; read by the common lib/rule_triggers.py)
# ---------------------------------------------------------------------------------------------
# trigger -> [(path, content)]: content is a pattern, a function, or None for the whole file. Fires when the
# matches differ before and after.
# ReviewPreviews/ and Support/ are excluded: review captures and the UI-test composition, not shipped behavior.
_SWIFT = re.compile(rf"^{APP_TARGET}/(?!ReviewPreviews/|Support/).*\.swift$")
_PLIST = re.compile(rf"^{APP_TARGET}/Info\.plist$")
_DTO = re.compile(r"(?ms)^\s*(?:struct|enum|class)\s+(\w*D(?:TO|to))\b.*?^\}")
_DTO_WIRE = re.compile(r"(?m)^\s*(?:(?:let|var)\s+\w+\s*:\s*[^={\n]+|enum\s+CodingKeys\b[^}]*\}|.*\bcontainer\.(?:en|de)code.*$)")


def _dto_wire_shape(text):
    """Each DTO's stored properties, coding keys, and custom coding calls; defaults and static members are not wire shape."""
    return [f"{dto.group(1)}.{part.group(0)}" for dto in _DTO.finditer(text) for part in _DTO_WIRE.finditer(dto.group(0))]


RULE_TRIGGERS = {
    "ui_view_change": [
        (re.compile(rf"^{APP_TARGET}/(?:(?:Views|DesignSystem)/.*|ContentView)\.swift$|^{APP_TARGET}/.*\.xcassets/"), None),
    ],
    "string_resource_change": [
        (re.compile(rf"^{APP_TARGET}/.*(?:\.xcstrings|\.lproj/.*\.strings)$"), None),
        (_SWIFT, re.compile(r"\b(?:String\(localized:|LocalizedStringResource\(|LocalizedStringKey\()\s*\"[^\"]*\"|"
                            r"\b(?:Text|Label|Button|TextField|accessibilityLabel|accessibilityHint)\(\s*\"[^\"]*\"")),
    ],
    # The app routes with the AppTab enum and by placing a ...Screen view, so a newly placed screen is a destination.
    "route_change": [
        (_SWIFT, re.compile(r"\benum\s+App(?:Screen|Tab)\b[^}]*\}|\b(?:NavigationStack|NavigationSplitView|NavigationLink|TabView)\b|"
                            r"\.(?:navigationDestination|fullScreenCover|onOpenURL|handlesExternalEvents)\b|\b[A-Z]\w*Screen\(")),
    ],
    "network_layer_change": [
        (_SWIFT, re.compile(r"\"/v\d+/[^\"]*\"|\bmethod(?::|\s*=)\s*\"[A-Z]+\"|\bURLQueryItem\([^)]*\)|\bURLRequest\(|"
                            r"\bhttpMethod\b|\bURLSessionConfiguration\b|\.timeoutIntervalFor\w+\s*=\s*\S+")),
    ],
    "dto_change": [(_SWIFT, _dto_wire_shape)],
    "persistence_change": [
        (_SWIFT, re.compile(r"@Model\b|@Attribute\b(?:\([^)]*\))?|\b(?:VersionedSchema|SchemaMigrationPlan|MigrationStage|ModelContainer|"
                            r"ModelConfiguration|FetchDescriptor|UserDefaults|FileManager)\b")),
    ],
    "logging_change": [(_SWIFT, re.compile(r"\b(?:Logger|logger)(?:\.\w+)?\.(?:log|trace|debug|info|notice|warning|error|critical|fault)\("
                                           r"\s*(?:\"[^\"\n]*\")?|\bos_log\("))],
    "analytics_change": [(_SWIFT, re.compile(r"\b\w*[aA]nalytics\w*\.\w+\(|\blogEvent\("))],
    "authentication_change": [
        (re.compile(rf"^{APP_TARGET}/(?:Data|Domain)/Auth/.*\.swift$"), None),
        (_SWIFT, re.compile(r"\b(?:ASWebAuthenticationSession|LAContext|CredentialsManager)\b|\bAuth0\.webAuth\b")),
    ],
    "credential_storage_change": [
        (re.compile(rf"^{APP_TARGET}/Data/Auth/Keychain\w*\.swift$|\.entitlements$"), None),
        (_SWIFT, re.compile(r"\bSecItem(?:Add|Update|Delete|CopyMatching)\b|\bkSecAttrAccessible\w*")),
    ],
    "webview_change": [(_SWIFT, re.compile(r"\bWKWebView\w*|\bWKUserScript\b|\bevaluateJavaScript\b|\bloadHTMLString\b"))],
    "permission_change": [(_PLIST, re.compile(r"<key>NS\w+UsageDescription</key>|<key>UIBackgroundModes</key>\s*<array>.*?</array>", re.S))],
    "exported_component_change": [
        (_PLIST, re.compile(r"<key>CFBundleURLSchemes</key>\s*<array>.*?</array>|<key>LSApplicationQueriesSchemes</key>", re.S)),
        (_SWIFT, re.compile(r"\.onOpenURL\b|\bonContinueUserActivity\b")),
    ],
    "transport_security_change": [
        (_PLIST, re.compile(r"<key>NS(?:AppTransportSecurity|Allows\w+|Exception\w+)</key>\s*(?:<(?:true|false)/>)?")),
        (_SWIFT, re.compile(r"\bURLAuthenticationChallenge\b|\bSecTrust\w*|\"http://[^\"]*\"")),
    ],
    "ai_model_change": [(_SWIFT, re.compile(r"\bimport\s+FoundationModels\b|\bLanguageModelSession\b|\bSystemLanguageModel\b"))],
}


# ---------------------------------------------------------------------------------------------
# API client (check-api-contract.py)
# ---------------------------------------------------------------------------------------------
def api_client_model(app_root):
    """The app's API calls and DTOs, as lib/openapi_contract.py describes them."""
    import swift_api_client
    return swift_api_client.api_client_model(Path(app_root))


# ---------------------------------------------------------------------------------------------
# UI contract (check-ui-contract.py)
# ---------------------------------------------------------------------------------------------
def _xcodebuild_selects(command, target):
    """True when an xcodebuild test command selects <Target>/<Class>[/<method>] for a Swift test#method."""
    file, _, method = target.partition("#")
    return re.search(r"(?:^|\s)xcodebuild\s", command) is not None and \
        re.search(_only_testing(file, method), command) is not None


class UI_CONTRACT:
    DESCRIPTION = ("the design frame's pt size and density, rendered by Swiftshot from a named #Preview "
                   "(XCUITest simulator capture for keyboard-open states), structural check on the accessibility tree")
    REGISTRY_HEADING = "iOS Component Registry"
    REGISTRY_COLUMNS = ["Component", "Pen component", "SwiftUI view", "Required accessibilityIdentifier", "Wraps SwiftUI"]
    REGISTRY_VIEW_COLUMN = "SwiftUI view"
    VIEW_SUFFIX = ".swift"
    # XCUITest (on-device UI) and unit-test targets.
    INSTRUMENTED_TARGET = re.compile(rf"{UI_TEST_TARGET}/[A-Za-z0-9_./]+Tests?\.swift#[A-Za-z_][A-Za-z0-9_]*$")
    UNIT_TARGET = re.compile(rf"{UNIT_TEST_TARGET}/[A-Za-z0-9_./]+Tests?\.swift#[A-Za-z_][A-Za-z0-9_]*$")
    # Review captures: a named #Preview in the app target, rendered by `swiftshot run` (no simulator boot).
    # Keyboard-open states keep an XCUITest simulator capture, because Swiftshot does not draw the keyboard.
    PREVIEW_TARGET = re.compile(
        rf"{APP_TARGET}/(?:[A-Za-z0-9_]+/)*ReviewPreviews/[A-Za-z0-9_]+ReviewPreviews\.swift#[A-Za-z0-9][A-Za-z0-9_-]*$")
    REVIEW_TARGET = re.compile(rf"{UI_TEST_TARGET}/[A-Za-z0-9_./]*?[A-Za-z0-9_]+ReviewCaptureTests?\.swift#[A-Za-z_][A-Za-z0-9_]*$")
    _SWIFTSHOT_GOLDEN = re.compile(r"(?:^|[\s;&|(`])swiftshot\s+(?:verify|record|accept)\b")
    _SWIFTSHOT_RUN = re.compile(r"(?:^|[\s;&|(`])swiftshot\s+run\b")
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
        if UI_CONTRACT._SWIFTSHOT_GOLDEN.search(command.replace("`", " ")):
            return (f"UI state {stage} command must not run swiftshot verify/record/accept; "
                    "screenshot goldens are not acceptance evidence")
        if not (UI_CONTRACT.PREVIEW_TARGET.fullmatch(review) or UI_CONTRACT.REVIEW_TARGET.fullmatch(review)):
            return (f"UI state {stage} review capture must be {APP_TARGET}/…/ReviewPreviews/<Feature>ReviewPreviews.swift#<preview> "
                    f"(or, for a keyboard-open state, {UI_TEST_TARGET}/…/<Feature>ReviewCaptureTests.swift#<method>)")
        return None

    @staticmethod
    def _swiftshot_selects(command, preview):
        """True when the command runs `swiftshot run` with --devices and a --previews list naming the preview."""
        if not UI_CONTRACT._SWIFTSHOT_RUN.search(command) or not re.search(r"--devices[\s=]+\S", command):
            return False
        for match in re.finditer(r"--previews[\s=]+(?:\"([^\"]*)\"|'([^']*)'|(\S+))", command):
            names = next(group for group in match.groups() if group is not None)
            if preview in (name.strip() for name in names.split(",")):
                return True
        return False

    @staticmethod
    def structural_target_error(stage, structural):
        if not (UI_CONTRACT.UNIT_TARGET.fullmatch(structural) or UI_CONTRACT.INSTRUMENTED_TARGET.fullmatch(structural)):
            return f"UI state {stage} structural check must be a unit or XCUITest …Tests.swift#method target"
        return None

    @staticmethod
    def target_command_error(stage, target, command):
        if UI_CONTRACT.PREVIEW_TARGET.fullmatch(target):
            preview = target.partition("#")[2]
            if not UI_CONTRACT._swiftshot_selects(command.replace("`", " "), preview):
                return (f"UI state {stage} command must run swiftshot run --devices <device> "
                        f"--previews \"{preview}\" for {target}")
            return None
        if not _xcodebuild_selects(command.replace("`", ""), target):
            return f"UI state {stage} command must run xcodebuild test -only-testing for {target}"
        return None

    @staticmethod
    def structural_runner_error(stage, structural, command):
        return None

    _LAUNCH = re.compile(r"\bXCUIApplication\s*\(|\.launch\s*\(\s*\)")
    _SCREENSHOT = re.compile(r"XCUIScreen\.main\.screenshot\s*\(|\bapp\.screenshot\s*\(|\.screenshot\s*\(\s*\)")
    _ATTACHMENT = re.compile(r"\bXCTAttachment\s*\(|\.add\s*\(\s*attachment|\bpngRepresentation\b")
    _KEYBOARD_WAIT = re.compile(r"\.keyboards\b[^\n]*\.(?:waitForExistence|exists)\b|\.keyboards\.firstMatch\b")
    _FIXED_LAYOUT = re.compile(r"\.(?:fixedLayout|sizeThatFitsLayout)\b|\.previewLayout\s*\(")
    _VIEW_DECL = re.compile(r"\bstruct\s+([A-Z][A-Za-z0-9_]*)\s*:\s*(?:[A-Za-z0-9_.]+\s*,\s*)*View\b")
    _VIEW_CALL = re.compile(r"\b([A-Z][A-Za-z0-9_]*)\s*\(")
    _FUNCTION_CALL = re.compile(r"\b([A-Za-z_][A-Za-z0-9_]*)\s*\(")
    _SCREEN_NAME = re.compile(r"(?:Screen|ScreenContent)$|^ContentView$")

    @staticmethod
    def _preview_parts(source, name):
        """(arguments, body) of `#Preview("<name>", …) { … }`, or None when the preview is not declared."""
        match = re.search(rf"#Preview\s*\(\s*\"{re.escape(name)}\"(.*?)\)\s*\{{", source, re.S)
        if match is None:
            return None
        depth, start = 1, match.end()
        for index in range(start, len(source)):
            depth += {"{": 1, "}": -1}.get(source[index], 0)
            if depth == 0:
                return match.group(1), source[start:index]
        return match.group(1), source[start:]

    @staticmethod
    def _local_function_body(sources, name):
        """Body of a review-preview helper, used to trace fixture wrappers to their rendered screen."""
        declaration = re.compile(rf"\bfunc\s+{re.escape(name)}\s*\(")
        for source in sources:
            for match in declaration.finditer(source):
                # A parameter can have a closure default (`completion: (() -> Void)? = {}`).
                # Skip the complete parameter list before looking for the function body.
                opening_paren = source.find("(", match.start(), match.end())
                depth = 1
                closing_paren = None
                for index in range(opening_paren + 1, len(source)):
                    if source[index] == "(":
                        depth += 1
                    elif source[index] == ")":
                        depth -= 1
                        if depth == 0:
                            closing_paren = index
                            break
                if closing_paren is None:
                    continue
                opening = source.find("{", closing_paren + 1)
                if opening < 0:
                    continue
                depth = 1
                for index in range(opening + 1, len(source)):
                    depth += {"{": 1, "}": -1}.get(source[index], 0)
                    if depth == 0:
                        return source[opening + 1:index]
        return None

    @staticmethod
    def _local_type_body(sources, name):
        """Bodies of a review-preview fixture type and its extensions."""
        declaration = re.compile(rf"\b(?:struct|class|enum|actor|extension)\s+{re.escape(name)}\b[^{{]*\{{")
        bodies = []
        for source in sources:
            for match in declaration.finditer(source):
                opening = match.end() - 1
                depth = 1
                for index in range(opening + 1, len(source)):
                    depth += {"{": 1, "}": -1}.get(source[index], 0)
                    if depth == 0:
                        bodies.append(source[opening + 1:index])
                        break
        return "\n".join(bodies) if bodies else None

    @staticmethod
    def _preview_renders_screen(sources, body, screens, visited=None):
        """Follow local preview helpers so deterministic fixtures may wrap production screens."""
        if any(call in screens for call in UI_CONTRACT._VIEW_CALL.findall(body)):
            return True
        visited = set() if visited is None else visited
        for name in UI_CONTRACT._FUNCTION_CALL.findall(body) + re.findall(r"\b([A-Za-z_][A-Za-z0-9_]*)\s*\{", body):
            if name in visited:
                continue
            helper = UI_CONTRACT._local_function_body(sources, name)
            if helper is None:
                helper = UI_CONTRACT._local_type_body(sources, name)
            if helper is None:
                continue
            visited.add(name)
            if UI_CONTRACT._preview_renders_screen(sources, helper, screens, visited):
                return True
        return False

    @staticmethod
    def _app_screen_views(project_root):
        """SwiftUI screen views declared in the app sources outside the review previews."""
        names = set()
        for path in (Path(project_root) / MAIN_SOURCE_DIR).rglob("*.swift"):
            if "ReviewPreviews" in path.parts:
                continue
            names.update(name for name in UI_CONTRACT._VIEW_DECL.findall(path.read_text(encoding="utf-8"))
                         if UI_CONTRACT._SCREEN_NAME.search(name))
        return names

    @staticmethod
    def _preview_capture_error(project_root, review_target, state_id):
        """A Swiftshot capture of a screen-frame renders the shipped screen at the device's full size: the
        preview must call a production *Screen / *ScreenContent / ContentView and must not shrink the
        canvas with a fixed or size-that-fits layout, which drops the status bar and safe areas."""
        path, _, name = review_target.partition("#")
        parts = UI_CONTRACT._preview_parts((Path(project_root) / path).read_text(encoding="utf-8"), name)
        if parts is None:
            return None
        arguments, body = parts
        if UI_CONTRACT._FIXED_LAYOUT.search(arguments) or UI_CONTRACT._FIXED_LAYOUT.search(body):
            return (f"UI state {state_id} is a screen-frame, but its preview {name} uses a fixed or size-that-fits "
                    "layout; render it at the device size so the status bar and safe areas are drawn")
        screens = UI_CONTRACT._app_screen_views(project_root)
        review_previews = Path(project_root) / MAIN_SOURCE_DIR / "ReviewPreviews"
        preview_path = Path(project_root) / path
        sources = [preview_path.read_text(encoding="utf-8")]
        sources.extend(candidate.read_text(encoding="utf-8") for candidate in sorted(review_previews.glob("*.swift"))
                       if candidate != preview_path)
        if not UI_CONTRACT._preview_renders_screen(sources, body, screens):
            return (f"UI state {state_id} is a screen-frame, but its preview {name} renders no production screen "
                    f"(a *Screen, *ScreenContent, or ContentView declared in {MAIN_SOURCE_DIR}/); "
                    "a padded component is not a screen")
        return None

    @staticmethod
    def screen_frame_capture_error(project_root, review_target, state_id, state_controls):
        """A screen-frame design is a whole screen. A Swiftshot preview capture must render a production
        screen at the device size (Swiftshot draws the real status bar and safe areas). An XCUITest capture
        is only for keyboard-open states: it must launch the shipped app, wait for the keyboard, and keep a
        full-screen simulator screenshot as an attachment."""
        if UI_CONTRACT.PREVIEW_TARGET.fullmatch(review_target):
            return UI_CONTRACT._preview_capture_error(project_root, review_target, state_id)
        path, _, method = review_target.partition("#")
        source = (Path(project_root) / path).read_text(encoding="utf-8")
        if not re.search(rf"func\s+{re.escape(method)}\s*\(", source):
            return None
        if not UI_CONTRACT._KEYBOARD_WAIT.search(source):
            return (f"UI state {state_id} review capture {method} is an XCUITest capture but never waits for the "
                    "keyboard (app.keyboards); only keyboard-open states use XCUITest, every other state is a "
                    "Swiftshot #Preview capture")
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
