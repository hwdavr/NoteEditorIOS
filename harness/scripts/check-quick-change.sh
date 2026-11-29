#!/usr/bin/env bash
# Validate a quick-change workspace record and the diff scope it covers (iOS port: Swift/SwiftUI paths).
# Usage: check-quick-change.sh <change-dir> [--complete] [--base <ref>]
#   default     record is Approved/Archived, entry check complete, diff within lane scope
#   --complete  additionally: Result filled with 'Self-check: pass', Archived, (behavior) every
#               FR/AC in the specs/ delta present in the living capability file (archive-change.py ran),
#               and (appearance) ui_verification.json with every state approved and PASS
set -euo pipefail

[ $# -ge 1 ] || { echo "usage: $0 <change-dir> [--complete] [--base <ref>]" >&2; exit 2; }

exec python3 - "$@" <<'PY'
import json
import os
import re
import subprocess
import sys
from pathlib import Path

MAX_PROD_KT = 5            # production Swift files: refactor, bug-fix, appearance
MAX_PROD_KT_BEHAVIOR = 12  # behavior (may touch existing screens)
PROD_SOURCE = re.compile(r"^NotesTakingAppiOS/.*\.swift$")
MAX_NEW_ACS = 3
ENTRY_ITEMS = 6
RULE_IDS = ("ARCH", "IMPL", "TEST", "SUI", "L10N", "NAV", "API", "OBS", "ANL", "SEC")
NEVER_REQUIRED = ("NAV", "API", "SEC")
HEADINGS = ["## Intent", "## Entry Check", "## Scenario Affected", "## Files", "## Tests", "## Result"]
ALLOWED = [
    PROD_SOURCE,
    re.compile(r"^NotesTakingAppiOS(?:UI)?Tests/"),
    re.compile(r"^\.scratch/"),
    re.compile(r"^docs/product/requirements/[^/]+\.md$"),
]
STRINGS = re.compile(r"^NotesTakingAppiOS/.*(?:\.xcstrings|/[\w-]+\.lproj/Localizable\.strings)$")
EXTRA_ALLOWED = {
    "behavior": [STRINGS],
    "appearance": [STRINGS, re.compile(r"^NotesTakingAppiOS/.*\.xcassets/"), re.compile(r"^NotesTakingAppiOS/.*/Fonts?/[^/]+$")],
}
KINDS = ("refactor", "behavior", "bug-fix", "test-only", "appearance")
APPEARANCE_FORBIDDEN = re.compile(r"ViewModel|UiState|UIState|Mapper|UseCase|/Data/|/Domain/|/Services/|Navigation")
CONTRACT_PATH = re.compile(r"(^|/)(?:DTOs?|Remote)/|DTOs?\.swift$|Dto\.swift$")
CONTRACT_CODE = re.compile(r"@Model\b|\bVersionedSchema\b|\bSchemaMigrationPlan\b|\bMigrationStage\b|\bURLRequest\(|"
                           r"\bNavigationStack\s*[({]|\.navigationDestination\s*\(")
SWIFTUI_VIEW = re.compile(r":\s*(?:some\s+)?View\b[^\n]*\{|\bvar\s+body\s*:\s*some\s+View\b")
AC_ID = re.compile(r"^#### Scenario:\s*(AC-\d+)", re.M)
FR_ID = re.compile(r"^### Requirement:\s*(FR-\d+)", re.M)

args = sys.argv[1:]
change_dir = Path(args.pop(0)).resolve()
complete = False
base = None
while args:
    a = args.pop(0)
    if a == "--complete":
        complete = True
    elif a == "--base" and args:
        base = args.pop(0)
    else:
        print(f"unknown argument: {a}", file=sys.stderr)
        sys.exit(2)

errors = []

def fail(msg):
    errors.append(msg)

def git(*cmd, check=True):
    # The diff is the app's: code lives in the app repo, which may be a submodule of the docs repo.
    r = subprocess.run(["git", "-C", str(app_root), *cmd], capture_output=True, text=True)
    if check and r.returncode != 0:
        raise SystemExit(f"FAIL: git {' '.join(cmd)}: {r.stderr.strip()}")
    return r

def section(text, heading):
    m = re.search(rf"^{re.escape(heading)}\s*$(.*?)(?=^## |\Z)", text, re.M | re.S)
    return m.group(1).strip() if m else None

intent_path = change_dir / "intent.md"
if not intent_path.is_file():
    print(f"FAIL: {change_dir} has no intent.md", file=sys.stderr)
    sys.exit(1)
text = intent_path.read_text()

# --- record ---
if not re.search(r"^\*\*Lane\*\*:\s*quick-change\s*$", text, re.M):
    fail("intent.md must declare '**Lane**: quick-change'")
status_m = re.search(r"^\*\*Status\*\*:\s*(.*)$", text, re.M)
status = status_m.group(1).strip() if status_m else ""
if not re.match(r"(Approved|Archived)\b", status):
    fail(f"intent.md **Status** must be Approved or Archived (found '{status or 'none'}')")
kind_m = re.search(r"^\*\*Kind\*\*:\s*(\S+)\s*$", text, re.M)
kind = kind_m.group(1) if kind_m else ""
if kind not in KINDS:
    fail(f"intent.md **Kind** must be one of {', '.join(KINDS)} (found '{kind or 'none'}')")
for h in HEADINGS:
    if section(text, h) is None:
        fail(f"intent.md is missing '{h}'")

entry = section(text, "## Entry Check") or ""
if re.search(r"^\s*-\s*\[ \]", entry, re.M):
    fail("Entry Check has an unchecked item; route to harness-planning or bug-fixing")
if len(re.findall(r"^\s*-\s*\[[xX]\]", entry, re.M)) < ENTRY_ITEMS:
    fail(f"Entry Check must keep all {ENTRY_ITEMS} checked items")

root = Path(subprocess.run(["git", "-C", str(change_dir), "rev-parse", "--show-toplevel"],
                           capture_output=True, text=True, check=True).stdout.strip())
# root holds the change record and living requirements (the common harness repo). The code under
# review lives in app_root: HARNESS_PROJECT_ROOT, else the current repo when it is an app submodule
# inside root, else root itself (single-repo layout).
app_root = root
if os.environ.get("HARNESS_PROJECT_ROOT"):
    app_root = Path(os.environ["HARNESS_PROJECT_ROOT"]).resolve()
else:
    cwd_top = subprocess.run(["git", "rev-parse", "--show-toplevel"], capture_output=True, text=True)
    if cwd_top.returncode == 0:
        candidate = Path(cwd_top.stdout.strip()).resolve()
        if candidate != root.resolve() and root.resolve() in candidate.parents:
            app_root = candidate

scenario = section(text, "## Scenario Affected") or ""
specs = sorted((change_dir / "specs").glob("*.md")) if (change_dir / "specs").is_dir() else []
tests = section(text, "## Tests") or ""
if not scenario or scenario.startswith("<"):
    fail("Scenario Affected is not filled in")
elif kind in ("refactor", "test-only", "appearance"):
    if not re.match(r"None\b", scenario):
        fail(f"a {kind} must declare 'Scenario Affected: None — {kind}'")
    if specs:
        fail(f"a {kind} must not have specs/ deltas")
elif kind in ("behavior", "bug-fix"):
    if not re.search(r"[\w-]+\.md#AC-\d+", scenario):
        fail(f"a {kind} must cite '<capability>.md#AC-###' under Scenario Affected")
    if not (re.search(r"\bRED:", tests) and re.search(r"\bGREEN:", tests)):
        fail(f"a {kind} must record 'RED:' and 'GREEN:' runs under Tests")
    if kind == "bug-fix" and specs:
        fail("a bug-fix restores specified behavior and must not have specs/ deltas")
if kind == "behavior":
    if len(specs) != 1:
        fail(f"a behavior change needs exactly one specs/<capability>.md delta (found {len(specs)})")
    for p in specs:
        d = p.read_text()
        if "## REMOVED Requirements" in d:
            fail(f"specs/{p.name}: quick-change deltas may not REMOVE requirements")
        added = section(d, "## ADDED Requirements")
        if added is None and "## MODIFIED Requirements" not in d:
            fail(f"specs/{p.name}: needs '## ADDED Requirements' or '## MODIFIED Requirements'")
        n_added = len(re.findall(r"^### Requirement:", added or "", re.M))
        if n_added > 1:
            fail(f"specs/{p.name}: adds {n_added} requirements (limit 1)")
        living = root / "docs/product/requirements" / p.name
        if not living.is_file():
            fail(f"specs/{p.name}: living capability file {living.relative_to(root)} not found")
        else:
            new_acs = set(AC_ID.findall(d)) - set(AC_ID.findall(living.read_text()))
            if len(new_acs) > MAX_NEW_ACS:
                fail(f"specs/{p.name}: adds {len(new_acs)} new scenarios ({', '.join(sorted(new_acs))}); limit {MAX_NEW_ACS}")
    approach = section(text, "## Approach")
    if approach is None:
        fail("a behavior change must record '## Approach' (data flow, UiState/event changes, components)")
    else:
        filled = [l for l in approach.splitlines() if re.match(r"\s*-\s+\S", l) and "<" not in l]
        if not filled:
            fail("'## Approach' has no filled bullet; replace the <placeholders>")
    rules = section(text, "## Rule Applicability")
    if rules is None:
        fail("a behavior change must record '## Rule Applicability' with all ten rows")
    else:
        for rid in RULE_IDS:
            m = re.search(rf"^\|\s*{rid}\s*\|\s*([^|]*)\|", rules, re.M)
            if not m:
                fail(f"Rule Applicability is missing the {rid} row")
                continue
            decision = m.group(1).strip()
            if not re.match(r"(Required|Not applicable — \S|Exception — approved by \S)", decision):
                fail(f"Rule Applicability {rid}: decision must be Required, 'Not applicable — <reason>', or 'Exception — approved by <user/date>' (found '{decision}')")
            elif rid in NEVER_REQUIRED and decision.startswith(("Required", "Exception")):
                fail(f"Rule Applicability {rid} is {decision.split()[0]}; that change is outside quick-change scope")
shared_approved = False
if kind == "appearance":
    src_m = re.search(r"^\*\*Design source\*\*:\s*(.*)$", text, re.M)
    if not src_m or not src_m.group(1).strip() or "<" in src_m.group(1):
        fail("an appearance change must name its '**Design source**:' (frame + node IDs, approved contract state, or design system)")
    diffs = section(text, "## Differences")
    if diffs is None:
        fail("an appearance change must record '## Differences' (reference value → current code value)")
    elif not [l for l in diffs.splitlines()
              if l.startswith("|") and "<" not in l and not re.match(r"\|[\s|:-]*\|\s*$", l)][1:]:
        fail("'## Differences' has no filled row; replace the <placeholders>")
    shared_approved = bool(re.search(r"^\*\*Shared change\*\*:\s*Approved — \S", text, re.M))

if complete:
    result = section(text, "## Result") or ""
    if not result or result.startswith("<"):
        fail("Result must record gate commands, exit codes, and test counts")
    if not status.startswith("Archived"):
        fail("--complete requires **Status**: Archived")
    if kind == "behavior":
        for p in specs:
            living = root / "docs/product/requirements" / p.name
            if not living.is_file():
                continue  # reported above
            d, lt = p.read_text(), living.read_text()
            missing = (set(FR_ID.findall(d)) - set(FR_ID.findall(lt))) | (set(AC_ID.findall(d)) - set(AC_ID.findall(lt)))
            if missing:
                fail(f"specs/{p.name}: {', '.join(sorted(missing))} not in {living.relative_to(root)}; "
                     f"run archive-change.py instead of setting Archived by hand")
    if not re.search(r"Self-check:\s*pass\b", result, re.I):
        fail("Result must record 'Self-check: pass' (Stage 3 diff self-check)")
    if kind == "appearance":
        report = change_dir / "ui_verification.json"
        try:
            states = json.loads(report.read_text()).get("state_results") or []
        except (OSError, ValueError, AttributeError):
            states = None
        if not states:
            fail("an appearance change needs ui_verification.json with state_results (run ui-verification)")
        else:
            for st in states:
                if st.get("review_decision") != "approved" or st.get("result") != "PASS":
                    fail(f"ui_verification.json state '{st.get('state_id', '?')}' is not approved and PASS")

# --- diff scope ---
if base is None:
    for cand in ("origin/HEAD", "origin/main", "main", "origin/master", "master"):
        if git("rev-parse", "--verify", "-q", cand, check=False).returncode == 0:
            base = cand
            break
if base is None:
    print("FAIL: no base ref found; pass --base <ref>", file=sys.stderr)
    sys.exit(1)
mb = git("merge-base", "HEAD", base).stdout.strip()
changed = set(git("diff", "--name-only", mb).stdout.split())
changed |= set(git("ls-files", "--others", "--exclude-standard").stdout.split())

def on_base(path):
    return git("cat-file", "-e", f"{mb}:{path}", check=False).returncode == 0

prod_kt = []
ui_files = []
for path in sorted(changed):
    if any(p.search(path) for p in EXTRA_ALLOWED.get(kind, [])):
        continue
    if not any(p.search(path) for p in ALLOWED):
        extra = {"behavior": ", String Catalog", "appearance": ", String Catalog, asset catalogs, fonts"}.get(kind, "")
        fail(f"{path}: outside quick-change scope (only NotesTakingAppiOS Swift{extra}, test targets, .scratch, living requirements)")
        continue
    if PROD_SOURCE.search(path):
        if CONTRACT_PATH.search(path):
            fail(f"{path}: DTO/API contract changes are outside quick-change scope")
        prod_kt.append(path)
        f = app_root / path
        src = f.read_text() if f.is_file() else ""
        if kind == "appearance":
            if APPEARANCE_FORBIDDEN.search(path) or not re.search(r"/(?:Views|DesignSystem)/", path):
                fail(f"{path}: an appearance change edits SwiftUI views under Views/ or DesignSystem/ only (no ViewModel, UI state, mapper, use case, data, domain, service, or navigation file)")
            elif "/DesignSystem/" in path:
                if not shared_approved:
                    fail(f"{path}: theme edits change every consumer; record '**Shared change**: Approved — <user, date>'")
            elif not on_base(path):
                fail(f"{path}: new file; an appearance change edits existing SwiftUI view files only")
            elif not SWIFTUI_VIEW.search(src):
                fail(f"{path}: not a SwiftUI view file; an appearance change edits SwiftUI views only")
            else:
                ui_files.append(path)
        elif SWIFTUI_VIEW.search(src):
            if kind != "behavior":
                fail(f"{path}: contains a SwiftUI view; only a behavior or appearance quick change may edit existing screens")
            elif not on_base(path):
                fail(f"{path}: new SwiftUI view file; quick change edits existing screens only (new screens/components use harness-planning)")
            else:
                ui_files.append(path)
        m = CONTRACT_CODE.search(src)
        if m:
            fail(f"{path}: contains {m.group(0)}; SwiftData schema/migration, API, or navigation changes are outside quick-change scope")
if kind == "test-only" and prod_kt:
    fail(f"a test-only change must not modify production code ({len(prod_kt)} file(s))")
limit = MAX_PROD_KT_BEHAVIOR if kind == "behavior" else MAX_PROD_KT
if len(prod_kt) > limit:
    fail(f"{len(prod_kt)} production Swift files changed (limit {limit})")
if ui_files and not re.search(r"structur", tests, re.I):
    fail("existing-screen UI changes need a structural accessibility test listed under Tests")

if errors:
    for e in errors:
        print(f"FAIL: {e}", file=sys.stderr)
    sys.exit(1)
mode = "complete" if complete else "scope"
print(f"PASS: quick-change {change_dir.name} ({kind}, {mode}; {len(prod_kt)} production Swift file(s) vs {base})")
PY
