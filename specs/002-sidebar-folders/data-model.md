# Data Model: Sidebar Folders

**Input**: [spec.md](./spec.md) Key Entities, [research.md](./research.md)

Unlike [001-terminal-sidebar/data-model.md](../001-terminal-sidebar/data-model.md), which introduces no new persisted state at all, this feature adds exactly one new stored type (`FolderRecord`) and one new stored field on an existing type (`TerminalController.folderID`) — see [research.md](./research.md) Decision 1 for why an empty folder makes this unavoidable. Everything else in this document is either reused unchanged from 001 or derived, not stored.

## Entity mapping

| Spec entity (spec.md Key Entities) | Concrete type | Storage |
|---|---|---|
| Folder | `FolderRecord { id: UUID, title: String, isCollapsed: Bool }` | New. Stored in-memory in `TerminalSidebarFolderStore.records`; persisted via `TerminalRestorableState.InternalState.folderRecords`. |
| Folder Registry | `TerminalSidebarFolderStore` (one canonical instance per tab group, per [research.md](./research.md) Decision 2) | New. `[FolderRecord]`, one array per tab group; every window in the group observes the same canonical array. |
| Terminal Tab, extended | `TerminalController.folderID: UUID?` | New field on an existing type. `nil` = ungrouped (default, and the only possible state before this feature). |
| Terminal Tab (base) | `TerminalController` / `BaseTerminalController` (from 001) | Reused unchanged, plus the new `folderID` field and (for drag-and-drop) a new stable `id: UUID` on `BaseTerminalController`. |
| Sidebar row | `TerminalSidebarModel.Row` (from 001) | Reused, extended: new `Kind.folder(id: UUID)` case alongside 001's `.tab`/`.pane`; new `memberCount`/`isFolderCollapsed`/`isFolder` fields, mirroring 001's existing `isTab`/`parentTitle`. |

## Reused state (from 001-terminal-sidebar, unchanged)

- `TerminalController.sidebarWidth: Double?`, `sidebarCollapsed: Bool?` — untouched by this feature.
- `TerminalSidebarModel.Row.Kind.tab`/`.pane`, and the pane-nesting-under-a-tab behavior (`children`) — untouched; a tab's pane children render beneath it exactly as before, regardless of folder membership (FR-011).
- The `List(rows, children: \.children, selection:)` rendering mechanism in `TerminalSidebarView` — reused as-is; folder→tab nesting is handled by the same `children` mechanism that already handles tab→pane nesting, requiring no second rendering path.
- `TabGroupCloseCoordinator`'s delegate-to-first-window idiom — reused as a structural pattern (not code) by `TerminalSidebarFolderStore`, per [research.md](./research.md) Decision 2.
- `TerminalRestorableState.InternalState`'s Version 7 `sidebarWidth`/`sidebarCollapsed` fields and its comment-delimited, non-version-bumped append convention — reused as the direct precedent for this feature's Version 9 fields.

## New state

### `FolderRecord`

```swift
struct FolderRecord: Codable, Identifiable, Equatable {
    let id: UUID
    var title: String
    var isCollapsed: Bool
}
```

- `id` is stable for the folder's lifetime; generated on `createFolder()`.
- `title` defaults to `"Untitled Folder"` (FR-002) and is otherwise user-set via inline rename (FR-005); an empty/whitespace-only rename is rejected and the prior title is kept.
- `isCollapsed` defaults to `false` on creation; toggled by `toggleFolderCollapsed` (FR-006). Collapsing/expanding never touches any member tab's open/focus state.
- No member list — see [research.md](./research.md) Decision 1. Membership is always derived at read time via `TerminalSidebarModel.partition`.

### `TerminalController.folderID: UUID?`

- `nil` (ungrouped) is the default and the only possible value for every tab before this feature existed, and for any tab restored from pre-feature saved state (FR-013).
- Set via `TerminalSidebarModel.moveTab(_:into:)`, called from both the explicit drag-onto-folder path (FR-003) and the drag-tab-onto-tab auto-create path (FR-002, which calls `createFolder()` then `moveTab` twice).
- Cleared (set back to `nil`) for every former member when their folder is deleted (FR-008) — deletion always ungroups, never closes.
- `didSet` triggers `window?.invalidateRestorableState()`, matching the existing `sidebarWidth`/`sidebarCollapsed` pattern.
- A `folderID` pointing at a `FolderRecord` that no longer exists in the current registry (e.g. deleted by a sibling window a moment ago) is treated as ungrouped by `TerminalSidebarModel.partition`, not as an error and not dropped from the sidebar (spec.md Edge Cases).

### `TerminalSidebarModel.Row` extensions

- `Kind.folder(id: UUID)` — a new top-level row kind, rendered above every `.tab` row (FR-009), in the registry's creation order.
- `memberCount: Int` — folder rows only; drives the empty-folder "drag a tab here" caption (FR-007) when `0` and the folder is expanded.
- `isFolderCollapsed: Bool`, `isFolder: Bool` — mirror 001's existing `isTab`/`parentTitle` computed-property style.
- `children` — for a folder row, holds its member tab rows (as full subtrees, panes and all) when expanded, `nil` when collapsed; for a tab row, holds its pane rows exactly as in 001, unaffected by folder membership.

### `TerminalRestorableState.InternalState` (Version 9)

```swift
// MARK: - Version 9
/// This tab's folder, if any. `nil` means ungrouped (including all state saved before this
/// feature existed).
let folderID: UUID?
/// A full snapshot of this tab group's folder registry, redundantly copied per window like
/// every other field here. `nil` = saved before this feature existed; `[]` = feature existed,
/// zero folders.
let folderRecords: [FolderRecord]?
```

- Both fields are `Optional`, decoding to `nil` for any state saved before this feature existed — no `version`/`minimumVersion` bump required (see [research.md](./research.md) Decision 5).
- `init(from controller:)` populates `folderID: controller.folderID` and `folderRecords: controller.folderStore.records`.
- At restore, each window seeds its own `folderStore` from its saved `folderRecords` via `seed(with:)`; any transient cross-window disagreement self-heals via the existing tab-group KVO/broadcast mechanism once all sibling windows have reattached.
- `UndoState` (used by Undo Close Tab) gains a matching `folderID: UUID?`, following the same pattern already used there for `tabColor`. Accepted gap (spec.md Edge Cases): undoing the close of a tab group's very last tab cannot restore that group's folder registry, since the registry lived on the now-gone `NSWindowTabGroup`; the tab reopens ungrouped in that one narrow case.

## Folder lifecycle

```mermaid
stateDiagram-v2
    [*] --> Nonexistent

    Nonexistent --> Empty: "+ New Folder" (FR-001)
    Nonexistent --> HasMembers: drag tab onto tab (FR-002, auto-creates "Untitled Folder")

    Empty --> HasMembers: drag a tab onto this folder (FR-003)
    HasMembers --> HasMembers: drag another tab in/out (FR-003/FR-004)
    HasMembers --> Empty: drag out the last member (does NOT auto-delete — spec.md Edge Cases)

    Empty --> Nonexistent: delete folder (FR-008, no members to ungroup)
    HasMembers --> Nonexistent: delete folder (FR-008, ungroups every member)

    state Empty {
        [*] --> ExpandedEmpty
        ExpandedEmpty --> CollapsedEmpty: collapse (FR-006)
        CollapsedEmpty --> ExpandedEmpty: expand (FR-006)
    }

    state HasMembers {
        [*] --> ExpandedWithMembers
        ExpandedWithMembers --> CollapsedWithMembers: collapse (FR-006, members hidden not closed)
        CollapsedWithMembers --> ExpandedWithMembers: expand (FR-006)
    }

    note right of Nonexistent
        Rename (FR-005) can occur in either
        Empty or HasMembers, any collapse state;
        omitted from transitions above since it
        never changes membership or collapse state.
    end note
```
