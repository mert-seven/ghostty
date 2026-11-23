---
description: "Task list for Sidebar Folders"
---

# Tasks: Sidebar Folders

**Input**: Design documents from `/specs/002-sidebar-folders/` — [plan.md](./plan.md), [research.md](./research.md), [data-model.md](./data-model.md), [spec.md](./spec.md)

**Tests**: This project's existing convention (see [001-terminal-sidebar/tasks.md](../001-terminal-sidebar/tasks.md)) is unit tests for extracted pure logic and store mutation methods, plus a manual end-to-end pass for integration-level behavior — not full UI-automation tests. Followed identically here.

**Organization**: Tasks are grouped by user story so each story is independently completable and testable, per [spec.md](./spec.md)'s prioritized User Scenarios. Status reflects what has already been implemented against this plan; all implementation phases below are complete, verified against the current source tree.

## Format: `[ID] [P?] [Story] Description`

- **[P]**: Can run in parallel (different files, no dependency)
- **[Story]**: Which user story this task belongs to (US1, US2, US3, US4, or FOUND for foundational/cross-cutting)

## Phase 1: Foundational (data model + registry) — blocks every user story

- [X] T001 [FOUND] Define `FolderRecord: Codable, Identifiable, Equatable` and `TerminalSidebarFolderStore` (canonical-per-tab-group registry, delegate-to-first-window pattern) in `macos/Sources/Features/Sidebar/TerminalSidebarFolderStore.swift`
- [X] T002 [P] [FOUND] Unit tests for `TerminalSidebarFolderStore` mutation methods (`createFolder`/`deleteFolder`/`rename`/`setCollapsed`/`seed`) in `macos/Tests/Sidebar/TerminalSidebarFolderStoreTests.swift`
- [X] T003 [FOUND] Add `folderID: UUID?` and `lazy var folderStore` to `TerminalController`, conform to `TerminalSidebarFolderStore.Controller`, wire `folderStore.invalidate()` into `windowWillClose`, add `folderID` to `UndoState` in `macos/Sources/Features/Terminal/TerminalController.swift`
- [X] T004 [P] [FOUND] Add stable `id: UUID` to `BaseTerminalController` in `macos/Sources/Features/Terminal/BaseTerminalController.swift`
- [X] T005 [FOUND] `TerminalController: Transferable` conformance in `macos/Sources/Features/Terminal/TerminalController+Transferable.swift`

**Checkpoint**: Registry and per-tab folder membership exist and are unit-tested; no UI yet.

## Phase 2: User Story 1 — Create a folder and drag tabs into it (P1) 🎯 MVP

**Goal**: "+ New Folder" creates an empty folder; dragging a tab onto another tab or onto a folder groups it, without disrupting any terminal.

**Independent Test**: Per [spec.md](./spec.md) US1 — click "+ New Folder" for an empty folder; drag one ungrouped tab onto another to auto-create "Untitled Folder" with both as members; drag a third tab onto an existing folder.

- [X] T006 [US1] Extract pure `TerminalSidebarModel.partition(folderIDs:tabFolderIDs:)` and rewrite `refresh()`/row derivation to render folder rows (in creation order) above ungrouped tab rows, with member tabs as folder-row `children`, in `macos/Sources/Features/Sidebar/TerminalSidebarModel.swift`
- [X] T007 [P] [US1] Unit tests for `partition` (grouping, nil-as-ungrouped, orphaned-folder-id-as-ungrouped, no-folders case) in `macos/Tests/Sidebar/TerminalSidebarModelTests.swift`
- [X] T008 [US1] `createFolder()`, `moveTab(_:into:)` action methods on `TerminalSidebarModel`, subscribing to `folderStore.objectWillChange` in `resubscribeToSiblings()`, in `macos/Sources/Features/Sidebar/TerminalSidebarModel.swift`
- [X] T009 [US1] "+ New Folder" footer button in `macos/Sources/Features/Sidebar/TerminalSidebarView.swift`
- [X] T010 [US1] `.draggable(controller)` on tab rows and `.dropDestination(for: TerminalController.self)` on tab and folder rows (tab-onto-tab auto-creates via `createFolder()` + two `moveTab` calls; tab-onto-folder calls `moveTab` once), with drop-target hover highlight, in `macos/Sources/Features/Sidebar/TerminalSidebarRow.swift`

**Checkpoint**: US1 fully functional and independently testable — folders can be created explicitly or via drag, and populated via drag.

## Phase 3: User Story 2 — Rename and collapse/expand a folder (P2)

**Goal**: Folders can be renamed inline (reusing the existing tab rename UX) and collapsed/expanded without affecting member tabs.

**Independent Test**: Per [spec.md](./spec.md) US2 — rename a folder inline; collapse a folder with members (rows hide, tabs stay open); expand it again; observe the empty-folder caption when applicable.

- [X] T011 [US2] Generalize rename gating (`beginRename()`/commit flow) from `row.isTab` to `row.isTab || row.isFolder`, routing to `model.rename` → `folderStore.rename`, with empty/whitespace-only rejection, in `macos/Sources/Features/Sidebar/TerminalSidebarRow.swift`
- [X] T012 [US2] `toggleFolderCollapsed(_ row:)` action on `TerminalSidebarModel`, and folder-row leading content (disclosure chevron reflecting `isFolderCollapsed` + folder glyph) plus tap-to-toggle instead of `onActivate`, in `macos/Sources/Features/Sidebar/TerminalSidebarRow.swift`
- [X] T013 [US2] Empty-folder "drag a tab here" caption when `row.isFolder && row.memberCount == 0 && !row.isFolderCollapsed`, in `macos/Sources/Features/Sidebar/TerminalSidebarRow.swift`

**Checkpoint**: US2 fully functional — folders are nameable and collapsible independent of US3/US4.

## Phase 4: User Story 3 — Delete a folder without closing its tabs (P3)

**Goal**: Deleting a folder ungroups every member (never closes them) and removes the folder row.

**Independent Test**: Per [spec.md](./spec.md) US3 — delete a folder with two members; both remain open as ungrouped top-level rows; delete an empty folder with no other effect.

- [X] T014 [US3] `deleteFolder(_ row:)` on `TerminalSidebarModel` — clears `folderID` on every current member controller, then calls `folderStore.deleteFolder`, in `macos/Sources/Features/Sidebar/TerminalSidebarModel.swift`
- [X] T015 [US3] "Delete Folder" destructive context-menu item on folder rows, in `macos/Sources/Features/Sidebar/TerminalSidebarRow.swift`
- [X] T016 [P] [US3] Unit test coverage for `deleteFolder`/`deleteFolderOfUnknownIDIsANoOp` at the store level, in `macos/Tests/Sidebar/TerminalSidebarFolderStoreTests.swift`

**Checkpoint**: US3 fully functional — folder deletion is safe and never closes a terminal.

## Phase 5: User Story 4 — Folders and membership survive an app restart (P4)

**Goal**: Folder existence, title, collapsed state, and tab membership persist across quit/relaunch, and pre-feature saved state restores cleanly with no folders.

**Independent Test**: Per [spec.md](./spec.md) US4 — create/rename/populate folders, collapse one, quit, relaunch, confirm everything matches; separately, confirm a pre-feature snapshot restores with every tab ungrouped and no error.

- [X] T017 [US4] Add Version 9 `folderID: UUID?` / `folderRecords: [FolderRecord]?` fields (comment-delimited, no version bump) and update `init(from controller:)`, in `macos/Sources/Features/Terminal/TerminalRestorableState+InteralState.swift`
- [X] T018 [US4] Restore-time `folderStore.seed(with:)` wiring per window, in `macos/Sources/Features/Terminal/TerminalRestorable.swift`
- [X] T019 [P] [US4] `folderIDAndFolderRecordsRoundTrip` test (encode/decode current `InternalState` with folder fields populated), in `macos/Tests/Terminal/TerminalRestorableTests.swift`
- [X] T020 [P] [US4] `folderIDAndFolderRecordsDefaultToNilWhenMissing` test (a pre-feature `LegacyInternalStateV8` stand-in, missing the Version 9 keys, decodes cleanly to `nil`), in `macos/Tests/Terminal/TerminalRestorableTests.swift`

**Checkpoint**: US4 fully functional — all four user stories now independently satisfied.

## Phase 6: Documentation

- [X] T021 [FOUND] `specs/002-sidebar-folders/spec.md`
- [X] T022 [FOUND] `specs/002-sidebar-folders/plan.md`
- [X] T023 [FOUND] `specs/002-sidebar-folders/research.md`
- [X] T024 [FOUND] `specs/002-sidebar-folders/data-model.md`
- [X] T025 [FOUND] `specs/002-sidebar-folders/tasks.md` (this file)

## Phase 7: Verification

- [X] T026 [FOUND] `swiftlint lint --strict --fix` over all touched Swift files — 0 violations
- [X] T027 [FOUND] `zig build` (macOS app build, no `-Demit-macos-app=false`) — succeeds. Fixed two real defects surfaced only by a full build/test pass: `TerminalSidebarRowView`'s `.dropDestination` action closure didn't return `Bool` (compile error), and the pre-existing `sidebarWidthAndCollapsedRoundTrip` test call site was missing the new `folderID`/`folderRecords` arguments (compile error) — both in place before this phase, not new regressions from this feature's design.
- [X] T028 [P] [FOUND] Ran `TerminalSidebarModelTests`, `TerminalSidebarFolderStoreTests`, and `TerminalRestorableTests` (including the new folder round-trip/legacy-default cases) via `xcodebuild test` — all pass.
- [ ] T029 [FOUND] Manual end-to-end pass with `macos-sidebar` enabled. Partially verified only: the built app launches cleanly with `macos-sidebar = true` and stays up with no crash (smoke-tested via a disposable process, config-scoped to `/tmp`, cleanly terminated afterward). The interactive checks — drag tab-onto-tab and tab-onto-folder, inline rename, collapse/expand, delete-a-populated-folder, quit/relaunch persistence, and sibling-window consistency — require GUI interaction and screen capture, neither available in this environment (no Screen Recording permission, no input-injection tooling), and were **not** exercised. This step needs a hands-on pass by the user.

## Phase 8: Rework (Clarifications 2026-11-23)

- [X] T030 Drop pane rows from `TerminalSidebarModel` (`Row.isSplit` instead); folders always carry member rows as `children`
- [X] T031 Coalesce `refresh()` onto the next main-queue turn for `objectWillChange`-driven updates (fixes stale reads of `folderID` etc. from `willSet`)
- [X] T032 Pure `Layout` / `resolveDrop` / `foldersToAutoDelete` in `TerminalSidebarModel` plus unit tests; `TerminalSidebarFolderStore.move` plus a test
- [X] T033 `moveTab(_:into:at:)`, `moveFolder`, `groupTabs` returning the new id, and tab-group order sync (`applyTabOrder`)
- [X] T034 Auto-delete folders that go from >0 to 0 members (deferred re-check; skipped while the app is terminating)
- [X] T035 `TerminalSidebarFolderStore` marks restorable state dirty on every registry change (rename/collapse/create/reorder previously weren't saved on their own)
- [X] T036 New `TerminalSidebarOutlineView` (`NSOutlineView`): drag/drop, inline rename, context menu (Rename, Color, Move to Folder, Remove from Folder, Close / Rename, Delete Folder), Return/Space/Esc
- [X] T037 Remove `TerminalSidebarRow.swift` and the unused `TerminalController: Transferable` conformance
- [X] T038 New tabs inherit the parent's folder (`TerminalController.newTab`)
- [X] T039 Build plus `macos/build.nu --action test` plus `swiftlint lint --strict --fix`: build succeeded, 0 lint violations, all tests pass (including the new drop-rule, layout, auto-delete and folder-move tests)
- [ ] T040 Manual pass (see plan's Verification list)

## Dependencies & Execution Order

- **Phase 1 (Foundational)** blocks every user story — `FolderRecord`/`TerminalSidebarFolderStore`/`folderID`/`Transferable` must exist before any row can be grouped, renamed, deleted, or persisted.
- **User Story 1 (Phase 2)** is the MVP and has no dependency on US2–US4; it is the earliest point at which the feature is demoable.
- **User Story 2 (Phase 3)** depends only on Phase 1 + folder rows existing (Phase 2's `groupRows`/folder-row plumbing) — rename/collapse act on a folder that Phase 2 already renders.
- **User Story 3 (Phase 4)** depends only on Phase 1 + Phase 2 — deletion acts on folders/membership Phase 2 established; independent of Phase 3.
- **User Story 4 (Phase 5)** depends on Phase 1–4 all being feature-complete, since it persists exactly the state they produce; it is the last story to close out.
- **Documentation (Phase 6)** can be written once the corresponding implementation phase is stable — in practice, written last since it summarizes the whole feature.
- **Verification (Phase 7)** always last.

## Parallel Example

Within Phase 1, T002 (folder-store unit tests) and T004 (`BaseTerminalController.id`) touch disjoint files and have no dependency on each other — both can run in parallel once T001 lands. Within Phase 5, T019 and T020 are two independent `@Test` functions in the same file and were written together as a pair, per this codebase's existing round-trip/legacy-defaults test-pairing convention (see [001-terminal-sidebar/tasks.md](../001-terminal-sidebar/tasks.md)'s equivalent sidebar-width pairing).

## Implementation Strategy

Delivered in priority order exactly as scoped: Foundational → US1 (MVP, drag-and-drop grouping) → US2 (naming/collapsing) → US3 (safe deletion) → US4 (persistence) → docs → verification. Each user-story phase was independently demoable and testable before starting the next, per this feature's spec-kit convention. Verification (Phase 7) is complete for lint/build/automated tests; only the interactive manual pass (T029) remains, and requires the user's own hands-on check.
