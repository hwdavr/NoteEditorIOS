---
name: ui-verification
description: iOS mechanics for the UI conformance review — simulator review captures at the Pen frame size, accessibility structural checks, side-by-side comparison, user approval. No screenshot goldens.
---

# Skill — UI Verification (iOS mechanics)

## Purpose

The common `ui-verification` skill (`.agents/skills/ui-verification/SKILL.md` in the common harness)
owns the conformance-review process: pre-review, severity table, user review, and output. This skill
gives the iOS mechanics for each step. Run every command from this app's root.

A design-tool export and a native render never match pixel for pixel, so appearance is approved by
people and structure is checked by tests:

1. **Review capture** — the shipped app, launched by an XCUITest on a simulator whose logical size
   equals the state's Viewport (the Pen frame size in pt), with the state's deterministic fixture,
   appearance, locale, and Dynamic Type size. The simulator draws the real status bar, safe areas,
   keyboard, and sheet/dialog dimming, so no simulated chrome is added.
2. **Structural check** — a test asserts the required `accessibilityIdentifier`s are present, ordered,
   hittable/visible, unclipped, with frames within the contract tolerance (default 4pt position/spacing,
   5% size). Expected values come from the state's `*.layout.json`, not from measuring the PNG.
3. **Component reuse** — the state's components come from the design system's iOS Component Registry.
4. **Side-by-side review** — capture beside the approved design; the user approves or requests changes.

Never record, commit, or compare a screenshot golden: no snapshot-testing reference images, no
recording mode, and no pixel-similarity score is acceptance evidence.

## Load

- `docs/product/design_system.md` (tokens, components, iOS Component Registry) in the common harness.
- `$FEATURE_DIR/UI_contract.md`, the approved design images and their `*.layout.json`, `test-plan.md`
  → UI State Verification, and `implementation-plan.md` → UI State Stages.
- The common and iOS `testing-runtime-evidence.md`; `swiftui-rules.md`, localization, navigation, and
  security rules only when Required, excepted, or diff-triggered.

## Execute

### 1. Build and static readiness

```bash
xcodebuild -project NotesTakingAppiOS.xcodeproj -scheme NotesTakingAppiOS -destination 'platform=iOS Simulator,name=iPhone 16' build
swiftlint
bash harness/scripts/check-swiftui-rules.sh
```

All must exit 0. A missing simulator runtime for a required check is Blocked, never PASS.

### 2. Render review captures

Each state's review capture is a method in `NotesTakingAppiOSUITests/<Feature>ReviewCaptureTests.swift`.
It launches the shipped app with `XCUIApplication().launch()` (launch arguments may select deterministic
fixture data, never an isolated screen host), drives the real UI to the state, takes
`XCUIScreen.main.screenshot()`, and keeps it as an `XCTAttachment` with `lifetime = .keepAlways`.
Pick the simulator whose logical size matches the Viewport (e.g. iPhone 16 = 393x852 pt). Run the
capture and export its attachment into the workspace:

```bash
xcodebuild test -project NotesTakingAppiOS.xcodeproj -scheme NotesTakingAppiOS \
  -destination 'platform=iOS Simulator,name=iPhone 16' -resultBundlePath Build/ui-review.xcresult \
  -only-testing:NotesTakingAppiOSUITests/<Feature>ReviewCaptureTests
xcrun xcresulttool export attachments --path Build/ui-review.xcresult --output-path Build/ui-review-attachments
```

Copy each state's PNG to `$FEATURE_DIR/evidence/ui/<state-id>.png`. Never resize a capture or a design
export to make them match — a size mismatch is a contract error to fix. `check-ui-contract.py` rejects a
screen-frame capture that does not launch the shipped app, take a full-screen screenshot, and keep it as
an attachment.

### 3. Structural checks

Run each state's structural test (unit test for view-model-driven structure, or XCUITest for runtime
layout). It asserts presence, order, visibility, clipping/overlap, and frames against the contract
tolerance for every critical element, using stable `accessibilityIdentifier`s. A failure returns to
implementation.

### 4. Side-by-side comparison

```bash
python3 harness/scripts/ui-comparison.py "$FEATURE_DIR"
```

It writes `$FEATURE_DIR/evidence/ui/compare/<state-id>.png` (design left, capture right) and `index.md`.
The images are a review aid only; nothing is compared pixel by pixel. Rerun after every recapture.
Then follow the common skill's pre-review (`evidence/ui/compare/findings.md`) and user review.

### 5. Rich-text appearance claims

A claim that formatted text is visible needs a test asserting the rendered `AttributedString` runs
(`inlinePresentationIntent`, font traits, underline/strikethrough attributes), plus the review capture:

```bash
# from the common harness root
bash harness/scripts/check-rendered-output-contract.sh --platform ios \
  --project-root ios --test-file <file> --test-method <method> --claim <claim>
```

## Output

Fill `$FEATURE_DIR/ui_verification.json` from the common `harness/templates/ui-verification-template.json`
(set `review_capture_test` to the XCUITest `…ReviewCaptureTests.swift#method`) and validate:

```bash
# from the common harness root
bash harness/scripts/check-ui-verification-artifact.sh "$FEATURE_DIR"
bash harness/scripts/check-visual-evidence-contract.sh --platform ios "$FEATURE_DIR" --evaluate
```

## Done When

- Build, SwiftLint, and SwiftUI rules exit 0.
- Every state has a simulator capture at its Viewport, a passing structural check, and its registered
  components called from the planned UI files.
- The user approved every state; no Critical or unaccepted Major difference remains.
- `ui_verification.json` passes both validators with no placeholders.
