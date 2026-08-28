# Research: Sidebar Folders

**Input**: [plan.md](./plan.md) Technical Context

This document records the design decisions made while implementing this feature, in the same numbered Decision/Rationale/Alternatives-considered format as [001-terminal-sidebar/research.md](../001-terminal-sidebar/research.md).

## Decision 1: One new stored registry (`[FolderRecord]`), membership stays derived

**Decision**: Introduce exactly one new piece of real, stored state — `FolderRecord { id, title, isCollapsed }` — as a per-tab-group registry. A folder's *membership*, by contrast, is not stored on the folder at all; it stays derived, the same way 001 derives every row from existing controller state: a tab belongs to a folder when `TerminalController.folderID == FolderRecord.id`.

**Rationale**: 001's data-model.md opens by stating the sidebar "introduces no new persisted state; it is a pure projection over existing tab/pane state." This feature cannot fully preserve that property, because an empty, explicitly-created folder (User Story 1, Acceptance Scenario 2 — "+ New Folder" with nothing dragged in yet) has, by construction, no tab pointing at it. There is nothing to derive it from. Some independent record of "this folder exists" is unavoidable. Keeping membership itself derived (rather than also storing a `[UUID]` member list on `FolderRecord`) preserves as much of 001's original property as possible: the registry only ever needs to change on create/rename/collapse/delete, never on every tab move, and there is no way for a folder's member list and a tab's `folderID` to drift out of sync with each other, because only one of them is a source of truth.

**Alternatives considered**:
- *Fully derived, zero new state* (folder existence inferred purely from tabs sharing some key, e.g. a shared color): rejected outright — cannot represent an empty folder, which the spec requires as a first-class capability (FR-001, FR-007), not an edge case.
- *`FolderRecord` stores an explicit `[UUID]` member list, tabs don't store `folderID`*: rejected — creates two sources of truth that must be kept in sync on every drag, move, tab close, and Undo Close Tab; the derived-membership approach makes "tab closes → automatically no longer a member of anything" free, whereas a stored list would require actively pruning closed tabs' ids out of every folder's list.

## Decision 2: `TerminalSidebarFolderStore` mirrors `TabGroupCloseCoordinator`'s delegate-to-first-window pattern

**Decision**: `TerminalSidebarFolderStore` is a new `ObservableObject`, one lazily-created instance per `TerminalController` (mirroring `sidebarModel`'s existing lazy-per-controller pattern), but every read/write redirects through a `canonical` computed property that resolves to the first window's store in the tab group — the exact same idiom `TabGroupCloseCoordinator.windowShouldClose`'s `firstController` redirect already uses in this codebase.

**Rationale**: FR-010 requires a folder registry to be scoped to, and consistent across, an entire tab group (every window that is a tab of the same window), not per-individual-window. `TabGroupCloseCoordinator` already solved exactly this "one logical thing, many window-local instances, redirect to a canonical one" problem for tab-group-close confirmation. Reusing its idiom means this feature introduces zero new architectural patterns to the codebase — only a new instance of an existing one, which was one of this plan's explicit constitution gates (see [plan.md](./plan.md) Constitution Check).

**Alternatives considered**:
- *A registry owned by a new, separate per-tab-group singleton object (not per-window at all)*: rejected — there is no existing per-tab-group (as opposed to per-window) object in the codebase to own it; introducing one would be a genuinely new architectural concept, whereas the delegate-to-first-window idiom already exists and is proven.
- *Store the registry on `NSWindowTabGroup` itself via associated objects*: rejected — `NSWindowTabGroup` is an AppKit type with no supported extension point for arbitrary app state, and would fight the existing `Controller`-protocol-based delegation pattern rather than reuse it.

## Decision 3: `TerminalSidebarModel.groupRows` extracted as a pure function of `(folders, tabs)`

**Decision**: `TerminalSidebarModel`'s existing `refresh()` (which today computes `rows = siblingControllers().map(Self.row(for:))`) is restructured so the folder-grouping logic itself lives in a standalone pure function, `partition(folderIDs:tabFolderIDs:) -> (byFolder: [UUID: [Int]], ungrouped: [Int])`, operating on bare indices/UUIDs rather than `Row`/`TerminalController`. `refresh()` calls this pure function and then assembles the final `[Row]` tree around its result.

**Rationale**: 001's own research.md and `TerminalSidebarModelTests.swift`'s doc comment establish this codebase's convention: extract the one piece of real logic in a view-model into a pure, side-effect-free function operating on primitives, and unit-test that directly, rather than trying to construct a live `TerminalController`/`NSWindow` in a test (which no existing test in this codebase does). Folder partitioning — deciding which tab indices belong to which folder, and treating a tab's `folderID` pointing at a folder that no longer exists (deleted moments ago by a sibling window, see spec.md Edge Cases) as ungrouped rather than dropping the tab — is exactly that one piece of real logic here.

**Alternatives considered**:
- *Inline the grouping logic directly in `refresh()`/`groupRows`, test only at the row-derivation level*: rejected — matches 001's own explicit precedent of extracting pure logic for testability (`resolveTabTitle`/`resolvePaneTitle`), and orphaned-folder-id handling is exactly the kind of subtle case worth a dedicated, fast unit test rather than only exercising it via a full row-tree assertion.

## Decision 4: SwiftUI `.draggable`/`.dropDestination` over `NSDraggingSession`/`DropDelegate`

**Decision**: Tab-onto-tab (auto-create) and tab-onto-folder drag-and-drop use SwiftUI's `Transferable`-based `.draggable(_:)` / `.dropDestination(for:action:isTargeted:)` modifiers, applied directly to sidebar rows.

**Rationale**: The codebase's one existing drag-and-drop precedent, `TerminalSplitTreeView.swift`'s split-pane drop zones (`SurfaceDragSource.swift`), uses the older `NSDraggingSession`/`DropDelegate` pattern with explicit quadrant/zone geometry math, because it needs to determine *where within a pane* a drop landed (left/right/top/bottom edge, for split orientation). A sidebar row merge target has no such sub-region geometry — a drop anywhere on a row means "merge with this row" — so the simpler, declarative `Transferable` API is a better fit and involves substantially less code than adapting the zone-math pattern to a case that doesn't need zones. This did require confirming `.draggable`/`.dropDestination` composes with the `List`'s existing tap-to-select gesture on the same row, which had no precedent in this codebase; that composition was verified directly during implementation with no fallback needed.

**Alternatives considered**:
- *`NSDraggingSession`/`DropDelegate`, matching `TerminalSplitTreeView.swift`*: rejected as the primary approach — its zone/quadrant math is unneeded overhead for a plain list-row merge target — but was the identified fallback had `.draggable`/`.dropDestination` failed to compose with row selection; that fallback was never needed.

## Decision 5: `folderID`/`folderRecords` as Version 9, following 001's non-version-bumping append pattern

**Decision**: Two new optional fields — `folderID: UUID?` (per tab) and `folderRecords: [FolderRecord]?` (a full per-window snapshot of the tab group's registry) — are appended to `TerminalRestorableState.InternalState` under a `// MARK: - Version 9` comment, exactly following the existing Version 7 (`sidebarWidth`/`sidebarCollapsed`) precedent: no `version`/`minimumVersion` constant change, because `Codable` already decodes a missing key to `nil` for an `Optional` property.

**Rationale**: This is the same pattern 001 itself established one version prior, and reusing it verbatim means restoring state saved before this feature existed requires no migration code, no version-gating branch, and no special-casing at all (FR-013) — it falls out of `Codable`'s default behavior for optional properties. `folderRecords` is redundantly duplicated per window in the saved snapshot (every window in a tab group saves the same registry), mirroring how other tab-group-wide values are already saved per-window today; at restore, `startObservingTabGroup()`'s existing KVO/broadcast mechanism (Decision 2) reconciles any transient disagreement between sibling windows' snapshots once they've all reattached to the shared `NSWindowTabGroup`, so no separate reconciliation code path was needed for restore specifically.

**Alternatives considered**:
- *Bump `version`/`minimumVersion` and write an explicit migration branch*: rejected — unnecessary given `Codable`'s default missing-key-to-nil behavior for `Optional`, and inconsistent with how 001 itself added `sidebarWidth`/`sidebarCollapsed` one version prior.
- *Save the folder registry once per tab group instead of redundantly per window*: rejected — `TerminalRestorableState.InternalState` has no existing concept of "shared, once-per-tab-group" storage distinct from "per-window"; every other tab-group-wide value already saved today (e.g. via the sidebar's own prior fields) uses the same redundant-per-window approach, and introducing a new storage shape for this one field alone would be inconsistent with the rest of the file.
