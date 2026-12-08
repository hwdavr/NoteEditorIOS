---
name: ios-implementation
description: Implement an iOS feature across data, domain, and UI layers sequentially.
---

# Skill — iOS Implementation (Data + Domain + UI)

## Purpose
Implement only the layers affected by the approved change, in small verified increments.
Do not load or execute a Data, Domain, or UI section merely because another layer is in scope.
---

## Load

**At a new session, load L1:**
- rule `ARCH` (skip if already loaded this session — L1 is session-scoped)
- rule `IMPL` (skip if already loaded this session)
- rule `TEST` is auto-loaded as a system rule — do not re-read

**Then load only triggered context:**
- rule `API` when API is `Required` or excepted
- rules `SUI`, `L10N`, `docs/product/design_system.md`, `UI_contract.md`, and mockups when the slice affects UI
- rules `NAV`, `ANL`, and `OBS` only when their Rule Applicability decision is `Required` or excepted
- rule `SEC` when `SEC` is Required or excepted, or the slice newly triggers Keychain, ATS, WKWebView, AI/model, SDK, or security-sensitive boundaries

**Single-change plan** (`api-contract-update`) and the bug-fixing skill's Implementation stage:
- `$FEATURE_DIR/implementation-plan.md` — approved plan: Rule Applicability, file list, UI State Stages
- `$FEATURE_DIR/intent.md` and `specs/` deltas — approved behavior and stories
- `$FEATURE_DIR/design/` — approved mockups and `*.layout.json` (view these before implementing UI)

**Sliced lane** (`sliced-lane-generator`):
- From the common harness root, run `bash harness/scripts/print-context-index.sh --platform ios --feature-dir "$FEATURE_DIR" --slice "$FEATURE_ID"` and use its hashes and source pointers.
- Read only the selected `tasks.md` user story, its row in the plan's `## Slices` table (UI, visual-verification, and journey flags), mapped requirement rows, and its Acceptance Coverage rows in `implementation-plan.md`. A legacy workspace reads its `test-plan.md` rows and `feature_list.json` entry instead.
- Read the summary only for execution-stage evidence, blockers, and decisions made after approval; never treat it as a second requirement source.

---

## Execute

Use the approved plan or generated context index to select affected layers. Skip unaffected layers.
Analytics and observability are conditional: never add events or logs only to turn their decision into `Required`; neither is mandatory.

### Layer 1 — Data Layer
1. **API / DTO**: If API changed, update `sharedContracts/openapi.yaml` first. Add/modify DTOs in `Data/<feature>/Remote/DTOs/`. Optional fields use `T?`. Enums must decode with an unknown/fallback case defensively.
2. **SwiftData / Persistence**: `@Model` in `Data/<feature>/Local/`. Use `VersionedSchema` for schema migration.
3. **Repository**: Implement protocol in Data layer. Explicitly map DTO → Domain model inside repository (**never pass DTOs to upper layers**). Translate API errors to domain errors before leaving this layer. Handle nil defensively: `dto.field ?? defaultValue`.

---

### Layer 2 — Domain Layer
1. **Domain Models**: Structs only. Import **no SwiftUI or UIKit framework classes**. Add unknown/fallback to enums.
2. **Repository Protocol**: Define signatures with domain models and `async throws`. Framework-independent.
3. **Use Cases**: One use case does one thing. Owns business validation, filtering, sorting, and coordination. Never call data sources directly or import UI frameworks.

---

### Layer 3 — UI Layer
1. **ViewModel**: `@Observable` class — one per screen. Handle all states: loading, success, empty, error, retry. Call use cases only (**never call repositories or data sources directly**). Emit one-off events via closures. Add structured logs only when OBS is `Required`.
2. **UI Models & Mappers**: Create UI models and Domain → UI mappers in ViewModel layer when formatting is needed.
3. **SwiftUI View**: Split into stateless `Content` + stateful `Screen` wrapper. View design mockups before writing UI. All text via `String(localized:)` (**no hardcoded strings**). Add `.accessibilityIdentifier("stable_name")` to all interactive elements. Follow `docs/product/design_system.md` semantic tokens. If the slice owns visual verification (Visual verification Yes in the plan's `## Slices`), implement capture per contract.
4. **Navigation & Analytics**: Enum-based routes when NAV is `Required`. Fire analytics from ViewModel (not Views) when ANL is `Required`; otherwise keep `analytics: none`. Add strings to `Localizable.xcstrings`.

---

## Output

Record the stage from the common harness root once the build passes: `python3 harness/scripts/record-stage.py "$FEATURE_DIR" --stage Implementation --platform ios -- xcodebuild … build` (sliced lane: `--stage Implement --slice <feature_id>`). It is recorded only on exit 0. List the changed files in `$FEATURE_DIR/summary.md` (the slice's `## Slice <ID>` section in the sliced lane); never edit the Stage Progress table.

---

## Done When

**This stage is complete when every applicable Execute section rule is mechanically verified:**
- [ ] All layer rules from Execute sections above are satisfied (no DTO leaks, no business logic in Views, no dummy code, etc.)
- [ ] Rule Applicability decisions are implemented or retained with their approved rationale
- [ ] Build compiles without errors (full `xcodebuild build` gate runs at Code Quality Fix)

**APPROVED →** Return to the active workflow file.
