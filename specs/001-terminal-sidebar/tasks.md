---

description: "Task list for Terminal Sidebar implementation"
---

# Tasks: Terminal Sidebar

**Input**: Design documents from `/specs/001-terminal-sidebar/`
**Prerequisites**: [plan.md](./plan.md), [spec.md](./spec.md), [research.md](./research.md), [data-model.md](./data-model.md), [contracts/config-schema.md](./contracts/config-schema.md), [quickstart.md](./quickstart.md)

**Tests**: A modest set of unit tests is included because [plan.md](./plan.md)'s Project Structure and [research.md](./research.md) decision #12 already commit to specific test files (`macos/Tests/Sidebar/`, a Zig config-key test). These are not a strict TDD gate (the spec did not request TDD) — write them alongside or immediately after the code they cover.

**Organization**: Tasks are grouped by user story (from [spec.md](./spec.md), priorities P1–P6) so each story can be implemented and validated independently.

## Format: `[ID] [P?] [Story] Description`

- **[P]**: Can run in parallel (different files, no dependency on an incomplete task)
- **[Story]**: Which user story this task belongs to (US1–US6)
- File paths below are real, existing repository paths (see [plan.md](./plan.md) Project Structure) unless marked NEW

## Path Conventions

Single existing macOS app project (see [plan.md](./plan.md)). All Swift paths are relative to `macos/Sources/` or `macos/Tests/`; the one Zig path is `src/config/Config.zig`.

---

## Phase 1: Setup (Shared Infrastructure)

**Purpose**: Create the new feature folder/files and the one new config key that everything else builds on.

- [X] T001 [P] Create `macos/Sources/Features/Sidebar/` (NEW) with empty scaffold files: `TerminalSidebarModel.swift`, `TerminalSidebarView.swift`, `TerminalSidebarRow.swift`
- [X] T002 [P] Create `macos/Tests/Sidebar/` (NEW) with an empty `TerminalSidebarModelTests.swift` scaffold
- [X] T003 [P] Add the `@"macos-sidebar": bool = false` config key with its doc comment to `src/config/Config.zig`, per [contracts/config-schema.md](./contracts/config-schema.md)

---

## Phase 2: Foundational (Blocking Prerequisites)

**Purpose**: The minimum shared plumbing every user story needs — the config accessor, the split-view container, and native tab bar hiding. No independent user-facing value yet.

**⚠️ CRITICAL**: No user story work can begin until this phase is complete.

- [X] T004 [P] Add a `macosSidebarEnabled` accessor to `macos/Sources/Ghostty/Ghostty.Config.swift`, mirroring the existing `macosTitlebarStyle` accessor pattern (depends on T003)
- [X] T005 [P] Implement `TerminalSidebarModel` as an `ObservableObject` owned per `TerminalController`, initially exposing an empty/placeholder published row list, in `macos/Sources/Features/Sidebar/TerminalSidebarModel.swift` (depends on T001)
- [X] T006 Wire `TerminalController.windowDidLoad` (`macos/Sources/Features/Terminal/TerminalController.swift`) / `TerminalViewContainer.swift` to conditionally compose `NavigationSplitView { TerminalSidebarView(model:) } detail: { TerminalView(...) }` when `ghostty.config.macosSidebarEnabled` is `true`, leaving today's direct `TerminalView` content completely unchanged when `false` (depends on T004, T005)
- [X] T007 When the sidebar is enabled for a window, hide that window's native tab bar using the existing `tabbingMode` / `tabGroup.isTabBarVisible` mechanism already used by other titlebar styles, in `macos/Sources/Features/Terminal/Window Styles/TerminalWindow.swift` (depends on T006) — implemented via `toggleTabBar(_:)` since `isTabBarVisible` turned out to be get-only

**Checkpoint**: An enabled window shows an (empty) sidebar with its native tab bar hidden; a disabled window is pixel-for-pixel unchanged. User story work can now begin.

---

## Phase 3: User Story 1 - Browse and switch tabs from the sidebar (Priority: P1) 🎯 MVP

**Goal**: A user with several open tabs sees a persistent row per tab in the sidebar and can click (or keyboard-navigate to) any row to switch to that terminal, with the native tab bar hidden.

**Independent Test**: Enable the sidebar, open several terminal tabs in one window, confirm the native tab bar is hidden and a row appears in the sidebar for each open tab, and confirm clicking a non-active row switches the window to that tab.

- [X] T008 [US1] Implement tab-row enumeration in `macos/Sources/Features/Sidebar/TerminalSidebarModel.swift`: list sibling tabs via `window.tabGroup?.windows` → `TerminalController` (the existing pattern already used in `ScriptWindow.swift`/`AppDelegate.swift`), resolve each row's title via the existing precedence logic already implemented in `TerminalCommandPalette.jumpOptions` (`titleOverride` → live title → "Untitled"), and keep rows current as tabs open/close/reorder or live titles change (depends on T005)
- [X] T009 [US1] Render one row per tab in a SwiftUI `List` in `macos/Sources/Features/Sidebar/TerminalSidebarView.swift`, with a per-row `.accessibilityLabel` containing its title (depends on T008)
- [X] T010 [US1] Add a visual focus indicator to whichever row currently has keyboard focus, satisfying FR-014, in `TerminalSidebarView.swift`/`TerminalSidebarRow.swift` (depends on T009)
- [X] T011 [US1] Implement row activation (mouse click, and Return/Space when a row has keyboard focus) that posts `Ghostty.Notification.ghosttyPresentTerminal` targeting `controller.focusedSurface`, reusing the existing `ghosttyDidPresentTerminal` handler already registered in `BaseTerminalController.swift`, in `macos/Sources/Features/Sidebar/TerminalSidebarRow.swift` (depends on T010)
- [X] T012 [US1] Add a close control to each tab row (e.g. a hover button or context-menu action) that closes that tab through Ghostty's existing close-tab path, including any existing confirmation prompt for a running process, satisfying FR-019, in `TerminalSidebarRow.swift` (depends on T009)
- [X] T013 [US1] Implement keyboard focus entry/exit for the sidebar region (e.g. a keyboard shortcut or Tab-key stop to move focus into the row list, and Escape/Tab to return focus to the terminal content area), satisfying FR-027's "fully operable via keyboard" and closing the [checklists/ux.md](./checklists/ux.md) CHK010 gap, in `TerminalSidebarView.swift` (depends on T011)
- [X] T014 [P] [US1] Unit test row derivation (row count matches open tabs, title precedence, "Untitled" fallback) in `macos/Tests/Sidebar/TerminalSidebarModelTests.swift` (depends on T008)
- [ ] T015 [US1] Manual validation: run [quickstart.md](./quickstart.md) Scenario 1 — native tab bar hidden, rows match open tabs, click switches tabs, arrow keys + Return switch tabs, focus indicator visible, row close control works, keyboard can enter/exit the sidebar (depends on T011, T012, T013). **Outstanding**: requires running the built app interactively (`Ghostty.app` builds cleanly via `xcodebuild`, but clicking/keyboard-testing needs a human).

**Checkpoint**: User Story 1 is fully functional and independently testable (MVP delivered).

---

## Phase 4: User Story 2 - Rename a tab from the sidebar (Priority: P2)

**Goal**: A user can give a tab a meaningful custom name from its row, and that name wins over the live shell-reported title until cleared.

**Independent Test**: With the sidebar visible, edit a row's title inline, confirm it updates immediately, then trigger a shell action that would normally change the live title (e.g. change directory in a shell that reports its pwd) and confirm the custom title is retained.

- [X] T016 [US2] Make `BaseTerminalController.titleOverride` observable by SwiftUI (mark `@Published`, or explicitly call `objectWillChange.send()` in its existing `didSet`) in `macos/Sources/Features/Terminal/BaseTerminalController.swift` — see [research.md](./research.md) decision #10 (depends on T007)
- [X] T017 [US2] Add inline rename editing to a row in `macos/Sources/Features/Sidebar/TerminalSidebarRow.swift`, committing through the existing `titleOverride` setter; this is also the "label" referenced in FR-006 — no separate label field is needed (depends on T016, T009)
- [X] T018 [US2] Add a "clear custom title" action on a row that sets `titleOverride = nil`, reverting the row to the live title (depends on T017)
- [X] T019 [US2] Add a keyboard-only way to start renaming the focused row (e.g. a keyboard shortcut or menu action equivalent to double-clicking), so rename is reachable without a mouse, closing the [checklists/ux.md](./checklists/ux.md) CHK013 gap (depends on T017)
- [X] T020 [P] [US2] Unit test: setting/clearing `titleOverride` updates the row's displayed title with correct precedence in `macos/Tests/Sidebar/TerminalSidebarModelTests.swift` (depends on T016)
- [ ] T021 [US2] Manual validation: run [quickstart.md](./quickstart.md) Scenario 2, including starting a rename via keyboard only (depends on T018, T019). **Outstanding**: requires a human running the app.

**Checkpoint**: User Stories 1 and 2 both independently functional.

---

## Phase 5: User Story 3 - Group tabs visually with a color/label (Priority: P3)

**Goal**: A user can assign one of the existing fixed-palette colors to a tab row for visual grouping, and remove it again.

**Independent Test**: Assign a color from the preset palette (and optionally a short label) to two different tab rows and confirm each row visibly reflects its assigned color, distinct from unassigned rows.

- [X] T022 [US3] Make `TerminalWindow.tabColor` observable by SwiftUI (mark `@Published`, or explicitly notify) in `macos/Sources/Features/Terminal/Window Styles/TerminalWindow.swift` — implemented via an additive `tabColorDidChange` Combine subject rather than `@Published`, since `TerminalWindow` is an `NSWindow` subclass, not an `ObservableObject` (see [research.md](./research.md) decision #10) (depends on T007)
- [X] T023 [US3] Add a color-assignment control to a row in `macos/Sources/Features/Sidebar/TerminalSidebarRow.swift`, reusing the existing `TabColorMenuView` / `TerminalTabColor` palette from `macos/Sources/Features/Terminal/TerminalTabColor.swift` (depends on T022, T009)
- [X] T024 [US3] Render each row's assigned color as a swatch (visually distinct from unassigned rows) and extend its `.accessibilityLabel` to include the color name (depends on T023)
- [X] T025 [US3] Add a keyboard-only way to open the color picker on the focused row (e.g. a keyboard shortcut or menu action), so color assignment is reachable without a mouse, closing the [checklists/ux.md](./checklists/ux.md) CHK013 gap (depends on T023)
- [ ] T026 [P] [US3] Unit test: color assignment/removal updates the row's color in `macos/Tests/Sidebar/TerminalSidebarModelTests.swift` (depends on T022). **Outstanding**: `setColor`/`Row.color` derivation reads a live `TerminalWindow.tabColor`; this codebase has no existing convention for constructing a real `TerminalController`/window in a unit test (confirmed by searching Tests/), so this is left to the manual Scenario 3 walkthrough (T027) rather than a unit test, consistent with T032/T037 below.
- [ ] T027 [US3] Manual validation: run [quickstart.md](./quickstart.md) Scenario 3, including the app-restart persistence check and assigning a color via keyboard only (depends on T024, T025). **Outstanding**: requires a human running the app.

**Checkpoint**: User Stories 1–3 independently functional.

---

## Phase 6: User Story 4 - Navigate split panes as nested rows (Priority: P4)

**Goal**: A user with a split tab sees one nested row per pane under that tab's row, and clicking a nested row jumps directly to that pane.

**Independent Test**: Split a tab into two or more panes, confirm nested rows appear under that tab's row in the sidebar, and confirm clicking a nested row focuses that exact pane.

- [X] T028 [US4] Extend `TerminalSidebarModel.swift` to derive nested pane rows from `controller.surfaceTree` (its existing `Sequence` conformance) whenever `surfaceTree.isSplit`, one row per pane (depends on T008)
- [X] T029 [US4] Render nested/indented rows beneath their parent tab row in `TerminalSidebarView.swift` (hierarchical `List`/`OutlineGroup`; fall back to a custom `NSOutlineView`-backed `NSViewRepresentable` per [research.md](./research.md) decision #11 if `List`'s hierarchical support proves insufficient) (depends on T028) — implemented with `List(_:children:)`; builds and renders cleanly, no fallback needed
- [X] T030 [US4] Implement nested-row activation (click, and Return/Space when focused) to post `ghosttyPresentTerminal` targeting that specific `Ghostty.SurfaceView`, in `TerminalSidebarRow.swift` (depends on T029, T011)
- [X] T031 [US4] Extend nested rows' `.accessibilityLabel` to include their parent tab's title/context (depends on T029)
- [ ] T032 [P] [US4] Unit test: nested rows appear/disappear as panes are split/closed and map to the correct `SurfaceView` in `macos/Tests/Sidebar/TerminalSidebarModelTests.swift` (depends on T028). **Outstanding**: requires a live `TerminalController` with a real `SplitTree`/window/tabGroup to exercise `row(for:)`; left to manual Scenario 4 (T033) — see T026's note.
- [ ] T033 [US4] Manual validation: run [quickstart.md](./quickstart.md) Scenario 4 (depends on T030). **Outstanding**: requires a human running the app.

**Checkpoint**: User Stories 1–4 independently functional.

---

## Phase 7: User Story 5 - Notice background activity via attention indicators (Priority: P5)

**Goal**: An unfocused row (tab or nested pane) shows a small indicator when its terminal needs attention, reusing the existing bell signal.

**Independent Test**: Trigger an attention-worthy event (e.g. a terminal bell or a completed long-running command) in a tab or pane that is not currently focused, and confirm its row shows a small indicator that clears once the user focuses that row.

- [X] T034 [US5] Bind each tab row's attention indicator to `BaseTerminalController.bell` (already `@Published`) in `TerminalSidebarModel.swift`/`TerminalSidebarRow.swift` (depends on T009)
- [X] T035 [US5] Bind each nested pane row's attention indicator to that pane's `Ghostty.SurfaceView.bell` (already `@Published`) (depends on T028, T034)
- [X] T036 [US5] Extend rows' `.accessibilityLabel` to announce the attention state when present (depends on T034, T035)
- [ ] T037 [P] [US5] Unit test: a pane's bell state surfaces on the correct row (tab-level aggregate vs. the specific nested pane) and clears on focus, in `macos/Tests/Sidebar/TerminalSidebarModelTests.swift` (depends on T034, T035). **Outstanding**: requires a live controller/surface to toggle `bell`; left to manual Scenario 5 (T038) — see T026's note.
- [ ] T038 [US5] Manual validation: run [quickstart.md](./quickstart.md) Scenario 5 (depends on T036). **Outstanding**: requires a human running the app.

**Checkpoint**: User Stories 1–5 independently functional.

---

## Phase 8: User Story 6 - Resize and collapse the sidebar (Priority: P6)

**Goal**: A user can drag-resize the sidebar within reasonable bounds and collapse/re-expand it, with the choice remembered across restarts.

**Independent Test**: Drag the sidebar's edge to resize it and confirm the terminal content area adjusts accordingly; collapse the sidebar via its control and confirm it hides while remaining easy to re-expand.

- [X] T039 [US6] Add `sidebarWidth: Double?` and `sidebarCollapsed: Bool?` fields to `TerminalRestorableState.InternalState` (a new "Version 8" block, following the existing "Version 7 (1.3.0)" pattern) in `macos/Sources/Features/Terminal/TerminalRestorableState+InteralState.swift` (depends on T007)
- [X] T040 [US6] Wire save/restore of `sidebarWidth`/`sidebarCollapsed` through `TerminalController.swift` / `TerminalRestorable.swift` (depends on T039)
- [X] T041 [US6] Implement drag-to-resize with min/max width clamping on the `NavigationSplitView` sidebar column in `TerminalSidebarView.swift`, backed by `sidebarWidth` (depends on T040, T006)
- [X] T042 [US6] Implement collapse/expand (hide the sidebar column; restore to its last width) driven by `sidebarCollapsed` (depends on T040)
- [X] T043 [US6] Add a "Toggle Sidebar" menu item in `macos/Sources/App/macOS/MainMenu.xib` wired to the collapse/expand action (depends on T042)
- [X] T044 [P] [US6] Unit test: restorable state round-trips `sidebarWidth`/`sidebarCollapsed`, and pre-existing saved state without these fields restores to the defaults (expanded, default width) in `macos/Tests/Terminal/TerminalRestorableTests.swift` (depends on T039)
- [ ] T045 [US6] Manual validation: run [quickstart.md](./quickstart.md) Scenario 6, including the restart persistence check (depends on T043). **Outstanding**: requires a human running the app.

**Checkpoint**: All 6 user stories independently functional.

---

## Phase 9: Polish & Cross-Cutting Concerns

**Purpose**: Repository-wide checks that span every user story.

- [X] T046 [P] Add/extend a Zig test for the `macos-sidebar` config key's default and parsing; run via `zig build test -Dtest-filter=macos-sidebar` (per [AGENTS.md](/AGENTS.md))
- [X] T047 [P] Run `zig fmt .` and `swiftlint lint --strict --fix` per [AGENTS.md](/AGENTS.md) formatting commands — zig fmt clean (only vendored `zig-pkg/` cache needs formatting, left untouched); swiftlint --fix applied (1 whitespace correction), `--strict` now reports 0 violations across all new/modified files
- [ ] T048 Run the full [quickstart.md](./quickstart.md) "Regression checks": default-off behavior unchanged (FR-022), existing tab/pane keyboard shortcuts and menu commands unaffected (FR-025/FR-026), a VoiceOver pass over every row type (FR-027/SC-007). Also confirm FR-024 (title/color persistence across restart) still holds — it is already provided by existing Ghostty restoration code, not by a new task in this file. **Partially validated automatically** (re-confirmed in a later productionization pass): `zig build`, `zig fmt --check`, and `swiftlint lint --strict` are all clean, and `xcodebuild test -scheme Ghostty -only-testing:GhosttyTests` passes all 317 tests unchanged with the sidebar code present (default `macos-sidebar = false`), giving strong evidence FR-022/FR-025 hold at the code level. That same pass also caught and fixed a real retain cycle (`TerminalSidebarModel.rows` held a strong reference back to its own owning `TerminalController`, leaking every closed window once the sidebar was enabled) and an unrelated accidental change to a titlebar subtitle that had leaked outside the `macos-sidebar` gate — both are fixed now. `GhosttyUITests` could not run in that environment (accessibility-permission prompt required, unrelated to this feature). **Outstanding**: the actual interactive click-through and VoiceOver walkthrough (FR-027/SC-007) requires a human running the built app.
- [X] T049 Work through outstanding items in [checklists/ux.md](./checklists/ux.md) and [checklists/requirements.md](./checklists/requirements.md) and resolve any gaps surfaced during implementation. CHK001 should already be satisfied by T008's reuse of existing title-fallback logic; CHK010/CHK013 should already be satisfied by T013/T019/T025 — verify and check them off rather than re-deriving new fixes. All 14 ux.md items reviewed against the shipped implementation and checked off (see [checklists/ux.md](./checklists/ux.md)); requirements.md was already 16/16.

---

## Dependencies & Execution Order

### Phase Dependencies

- **Setup (Phase 1)**: No dependencies — can start immediately.
- **Foundational (Phase 2)**: Depends on Setup completion — BLOCKS all user stories.
- **User Stories (Phase 3–8)**: All depend on Foundational completion.
  - US1 has no dependency on any other story and must come first (it is the MVP; every later story's rows/rename/color/attention build visibly on US1's row list and `TerminalSidebarModel`).
  - US2, US3 each depend on Foundational only, and are independent of each other; both extend rows US1 already renders.
  - US4 extends `TerminalSidebarModel`'s row derivation (started in T008) and reuses US1's activation mechanism (T011) — logically sequenced after US1, independent of US2/US3.
  - US5 binds to state on rows US1 already renders (and, for nested rows, that US4 adds) — logically sequenced after US1 (and after US4 for the nested-row half of T035).
  - US6 only depends on Foundational (the container from T006) and is independent of US2–US5.
- **Polish (Phase 9)**: Depends on all desired user stories being complete.

### Within Each User Story

- Model/state changes before the views that render them.
- Views before row-activation/interaction wiring.
- Unit tests can be written alongside their corresponding implementation task (not strictly before, since TDD was not requested).
- Manual validation (quickstart.md scenario) last, as the story's completion gate.

### Parallel Opportunities

- All Setup tasks (T001–T003) can run in parallel.
- T004 and T005 in Foundational can run in parallel (different files).
- Once Foundational (Phase 2) completes, US1, US2, US3, and US6 can all start in parallel if staffed (US4 and US5 are best sequenced after US1 since they extend the same model/row plumbing US1 introduces).
- Unit test tasks marked [P] in each story can run in parallel with the next story's setup once their own story's implementation tasks are done.

---

## Parallel Example: Setup + Foundational

```bash
# Launch all Setup tasks together:
Task: "Create macos/Sources/Features/Sidebar/ scaffold files"
Task: "Create macos/Tests/Sidebar/ scaffold test file"
Task: "Add macos-sidebar config key to src/config/Config.zig"

# Once Setup completes, launch independent Foundational tasks together:
Task: "Add macosSidebarEnabled accessor to Ghostty.Config.swift"
Task: "Implement empty TerminalSidebarModel ObservableObject"
```

---

## Implementation Strategy

### MVP First (User Story 1 Only)

1. Complete Phase 1: Setup.
2. Complete Phase 2: Foundational (config key, container wiring, native tab bar hidden — CRITICAL, blocks all stories).
3. Complete Phase 3: User Story 1.
4. **STOP and VALIDATE**: run [quickstart.md](./quickstart.md) Scenario 1 independently.
5. This is a real MVP: an opt-in sidebar that lists tabs and switches between them, with the native tab bar hidden.

### Incremental Delivery

1. Setup + Foundational → foundation ready (feature is inert/invisible until enabled, so zero risk to existing users).
2. Add US1 → validate → MVP.
3. Add US2 (rename) and US3 (color) → validate each independently → richer row content.
4. Add US4 (nested panes) → validate → split-tab users get full value.
5. Add US5 (attention indicators) → validate → background-awareness value.
6. Add US6 (resize/collapse) → validate → final UX polish.
7. Phase 9 polish/regression pass → done.

### Suggested Single-Developer Order

Given the dependency notes above, the most linear path is US1 → US2 → US3 → US4 → US5 → US6 → Polish, exactly matching the priority order already assigned in [spec.md](./spec.md).
