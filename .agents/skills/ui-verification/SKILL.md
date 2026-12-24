---
name: ui-verification
description: iOS mechanics for the UI conformance review — Swiftshot review captures of named #Previews at the design frame size, accessibility structural checks, side-by-side comparison, user approval. No screenshot goldens.
---

# Skill — UI Verification (iOS mechanics)

## Purpose

The common `ui-verification` skill (`.agents/skills/ui-verification/SKILL.md` in the common harness)
owns the conformance-review process: pre-review, severity table, user review, and output. This skill
gives the iOS mechanics for each step. Run every command from this app's root.

A design-tool export and a native render never match pixel for pixel, so appearance is approved by
people and structure is checked by tests:

1. **Review capture** — a named `#Preview` of the production screen, rendered by
   [Swiftshot](https://github.com/LukasAnda/swiftshot) at the state's Viewport (the design frame's size
   in pt) with the state's deterministic fixture, appearance, locale, and Dynamic Type size. Swiftshot
   runs the app binary against the iOS Simulator runtime without booting a simulator and draws the real
   status bar and safe areas, so no simulated chrome is added. **Keyboard-open states** (`system-ime` in
   Required regions) keep an XCUITest simulator capture, because Swiftshot does not draw the keyboard.
2. **Structural check** — a test asserts the required `accessibilityIdentifier`s are present, ordered,
   hittable/visible, unclipped, with frames within the contract tolerance (default 4pt position/spacing,
   5% size). Expected values come from the state's `*.layout.json`, not from measuring the PNG.
3. **Component reuse** — the state's components come from the design system's iOS Component Registry.
4. **Side-by-side review** — capture beside the approved design; the user approves or requests changes.

Never record, commit, or compare a screenshot golden: no snapshot-testing reference images, no
recording mode, and no pixel-similarity score is acceptance evidence.

The design image is whatever the state's `Design image` in `UI_contract.md` names. Which design tool
exported it is decided by `UX/design-tool.json` through the `ui-design-tool` skill; this skill never
opens a design file.

## Load

- `UX/design-system/README.md` and its `visual-rules.md` (tokens), `components.md` (components, iOS Component Registry)
  and `business-knowledge.md` (pattern choice and behavior) in the common harness.
- `$FEATURE_DIR/UI_contract.md`, the approved design images and their `*.layout.json`, the previews
  named by state ID and the tests tagged `state:<State ID>` (`harness/scripts/lib/test_tags.py`;
  plans name no test), and `implementation-plan.md` → UI State Stages.
- The common and iOS `testing-runtime-evidence.md`; `swiftui-rules.md`, localization, navigation, and
  security rules only when Required, excepted, or diff-triggered.

## Execute

### 1. Build and static readiness

```bash
xcodebuild -project NotesTakingAppiOS.xcodeproj -scheme NotesTakingAppiOS -destination 'platform=iOS Simulator,name=iPhone 16e' build
swiftlint
bash harness/scripts/check-swiftui-rules.sh
```

All must exit 0. Confirm Swiftshot and the device for each Viewport:

```bash
swiftshot --version          # 1.0 or later (brew install lukasanda/tap/swiftshot; Apple silicon)
swiftshot devices            # installed iOS runtimes and each device's pt size
```

A missing Swiftshot, iOS Simulator runtime, or device whose pt size equals a Viewport is Blocked,
never PASS. Never run `swiftshot list`: it creates and boots a simulator.

### 2. Render review captures

**Swiftshot capture (every state except keyboard-open).** Each state's review capture is a named preview
in `NotesTakingAppiOS/ReviewPreviews/<Feature>ReviewPreviews.swift`, named after the state ID:

```swift
#if DEBUG
#Preview("invite-expiry-selected") {
    ShareInviteScreen(model: .reviewFixture(.expirySelected))
}
#endif
```

- The file and every review fixture it uses are wrapped in `#if DEBUG` (this is the approved use, not a
  workaround), and the file is added to the app target.
- A `screen-frame` preview calls the production `*Screen`, `*ScreenContent`, or `ContentView` with the
  state's fixture, never a component padded to the viewport. It uses no `.fixedLayout`,
  `.sizeThatFitsLayout`, or `.previewLayout`: those drop the status bar and safe areas.
- Appearance, locale, and Dynamic Type come from Swiftshot flags, not preview modifiers.

Render it on the device whose pt size equals the Viewport (e.g. iPhone 16e = 390x844 pt):

```bash
swiftshot run --project NotesTakingAppiOS.xcodeproj --scheme NotesTakingAppiOS \
  --devices "<device>" --previews "<state-id>" \
  [--appearances dark] [--languages <locale>] [--text-sizes <size>] --output Build/ui-review
```

The PNG is `Build/ui-review/<locale>/<device>-<state-id>.png`. Never run `swiftshot verify`, `record`,
or `accept`, and never commit a `screenshots-baseline/`: those are screenshot goldens.

**XCUITest capture (keyboard-open states only).** A method in
`NotesTakingAppiOSUITests/<Feature>ReviewCaptureTests.swift` launches the shipped app with
`XCUIApplication().launch()` (launch arguments may select deterministic fixture data), focuses the input,
waits for `app.keyboards`, takes `XCUIScreen.main.screenshot()`, and keeps it as an `XCTAttachment` with
`lifetime = .keepAlways`. Tag it `state:<State ID>`. Run it on the simulator whose pt size equals the Viewport and export it:

```bash
xcodebuild test -project NotesTakingAppiOS.xcodeproj -scheme NotesTakingAppiOS \
  -destination 'platform=iOS Simulator,name=<device>' -resultBundlePath Build/ui-review.xcresult \
  -only-testing:NotesTakingAppiOSUITests/<Feature>ReviewCaptureTests
xcrun xcresulttool export attachments --path Build/ui-review.xcresult --output-path Build/ui-review-attachments
```

Copy each state's PNG to `$FEATURE_DIR/evidence/ui/<state-id>.png`. Never resize a capture or a design
export to make them match — a size mismatch is a contract error to fix. `check-ui-contract.py` rejects a
review capture that is not one of these two forms, a command that does not run `swiftshot run` with the
state's `--previews` and a `--devices`, any `swiftshot verify`/`record`/`accept`, a screen-frame preview
that renders no production screen or shrinks the canvas, and an XCUITest capture that never waits for
the keyboard.

### 3. Structural checks

Run each state's structural test (unit test for view-model-driven structure, or XCUITest for runtime
layout), tagged `state:<State ID>`, with its `.xcresult` in
`$FEATURE_DIR/evidence/test-results/ios/`. It asserts presence, order, visibility, clipping/overlap, and frames against the contract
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

Fill `$FEATURE_DIR/ui_verification.json` (one file keyed by platform, `"platforms": {"android": …, "ios": …}`,
when the change covers both apps) from the common `harness/templates/ui-verification-template.json`
(set `capture.renderer` to `swiftshot` with its `device`, or `xcuitest` for a keyboard-open-only run;
set each state's `capture_sha256` to the hash of the capture the user approved) and validate:

```bash
# from the common harness root
bash harness/scripts/check-ui-verification-artifact.sh "$FEATURE_DIR"
bash harness/scripts/check-visual-evidence-contract.sh --platform ios "$FEATURE_DIR" --evaluate
```

## Done When

- Build, SwiftLint, and SwiftUI rules exit 0.
- Every state has a Swiftshot capture at its Viewport (an XCUITest simulator capture for a keyboard-open
  state), a passing structural check, and its registered
  components called from the planned UI files.
- The user approved every state; no Critical or unaccepted Major difference remains.
- `ui_verification.json` passes both validators with no placeholders.
