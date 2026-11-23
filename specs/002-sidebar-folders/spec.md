# Feature Specification: Sidebar Folders

**Feature Branch**: `002-sidebar-folders`

**Created**: 2026-08-27

**Status**: Draft

**Input**: User description: "Add manual folders to the terminal sidebar (see `001-terminal-sidebar`). A folder is created either by dragging one tab onto another (auto-creates an 'Untitled Folder') or explicitly via a '+ New Folder' button, so an empty folder can exist before anything is dragged into it. Folders expand/collapse, are renamed inline reusing the sidebar's existing rename UX, scope to a single OS window's tab group (not cross-window), are one level deep (no nested folders — tabs still show pane children beneath them as before), and must survive app restart."

## Clarifications

### Session 2026-08-27

- Q: Should folders be shared across every open window, or scoped to one window's tab group? → A: Scoped to a single OS window's tab group only — no cross-window folders.
- Q: Can a folder contain another folder? → A: No — one level deep only; tabs keep showing their existing pane children beneath them, unchanged.
- Q: Should the reported color-swatch left-alignment issue be fixed as part of this feature? → A: No — dropped from scope. `TerminalSidebarRowView`'s swatch slot is already gated by a stable, fixed-width layout for tab rows, and no bug matching the report was found by inspection; revisit later with a screenshot if it recurs.

### Session 2026-11-23 (rework after hands-on use)

Hands-on use showed the v1 build didn't behave like a folder tree: split ("side-by-side") tabs rendered as expandable rows and looked like the only working "folders", and click-hold-drag in the SwiftUI `List` was unreliable. Decisions:

- Q: How should split panes appear? → A: Not at all as rows. One row per tab; a split tab shows a small split icon. Only real folders have a disclosure arrow. (Supersedes the "tabs still show pane children beneath them" wording in FR-011 and the Assumptions.)
- Q: Nesting? → A: Still one level only.
- Q: Clicking a folder? → A: Expands/collapses in place. Clicking a terminal switches to it.
- Q: Name of a folder created by dropping one terminal onto another? → A: "Untitled Folder", with inline rename opened immediately (name selected; Esc keeps the default). "+ New Folder" also opens rename immediately.
- Q: Which drags must work? → A: Reorder terminals (at the root and inside a folder), drag a terminal out of a folder to the root or into another folder, and reorder folders. A folder can't be dropped into a folder. Drags never leave the sidebar (no new window, no split).
- Q: Where does a new tab (Cmd+T) go? → A: ~~Into the parent tab's folder.~~ **Revised after hands-on testing:** always ungrouped (top level). Tabs enter a folder only when the user drags them there.
- Q: What happens to a folder whose last terminal is closed or dragged out? → A: It's deleted automatically. A folder that has never had members (made with "+ New Folder") stays until deleted. (Supersedes the first Edge Case below.)
- Q: Implementation surface? → A: The sidebar list is an AppKit `NSOutlineView` (source-list style) instead of SwiftUI `List`, for native drag, drop lines and retargeting. Tab-group window order is kept in sync with sidebar order so Cmd+1…9 follow what's shown.

## User Scenarios & Testing *(mandatory)*

### User Story 1 - Create a folder and drag tabs into it (Priority: P1)

A user with several tabs open in one window wants to visually group related tabs (e.g. "deploy", "logs" for one project) more deeply than a color/label allows, by collecting them under a named, collapsible folder in the sidebar.

**Why this priority**: This is the core of the feature — without the ability to create a folder and put tabs in it, there is no folders feature. Every other capability (rename, collapse, delete, persistence) builds on a folder and its membership existing.

**Independent Test**: With the sidebar visible, drag one ungrouped tab onto another ungrouped tab; confirm an "Untitled Folder" is created containing both tabs. Separately, click "+ New Folder"; confirm an empty folder appears immediately. Drag a third, previously-ungrouped tab onto that empty folder; confirm it becomes a member.

**Acceptance Scenarios**:

1. **Given** two ungrouped tab rows, **When** the user drags one onto the other, **Then** a new folder titled "Untitled Folder" appears containing both tabs, and neither tab is closed or loses any state.
2. **Given** the sidebar is visible, **When** the user clicks "+ New Folder", **Then** a new, empty folder row appears immediately, without requiring any tab to be dragged first.
3. **Given** an existing folder (empty or not) and an ungrouped tab, **When** the user drags that tab onto the folder's row, **Then** the tab becomes a member of that folder and is removed from wherever it was listed before (the top-level ungrouped list).
4. **Given** a tab that already belongs to a folder, **When** the user drags it onto a different folder, **Then** it moves to the new folder and is no longer a member of the old one.

---

### User Story 2 - Rename and collapse/expand a folder (Priority: P2)

A user wants to give a folder a meaningful name instead of the default "Untitled Folder", and wants to collapse folders they aren't actively using to reduce sidebar clutter.

**Why this priority**: Naming and collapsing are what make folders useful as an organizing tool rather than just a grouping mechanic; both build directly on a folder already existing from User Story 1.

**Independent Test**: Rename a folder inline and confirm the new title displays immediately. Separately, collapse a folder with members and confirm its member rows are hidden; expand it again and confirm they reappear.

**Acceptance Scenarios**:

1. **Given** a folder showing its default or current title, **When** the user renames it inline (the same rename interaction already used for tabs), **Then** the folder displays the new title immediately and that title persists.
2. **Given** a folder with one or more member tabs, **When** the user collapses it, **Then** its member rows are hidden from the sidebar (the tabs themselves remain open and unaffected) and an indicator shows the folder is collapsed.
3. **Given** a collapsed folder, **When** the user expands it, **Then** its member rows reappear exactly as before it was collapsed.
4. **Given** an empty folder that is expanded, **When** the sidebar is shown, **Then** the folder displays a lightweight indication that it currently has no members (e.g. an inline prompt), distinct from a folder that has members.

---

### User Story 3 - Delete a folder without closing its tabs (Priority: P3)

A user no longer wants a grouping to exist, but still wants every tab that was in it to remain open, just ungrouped again.

**Why this priority**: Deleting a folder is a natural lifecycle action once folders exist, but it's a distinct, independently testable capability layered on top of User Story 1's creation/membership behavior.

**Independent Test**: Create a folder with two member tabs, delete the folder, and confirm both tabs are still open and now appear as ungrouped top-level rows, with the folder itself gone.

**Acceptance Scenarios**:

1. **Given** a folder with member tabs, **When** the user deletes the folder, **Then** the folder row disappears, every former member tab remains open and becomes an ungrouped top-level row, and no terminal process is closed.
2. **Given** an empty folder, **When** the user deletes it, **Then** the folder row simply disappears with no other effect.

---

### User Story 4 - Folders and their membership survive an app restart (Priority: P4)

A user who has organized their tabs into folders quits and relaunches Ghostty (or the app restores its windows after a crash/update) and expects their folders, folder names, collapsed/expanded state, and which tabs belong to which folder to still be there.

**Why this priority**: Without persistence, folders would be a session-only convenience that resets on every relaunch, which undercuts their value as an organizing tool. This depends on folders and membership already working (User Stories 1–3) but is independently verifiable.

**Independent Test**: Create a folder, rename it, put two tabs in it, collapse a different folder, quit Ghostty, relaunch, and confirm every folder, its title, its collapsed state, and its exact membership are unchanged.

**Acceptance Scenarios**:

1. **Given** one or more folders exist with specific titles, collapsed states, and tab memberships, **When** the app is quit and relaunched (restoring the same window), **Then** every folder reappears with the same title, the same collapsed/expanded state, and the same member tabs.
2. **Given** state saved by a version of Ghostty before this feature existed, **When** that state is restored after upgrading, **Then** the window restores normally with no folders and every tab ungrouped, with no error or corrupted state.

---

### Edge Cases

- What happens when the last tab is dragged out of a folder (leaving it empty)? The folder itself is not automatically deleted — it remains, empty, until the user explicitly deletes it or drags another tab in.
- What happens when a tab is dragged onto itself, or onto the folder it's already a direct member of? No change occurs.
- What happens when a user tries to drag a folder onto another folder? Not supported — folders are one level deep only (no nested folders); a folder row is not a valid drop source in this feature.
- What happens when a tab that is the only remaining tab in its window's tab group is closed and undone (re-opened) via Undo Close Tab? The tab reopens ungrouped even if it previously belonged to a folder, since the tab group (and the folder registry that lived on it) no longer existed at the moment of undo. This is an accepted, narrow gap — it only affects "close every tab down to the last one in a window, then undo," not ordinary tab closing.
- What happens when two windows share the same tab group (i.e. are tabs of the same window) and the user edits folders from either window? Both windows show the same folders and membership immediately — folders are scoped to the tab group, not to an individual window within it.
- What happens if two sibling windows briefly disagree about folder state right after the app restores several windows at launch? Any transient disagreement self-heals automatically once all sibling windows have finished reattaching to the shared tab group, with no user action required. A brief visual flicker during that window is an accepted cosmetic risk.

## Requirements *(mandatory)*

### Functional Requirements

- **FR-001**: Users MUST be able to create a new, initially empty folder via an explicit, always-available control (e.g. a "+ New Folder" button) in the sidebar.
- **FR-002**: Users MUST be able to create a folder implicitly by dragging one ungrouped tab row onto another ungrouped tab row; System MUST create a new folder titled "Untitled Folder" containing both tabs.
- **FR-003**: Users MUST be able to move an existing tab into an existing folder by dragging that tab's row onto the folder's row.
- **FR-004**: Moving a tab into a folder (by any means in FR-002/FR-003) MUST NOT close, reload, or otherwise disrupt that tab's running terminal process or state.
- **FR-005**: Users MUST be able to rename a folder inline, using the same rename interaction already available for tab rows; System MUST reject an empty/whitespace-only rename and keep the folder's prior title in that case.
- **FR-006**: Users MUST be able to collapse a folder to hide its member rows, and re-expand it to show them again; collapsing/expanding MUST NOT affect the open/focus state of any member tab.
- **FR-007**: A folder MUST render regardless of its member count (zero, one, or many); an expanded, empty folder MUST show a lightweight visual indication that it has no members.
- **FR-008**: Users MUST be able to delete a folder; System MUST ungroup (never close) every member tab as part of deletion, returning each to the top-level ungrouped list.
- **FR-009**: Folders MUST render above every ungrouped tab in the sidebar, in the order the folders were created; ungrouped tabs MUST continue to render in their existing tab order beneath the folders.
- **FR-010**: Folders MUST be scoped to a single OS window's tab group: a folder and its membership MUST be visible identically from every window that is a tab within that same tab group, and MUST NOT be visible from, or affect, any window belonging to a different tab group.
- **FR-011**: The feature MUST support at most one level of folder nesting depth — a folder MUST NOT be able to contain another folder; a tab's existing nested pane rows continue to render beneath that tab row unchanged, regardless of whether the tab belongs to a folder.
- **FR-012**: Folder existence, title, collapsed/expanded state, and tab membership MUST persist across an app restart when that window is restored, consistent with how the sidebar already persists other per-window state (see `001-terminal-sidebar`).
- **FR-013**: Restoring state saved by a version of Ghostty before this feature existed MUST succeed with no error, restoring every tab as ungrouped and with no folders present.
- **FR-014**: This feature is an extension of the existing opt-in `macos-sidebar` setting; it introduces no separate on/off setting of its own, and MUST have no effect when that setting is off.

### Key Entities

- **Folder**: A user-named, user-created grouping of tabs, scoped to one window's tab group. Has a title (defaults to "Untitled Folder"), a collapsed/expanded state, and zero or more member tabs. Holds no list of members itself — membership is derived from which folder each tab currently points at. Rendered in the sidebar as a top-level row, above all ungrouped tabs, in creation order.
- **Folder Registry**: The set of all folders that currently exist for one window's tab group (i.e. all `Folder`s, whether empty or not). One registry per tab group, visible identically from every window in that group.
- **Terminal Tab** (existing entity from `001-terminal-sidebar`, extended): gains an optional folder membership — the single folder (if any) it currently belongs to. A tab with no folder membership is "ungrouped," the default and prior (pre-feature) state for every tab.

## Success Criteria *(mandatory)*

### Measurable Outcomes

- **SC-001**: A user with several tabs across two projects can group them into two named, distinguishable folders in a few drag actions and a rename each, without losing or disrupting any running terminal.
- **SC-002**: A user can create an empty folder and populate it later, in any order, with identical end results either way.
- **SC-003**: A user can collapse folders they aren't using to shorten the visible sidebar list, and every hidden tab remains fully open and reachable by expanding the folder again.
- **SC-004**: Deleting a folder never closes a terminal — every former member is verifiably still open and running immediately after deletion.
- **SC-005**: A user's folder structure (folders, names, collapsed state, membership) is identical before quitting and after relaunching Ghostty, with no manual re-organization needed.
- **SC-006**: A user upgrading from a version of Ghostty without this feature sees their existing tabs restore normally, fully ungrouped, with no crash or corrupted sidebar state.

## Assumptions

- Folders apply at the tab (top-level row) level only, consistent with how color/label assignment and rename already work in `001-terminal-sidebar`; individual panes are never independently grouped into a folder.
- "One level deep" means a folder can never contain another folder, but a tab inside a folder still shows its own pane children beneath it exactly as an ungrouped tab would.
- A folder's scope is the OS-level tab group (the set of windows that are tabs of the same window), matching the existing scope already used by the sidebar itself (`001-terminal-sidebar` Assumptions) and by `TabGroupCloseCoordinator`'s existing delegate-to-first-window pattern.
- Folder reordering is out of scope for v1 — folders always render in creation order, pinned above ungrouped tabs.
- The color-swatch left-alignment report is explicitly out of scope for this feature (see Clarifications); no reproducing bug was found in the existing tab-row layout by inspection.
