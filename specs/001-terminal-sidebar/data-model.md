# Phase 1 Data Model: Terminal Sidebar

This feature adds a presentation layer over existing per-tab/per-pane state. Per [research.md](./research.md), almost every entity from the spec's Key Entities maps onto a type that already exists in the codebase. This document records that mapping plus the small amount of genuinely new state.

## Entity mapping (spec → existing code)

| Spec entity (spec.md) | Existing type it maps to | New state required? |
|---|---|---|
| Terminal Tab | `TerminalController` (a `BaseTerminalController` subclass; one per `NSWindow`/tab) | None |
| Pane (Split) | `Ghostty.SurfaceView` (a leaf in `SplitTree<Ghostty.SurfaceView>`) | None |
| Color/Label Assignment — color | `TerminalWindow.tabColor: TerminalTabColor` | None |
| Color/Label Assignment — label | `BaseTerminalController.titleOverride: String?` (same field used for the row's title) | None |
| Sidebar (width, collapsed state) | *(new)* | Yes — two new optional fields on the existing restoration state |

## Reused existing state (no changes to shape)

### `TerminalController` / `BaseTerminalController` (per tab)

Relevant existing members the sidebar reads, unchanged:

- `surfaceTree: SplitTree<Ghostty.SurfaceView>` — the tab's panes (`@Published`).
- `focusedSurface: Ghostty.SurfaceView?` — which pane has focus.
- `bell: Bool` (`@Published`) — true if any pane in this tab has an active bell/attention signal; drives the tab row's attention indicator.
- `titleOverride: String?` — the user's custom title (rename); wins over the live title when set and non-empty.
- `window` → cast to `TerminalWindow` for `tabColor`.

### `Ghostty.SurfaceView` (per pane)

- `title: String` (`@Published`) — the live shell/process-reported title.
- `bell: Bool` (`@Published`) — this specific pane's attention signal; drives a nested pane row's indicator.

### `TerminalTabColor` (existing enum, unchanged)

```text
none, blue, purple, pink, red, orange, yellow, green, teal, graphite
```

Already `CaseIterable & Codable`; already has a `localizedName` and `displayColor: NSColor?` for rendering a swatch, and an existing palette-picker SwiftUI view (`TabColorMenuView`) the sidebar reuses for the color-assignment control.

### `SplitTree<Ghostty.SurfaceView>` (existing, unchanged)

Already `Sequence`-conforming over its leaf views; the sidebar iterates it to produce nested pane rows exactly as `TerminalCommandPalette.jumpOptions` already does.

## New state

### Sidebar width / collapsed flag (persisted)

Added to the existing `TerminalRestorableState.InternalState` (see `TerminalRestorableState+InteralState.swift`), as a new versioned block alongside the "Version 7 (1.3.0)" fields (`tabColor`, `titleOverride`):

| Field | Type | Notes |
|---|---|---|
| `sidebarWidth` | `Double?` | Last user-chosen sidebar width in points; `nil` = use the default width. |
| `sidebarCollapsed` | `Bool?` | Whether the sidebar was collapsed; `nil` = expanded (default). |

Validation / lifecycle:

- Both fields are optional so that restoring state saved before this feature existed (no fields present) degrades cleanly to "expanded, default width."
- `sidebarWidth` is clamped to the sidebar's configured minimum/maximum width when applied (matching FR-017's "reasonable minimum and maximum").
- These fields follow the exact persistence lifecycle already used for `tabColor`/`titleOverride`: written on window-state save, read on window restoration, scoped per-window (matching FR-023's "each window's own sidebar").

### Sidebar row (transient view projection — not persisted)

A `TerminalSidebarModel` (new, one instance per `TerminalController`) exposes a computed, non-persisted row list for its window's `NavigationSplitView` sidebar. This is a pure projection over the existing state above — it stores no independent source of truth:

| Field | Derived from |
|---|---|
| `id` | The underlying `TerminalController`'s (tab row) or `Ghostty.SurfaceView`'s (pane row) stable identity |
| `title` | `titleOverride` (if set/non-empty) else live title else "Untitled" — existing precedence logic |
| `color` | `TerminalWindow.tabColor` (tab rows only; not shown for nested pane rows, matching the spec's assumption that color/label apply at the tab level only) |
| `isAttentionNeeded` | `BaseTerminalController.bell` (tab row) / `Ghostty.SurfaceView.bell` (pane row) |
| `isFocused` | Whether this row's tab is the frontmost tab in its `tabGroup`, and/or this pane is `focusedSurface` |
| `children` | For a tab row only: one entry per pane in `surfaceTree` when `surfaceTree.isSplit`, else empty |

### Config key (new, one boolean)

See [contracts/config-schema.md](./contracts/config-schema.md) for the full contract. Summary: `macos-sidebar: bool = false`, read the same way every other `macos-*` boolean key is already read in `Ghostty.Config.swift`.

## State transitions

```mermaid
stateDiagram-v2
    [*] --> Unassigned: New tab created (existing behavior)
    Unassigned --> Colored: User picks a color from the existing palette
    Colored --> Unassigned: User picks "none"
    Unassigned --> Titled: User renames (sets titleOverride)
    Titled --> Unassigned: User clears the custom title
    Titled --> Titled: Live shell title changes (ignored while titleOverride is set)

    state "Sidebar" as SB {
        Expanded --> Collapsed: User collapses
        Collapsed --> Expanded: User expands
        Expanded --> Expanded: User resizes (sidebarWidth updates)
    }
```

No new lifecycle is introduced beyond what `tabColor`/`titleOverride` already have; the sidebar-specific states (expanded/collapsed/width) are new but simple, with no cross-entity coupling.
