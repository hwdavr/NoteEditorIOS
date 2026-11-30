# Runtime Testing Evidence Rules — iOS

iOS mechanics for split rule `RUNTIME-EVIDENCE` (`.agents/project-rules.yml`, mobile-harness-engineering root): its common file owns the contract. The gates named here run from this app's root.

## When to Load

Load this rule when the approved scope or submitted diff touches SwiftUI rendering, user gestures,
navigation/back stack, navigation state recreation, post-return persistence, iOS SDK behavior,
hardware/device capabilities, models, locales, permissions, the software keyboard, or visual evidence.

## Runtime Selection and Execution

- Use the iOS Simulator (e.g. `iPhone 16`) for XCUITest flows; use a physical device only when no
  simulator runtime is available.
- Use `XCUIApplication` with stable `accessibilityIdentifier`s for all interactive and structural elements.
- Do not use `sleep()` — use `waitForExistence(timeout:)`, `waitForNonExistence(timeout:)`, or expectations.
- Do not call a real production backend; use deterministic local mocked endpoints.
- When a UI-test loopback server supplies the mocked endpoint, it must start before app launch, pass a
  validated loopback URL through the composition boundary, record redacted method/path/status receipts,
  and stop at teardown. Listener failure, missing URL, zero requests, or a live-network fallback is
  blocked evidence (`check-ui-test-http-boundary.sh`).
- Launch arguments may select deterministic fixture data; they must never boot an isolated screen host,
  preview, or substitute root view in place of the shipped app entry.

## Platform-Bound Evidence

A platform-bound feature requires a real XCUITest boundary test under `NotesTakingAppiOSUITests/`, run
with `xcodebuild test -only-testing:NotesTakingAppiOSUITests/<Class>`, in addition to deterministic
unit/integration tests. The test must exercise the shipped adapter against the declared iOS API or
resource and assert an observable platform result (`check-platform-evidence.sh`). Fake adapters, fake
callbacks, and seam instantiation are supplemental. If a required runtime, simulator, model, locale,
permission, or service is unavailable, the command must fail or record `Blocked`/`Revise`.

## Production Journey Boundary

For navigation, state preservation, back stack, destination recreation, or post-return persistence, the
XCUITest launches the shipped app (`XCUIApplication().launch()`), performs real gestures through stable
identifiers, crosses the declared return boundary (navigation-bar back, dismiss, or a second gesture),
then queries a visible element and asserts it (`check-journey-test-contract.sh`). Direct ViewModel calls,
internal state mutation, manually invoked closures, and view-only tests are supplemental. Register shipped
journeys in the common `docs/product/journey-registry.yaml` and run
`bash harness/scripts/check-journey-registry.sh --platform ios --run-all` when the workflow requires it.

## IME Window Boundary

Keyboard geometry is proven in the shipped app: the XCUITest taps the real input, waits for
`app.keyboards` to exist, measures the controls' `frame` against the keyboard's top edge, dismisses the
keyboard (Return key, swipe, or tap outside), waits for it to disappear, and asserts restored geometry.
Record the open/dismiss methods, the scoped `xcodebuild test -only-testing:` command, and the run result
(`.xcresult` or a JUnit report converted from it) in the test plan's `IME Production Boundary` table. A
skipped test (`XCTSkip`, `.disabled`) never counts.

## UI Conformance Evidence

UI appearance is approved by a conformance review, never by a screenshot golden. For every
`UI_contract.md` state the iOS `ui-verification` skill produces:

- **Review capture**: a named `#Preview` in `…/ReviewPreviews/<Feature>ReviewPreviews.swift#<state-id>`
  that renders the production screen with the state's fixture, rendered by `swiftshot run --devices
  <device> --previews "<state-id>"` on the device whose pt size equals the Viewport, copied to
  `evidence/ui/<state-id>.png`. A keyboard-open state instead uses an XCUITest
  `…ReviewCaptureTests.swift#<state>` that launches the shipped app on that simulator, waits for
  `app.keyboards`, takes `XCUIScreen.main.screenshot()`, and keeps it as an `XCTAttachment`, exported from
  the `.xcresult`. Never resize a capture or an export to make them match. A missing Swiftshot, runtime,
  or device is Blocked.
- **Structural check**: a test asserting required `accessibilityIdentifier`s are present, ordered,
  visible, unclipped, and within the contract tolerance (default 4pt position/spacing, 5% size).
- **Approval**: the user's decision per state in `ui_verification.json`, beside the side-by-side image
  from `ui-comparison.py`.

Snapshot-testing reference images, recording modes (including `swiftshot verify`/`record`/`accept`),
and pixel-similarity scores are not acceptance evidence. Post-test external screencaps (`xcrun simctl io booted screenshot`) may support a review but
are not the review capture of record.

## Rendered Rich-Text Evidence

Claims that bold, italic, underline, strikethrough, code, monospace, or another inline style is visibly
rendered require a test asserting the rendered `AttributedString` runs (`inlinePresentationIntent`, font
traits, underline/strikethrough attributes) plus the state's review capture
(`check-rendered-output-contract.sh`). Model marks, raw string contents, toolbar state, and a non-empty
PNG alone are supplemental.
