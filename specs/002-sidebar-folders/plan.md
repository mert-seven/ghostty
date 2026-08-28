# Implementation Plan: Sidebar Folders

**Branch**: `002-sidebar-folders` | **Date**: 2026-08-27 | **Spec**: [spec.md](./spec.md)

**Input**: Feature specification from `/specs/002-sidebar-folders/spec.md`

**Note**: This template is filled in by the `/speckit.plan` command; its definition describes the execution workflow.

## Summary

Add manual, user-named folders to the terminal sidebar introduced by [001-terminal-sidebar](../001-terminal-sidebar/spec.md). A folder is created either implicitly (dragging one tab onto another) or explicitly (a "+ New Folder" button), can be renamed/collapsed/deleted, scopes to a single OS window's tab group, is one level deep, and persists across app restart. This moves the sidebar from "no state of its own — a pure projection over existing tab/pane state" (001's data-model.md) to owning exactly one small new piece of real state: a `[FolderRecord]` registry per tab group, plus one new `folderID: UUID?` field per tab recording which folder (if any) it belongs to. Everything else — row rendering, activation, rename UX, persistence mechanism — reuses patterns 001 already established.

## Technical Context

**Language/Version**: Swift (existing macOS app target, `macos/Ghostty.xcodeproj`). No Zig/core changes — unlike 001, this feature adds no new config key; it extends the existing opt-in `macos-sidebar` setting rather than introducing a setting of its own (FR-014).

**Primary Dependencies**: AppKit + SwiftUI (existing UI stack), Combine (`@Published`/`ObservableObject`, matching `TerminalSidebarModel`'s existing pattern), SwiftUI's `Transferable`/`.draggable`/`.dropDestination` drag-and-drop APIs (new to this feature; existing precedent in the codebase for drag-and-drop uses the older `NSDraggingSession`/`DropDelegate` pattern in `TerminalSplitTreeView.swift`, but that pattern's split-pane zone/quadrant math doesn't fit a simple list-row merge target — see [research.md](./research.md) decision #4).

**Storage**: N/A (no database). Extends the existing macOS window-restoration mechanism (`TerminalRestorableState.InternalState`, `Codable` → `NSSecureCoding` via `CodableBridge`) that 001 already used for `sidebarWidth`/`sidebarCollapsed` — the same "Version N" comment-delimited, non-version-bumped append pattern.

**Testing**: Swift Testing (`import Testing`, `@Suite`/`@Test`/`#expect`) via the existing `macos/Tests/` target — the same framework already in use by `TerminalSidebarModelTests.swift` (001 predates this codebase's move to Swift Testing in places, but the sidebar's own test file already uses it).

**Target Platform**: macOS 13.0+ (unchanged from 001).

**Project Type**: Desktop app — extends the existing `macos/Sources/Features/Sidebar/` and `macos/Sources/Features/Terminal/` files 001 created/touched. No new target, package, or project.

**Performance Goals**: Folder create/rename/collapse/delete/drag-drop must feel instantaneous, matching 001's existing bar for row updates; no perceptible regression to tab-switch latency.

**Constraints**: macOS-only, inherited from 001; no new third-party dependencies; must not change behavior when `macos-sidebar` is off (FR-014); folders scope to one tab group only, one level deep (FR-010/FR-011); must not close or disrupt a tab's terminal process on any folder operation (FR-004/FR-008).

**Scale/Scope**: Same interactive scale as 001 — up to a few dozen tabs, now optionally organized into a handful of folders, in one window's tab group.

## Constitution Check

*GATE: Must pass before Phase 0 research. Re-check after Phase 1 design.*

As in 001, `.specify/memory/constitution.md` remains the unfilled template, so this plan continues applying 001's governing gate set (stick with existing tech stack; minimize new parallel data models):

| Gate | Result |
|---|---|
| No new external dependencies or UI frameworks | PASS — uses only existing AppKit, SwiftUI (including its already-available `Transferable` drag-and-drop APIs), Combine |
| No parallel data models where existing per-tab state suffices | PARTIAL PASS — one genuinely new registry (`[FolderRecord]`) is unavoidable (an empty, manually-created folder cannot be derived from anything else); membership itself stays derived (`TerminalController.folderID`), not duplicated as a stored list on the folder |
| Change stays scoped to the macOS app | PASS — isolated to `macos/Sources/Features/{Sidebar,Terminal}/`; no core/Zig changes at all (stricter than 001) |
| Feature is opt-in and non-breaking by default | PASS — FR-014 requires no effect when `macos-sidebar` is off; FR-013 requires clean restore of pre-feature saved state |

The one PARTIAL PASS is justified in [research.md](./research.md) decision #1 and accepted directly by the user during planning (an empty folder is a first-class, explicitly requested capability, which rules out a fully-derived-with-zero-new-state design).

## Project Structure

### Documentation (this feature)

```text
specs/002-sidebar-folders/
├── plan.md              # This file (/speckit.plan command output)
├── research.md          # Phase 0 output (/speckit.plan command)
├── data-model.md         # Phase 1 output (/speckit.plan command)
└── tasks.md              # Phase 2 output (/speckit.tasks command - NOT created by /speckit.plan)
```

No `contracts/` (no config schema changes — see Technical Context) and no `checklists/` for this feature.

### Source Code (repository root)

```text
# Existing files from 001 that this feature extends
macos/Sources/Features/Terminal/
├── TerminalController.swift                       # gains folderID, folderStore, Controller conformance
├── BaseTerminalController.swift                    # gains a stable `id: UUID` for Transferable
├── TerminalRestorable.swift                        # gains folderID/folderRecords restore wiring
└── TerminalRestorableState+InteralState.swift       # gains Version 9 fields (folderID, folderRecords)

macos/Sources/Features/Sidebar/                      # existing folder from 001
├── TerminalSidebarModel.swift                       # Row.Kind.folder, groupRows/partition, folder actions
├── TerminalSidebarView.swift                        # "+ New Folder" footer button
└── TerminalSidebarRow.swift                          # folder leading content, rename gating, drag/drop

# New files this feature adds
macos/Sources/Features/Sidebar/
└── TerminalSidebarFolderStore.swift                  # NEW — the per-tab-group [FolderRecord] registry

macos/Sources/Features/Terminal/
└── TerminalController+Transferable.swift              # NEW — Transferable conformance for drag-and-drop

macos/Tests/Sidebar/
├── TerminalSidebarModelTests.swift                    # existing from 001; gains folder-partitioning tests
└── TerminalSidebarFolderStoreTests.swift               # NEW — unit tests for the folder registry

macos/Tests/Terminal/
└── TerminalRestorableTests.swift                       # existing from 001; gains Version 9 round-trip/legacy tests
```

**Structure Decision**: Purely additive within the same `macos/Sources/Features/{Sidebar,Terminal}/` folders 001 already established — no new feature folder, target, or Zig config key. `TerminalSidebarFolderStore.swift` is modeled directly on the existing `TabGroupCloseCoordinator.swift` delegate-to-first-window idiom (see [research.md](./research.md) decision #2), so it introduces no new architectural pattern to the codebase, only a new instance of one that already exists.

## Post-Design Constitution Check

*Re-checked after Phase 1 design (data-model.md).*

[data-model.md](./data-model.md) confirms the only genuinely new persisted state is `FolderRecord` (id/title/isCollapsed) and `TerminalController.folderID` — both small, both following 001's existing versioned-restoration pattern exactly. No new violations beyond the single PARTIAL PASS already accepted above. All other gates remain PASS.

## Complexity Tracking

> **Fill ONLY if Constitution Check has violations that must be justified**

| Violation | Why Needed | Simpler Alternative Rejected Because |
|---|---|---|
| One new stored registry (`[FolderRecord]`) instead of a fully tab-derived model | An empty, manually-created folder (User Story 1, Acceptance Scenario 2) has no tab pointing at it yet, so it cannot be derived from tab state alone — there must be somewhere to record "this folder exists" independent of membership | A fully-derived model (a folder only exists implicitly, inferred from tabs sharing some grouping key) was considered and rejected because it cannot represent an empty folder, which the spec explicitly requires as a first-class capability, not an edge case |
