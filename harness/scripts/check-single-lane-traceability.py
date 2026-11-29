#!/usr/bin/env python3
"""Validate single-lane acceptance rows and their recorded XCTest / Swift Testing evidence (iOS).

iOS port of the Android single-lane traceability gate. Usage:
    check-single-lane-traceability.py <feature-dir> --planning|--test|--evaluate <project-root>

Each `## Acceptance Test Cases` row must name a Swift test file and method inside a test target and an
`xcodebuild test` command scoped with `-only-testing:<Target>/<Suite>[/<method>]`. In `--evaluate` mode
every row needs passing evidence in `acceptance-evidence.json`: either an `xcresult` bundle (read with
`xcrun xcresulttool`) or a JUnit report converted from one.
"""
import json
import re
import subprocess
import sys
import xml.etree.ElementTree as ET
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import swift_test_source  # noqa: E402

TEST_TARGETS = ("NotesTakingAppiOSTests", "NotesTakingAppiOSUITests")
HEADER = ("| Test ID | Covers AC | Test layer | Test file and method | Shared scenario(s) | "
          "Setup and action | Required assertions | Exact command |")


def fail(message):
    sys.exit(f"FAIL: {message}")


def xcresult_cases(bundle: Path):
    """Yield (target, identifier, result) for every test case in an .xcresult bundle."""
    try:
        raw = subprocess.run(["xcrun", "xcresulttool", "get", "test-results", "tests", "--path", str(bundle)],
                             check=True, capture_output=True, text=True).stdout
        data = json.loads(raw)
    except (OSError, subprocess.CalledProcessError, ValueError) as exc:
        fail(f"cannot read xcresult {bundle}: {exc}")

    def walk(node, target):
        if node.get("nodeType", "").endswith("test bundle"):
            target = node.get("name", "")
        if node.get("nodeType") == "Test Case":
            yield target, node.get("nodeIdentifier", ""), node.get("result", "")
        for child in node.get("children", []):
            yield from walk(child, target)

    for root_node in data.get("testNodes", []):
        yield from walk(root_node, "")


def main():
    if len(sys.argv) != 4 or sys.argv[2] not in ("--planning", "--test", "--evaluate"):
        sys.exit("Usage: check-single-lane-traceability.py <feature-dir> --planning|--test|--evaluate <project-root>")
    feature, mode, root = Path(sys.argv[1]), sys.argv[2], Path(sys.argv[3])
    contract = (feature / "test-plan.md").read_text()
    section = re.search(r"(?ms)^## Acceptance Test Cases\s*$\n(.*?)(?=^## |\Z)", contract)
    if not section:
        fail("missing Acceptance Test Cases section")
    if HEADER not in section.group(1):
        fail("invalid acceptance table header")
    rows = []
    for line in section.group(1).splitlines():
        cells = [cell.strip().strip("`") for cell in line.strip().strip("|").split("|")]
        if cells and cells[0].startswith("TC-") and not re.fullmatch(r"TC-[0-9]+", cells[0]):
            fail(f"invalid single-lane acceptance test ID: {cells[0]}")
        if cells and re.fullmatch(r"TC-[0-9]+", cells[0]):
            if len(cells) != 8 or any(not cell for cell in cells):
                fail(f"invalid acceptance row: {line}")
            rows.append(cells)
    if not rows or len({row[0] for row in rows}) != len(rows):
        fail("missing or duplicate single-lane acceptance test IDs")

    evidence = {}
    if mode == "--evaluate":
        try:
            entries = json.loads((feature / "acceptance-evidence.json").read_text())
            evidence = {entry["test_id"]: entry for entry in entries}
            if len(evidence) != len(entries):
                fail("duplicate acceptance evidence IDs")
        except (OSError, ValueError, KeyError, TypeError) as exc:
            fail(f"invalid acceptance-evidence.json: {exc}")

    for test_id, _ac, _layer, target, scenarios, setup, assertions, command in rows:
        if "#" not in target:
            fail(f"{test_id} must name a test file and method")
        filename, method = target.split("#", 1)
        file_match = re.fullmatch(rf"({'|'.join(TEST_TARGETS)})/[\w/]+\.swift", filename)
        if not file_match or not re.fullmatch(r"[A-Za-z_]\w*", method):
            fail(f"{test_id} has invalid test target (expected <TestTarget>/…/<Suite>.swift#<method>)")
        test_target, suite = file_match.group(1), Path(filename).stem
        if re.search(r"\b(?:opens?|opening|navigates? to)\s+(?:the\s+)?(?:existing\s+)?(?:target\s+)?(?:editor\s+)?route\b",
                     setup + " " + assertions, re.I):
            journey = re.search(r"(?ms)^## Production Journey Boundary\s*$\n(.*?)(?=^## |\Z)", contract)
            if not journey or filename not in journey.group(1) or method not in journey.group(1):
                fail(f"{test_id} route claim is not owned by the production journey")
        scope = rf"-only-testing:{test_target}/{re.escape(suite)}(?:/{re.escape(method)}(?:\(\))?)?(?:[\s`'\"]|$)"
        if not re.search(r"(?:^|\s)xcodebuild\s", command) or not re.search(r"\stest(?:\s|$)", command) \
                or not re.search(scope, command):
            fail(f"{test_id} must use an xcodebuild test command scoped with -only-testing:{test_target}/{suite}")
        if re.search(r"record(?:ing)?Snapshot|isRecording\s*=\s*true|SNAPSHOT_RECORD", command):
            fail(f"{test_id} records a screenshot golden")
        paths = re.findall(r"sharedContracts/test-scenarios/[\w.-]+\.json", scenarios)
        if not paths and scenarios != "N/A — no API":
            fail(f"{test_id} has invalid shared scenarios")

        if mode != "--planning":
            try:
                source = (root / filename).read_text()
            except OSError:
                fail(f"{test_id} declared test source is missing")
            ok, reason, _line = swift_test_source.analyze(root, filename, method)
            if not ok:
                fail(f"{test_id} declared test method is missing or is not an XCTest/Swift Testing test ({reason})")
            match = swift_test_source.method_match(source, method)
            body = source[match.end():]
            body = re.split(r"\n\s*(?:@\w+[^\n]*\n\s*)*(?:(?:public|private|internal|fileprivate|final|override)\s+)*func\s+\w+\s*\(",
                            body, maxsplit=1)[0]
            for path in paths:
                if not (root / path).is_file() and not (root.parents[1] / path).is_file() or Path(path).name not in body:
                    fail(f"{test_id} declared scenario is missing or not referenced")

        if mode == "--evaluate":
            entry = evidence.get(test_id, {})
            if entry.get("exit_status") != 0 or not isinstance(entry.get("test_count"), int) or entry["test_count"] < 1:
                fail(f"{test_id} has no successful nonempty test evidence")
            executed = entry.get("executed_command", "")
            if not re.search(scope, executed):
                fail(f"{test_id} evidence command is not scoped to {test_target}/{suite}")
            if entry.get("xcresult"):
                bundle = Path(entry["xcresult"])
                if bundle.is_absolute() or ".." in bundle.parts:
                    fail(f"{test_id} has invalid xcresult path")
                wanted = (f"{suite}/{method}()", f"{suite}/{method}")
                cases = [result for tgt, ident, result in xcresult_cases(root / bundle)
                         if tgt == test_target and ident.endswith(wanted)]
                if len(cases) != 1 or cases[0] != "Passed":
                    fail(f"{test_id} has no passing {test_target}/{suite}/{method} test case in {bundle}")
            else:
                report = Path(entry.get("junit_xml", ""))
                if not entry.get("junit_xml") or report.is_absolute() or ".." in report.parts:
                    fail(f"{test_id} needs an xcresult or junit_xml evidence path")
                try:
                    tree = ET.parse(root / report)
                    cases = [case for case in tree.iter("testcase")
                             if case.get("name", "").removesuffix("()") == method
                             and case.get("classname", "").split(".")[-1] == suite]
                except (OSError, ET.ParseError, ValueError):
                    fail(f"{test_id} JUnit report is missing or invalid")
                if len(cases) != 1 or any(cases[0].find(name) is not None for name in ("failure", "error", "skipped")):
                    fail(f"{test_id} has no passing JUnit test case")
    print(f"PASS: {len(rows)} single-lane acceptance test row(s) have valid traceability in {mode} mode.")


if __name__ == "__main__":
    main()
