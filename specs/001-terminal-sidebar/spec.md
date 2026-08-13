# Feature Specification: Terminal Sidebar

**Feature Branch**: `001-terminal-sidebar`

**Created**: 2026-08-10

**Status**: Draft

**Input**: User description: "Terminal sidebar for Ghostty (macOS) — Add a left sidebar to Ghostty (like VS Code's file tree) that lists open terminal tabs, replacing the native tab bar at the top. One row per open terminal tab, showing its title (defaults to the live shell/pty title, editable — rename persists and wins over the live title). Each row can be assigned a color/tag for visual grouping (personal, work, etc.). If a tab is split into multiple panes, show the panes as nested rows under that tab. Clicking a row switches to that terminal; clicking a nested row focuses that specific pane. An unfocused row shows a small indicator when its terminal needs attention (e.g. a command finished or is waiting on input). Sidebar is resizable and collapsible. Hide the native macOS tab bar since the sidebar replaces it. macOS only, reusing existing per-tab state where possible rather than building new data models."

## Clarifications

### Session 2026-08-10

- Q: Should the sidebar support drag-and-drop to reorder tabs and/or drag a row out to open a new window? → A: No drag-and-drop in v1 — rows are click-only; reordering and moving tabs to a new window stay available through Ghostty's existing non-drag commands.
- Q: How should a user pick a tab's color for visual grouping? → A: Fixed preset palette only — a small curated set of colors, the same options for every tab; no free-form/custom color picker.
- Q: Should sidebar rows be fully navigable via keyboard/VoiceOver, not just mouse clicks? → A: Full keyboard + VoiceOver parity — arrow keys move between rows, Return/Space activates the focused row, and every row has a proper accessibility label.

## User Scenarios & Testing *(mandatory)*

### User Story 1 - Browse and switch tabs from the sidebar (Priority: P1)

A Ghostty user with several terminal tabs open in one window wants a persistent, readable list of those tabs on the left side of the window, instead of a horizontal strip of tabs across the top. They glance at the sidebar to see every open tab's title at once and click any row to switch to that terminal.

**Why this priority**: This is the core of the feature — without a working list that replaces the native tab bar and lets users switch tabs, there is no sidebar feature at all. Every other capability builds on this list existing.

**Independent Test**: Enable the sidebar, open several terminal tabs in one window, confirm the native tab bar is hidden and a row appears in the sidebar for each open tab, and confirm clicking a non-active row switches the window to that tab.

**Acceptance Scenarios**:

1. **Given** a window with three open terminal tabs and the sidebar enabled, **When** the window is shown, **Then** the native tab bar is hidden and the sidebar lists exactly three rows, one per tab, each showing that tab's current title.
2. **Given** the sidebar lists multiple tab rows, **When** the user clicks a row that is not the currently active tab, **Then** the window switches to that tab and the clicked row is shown as the focused row.
3. **Given** a new tab is opened or an existing tab is closed, **When** the change happens, **Then** the sidebar's row list updates immediately to match the window's open tabs.
4. **Given** keyboard focus is in the sidebar, **When** the user presses arrow keys and then activates a row (e.g. Return/Space), **Then** row focus moves accordingly and the activated row's tab is switched to, the same as if it had been clicked.

---

### User Story 2 - Rename a tab from the sidebar (Priority: P2)

A user wants to give a tab a meaningful name (e.g. "deploy", "logs") instead of relying on the shell-reported title, so they can find it later at a glance.

**Why this priority**: Renaming is a distinct, independently valuable capability that builds directly on the row list from User Story 1, and matches an existing Ghostty capability (tab renaming) that users already rely on.

**Independent Test**: With the sidebar visible, edit a row's title inline, confirm it updates immediately, then trigger a shell action that would normally change the live title (e.g. change directory in a shell that reports its pwd) and confirm the custom title is retained.

**Acceptance Scenarios**:

1. **Given** a tab row showing its live shell-reported title, **When** the user edits the row's title and confirms the change, **Then** the row displays the new custom title.
2. **Given** a tab row with a custom title set, **When** the underlying shell or program reports a new title, **Then** the row continues to display the custom title, not the new live title.
3. **Given** a tab row with a custom title set, **When** the user clears the custom title, **Then** the row reverts to displaying the live shell-reported title.

---

### User Story 3 - Group tabs visually with a color/label (Priority: P3)

A user working across multiple contexts (e.g. personal projects and work projects) wants to visually distinguish groups of tabs at a glance without reading every title.

**Why this priority**: Visual grouping is valuable but not required for basic navigation; it enhances the row list once browsing and renaming already work.

**Independent Test**: Assign a color from the preset palette (and optionally a short label) to two different tab rows and confirm each row visibly reflects its assigned color, distinct from unassigned rows.

**Acceptance Scenarios**:

1. **Given** an unassigned tab row, **When** the user picks a color from the preset palette for it, **Then** the row visibly displays that color going forward, including after switching away and back.
2. **Given** two tab rows with different assigned colors, **When** viewing the sidebar, **Then** the two rows are visually distinguishable from each other and from any unassigned rows.
3. **Given** a tab row with an assigned color/label, **When** the user removes the assignment, **Then** the row returns to its unassigned appearance.

---

### User Story 4 - Navigate split panes as nested rows (Priority: P4)

A user who splits a terminal tab into multiple panes wants to see and jump directly to a specific pane from the sidebar, instead of switching to the tab and then manually cycling through panes.

**Why this priority**: Split navigation is an enhancement for users who use panes; it depends on the base row list but is independently testable and valuable on its own.

**Independent Test**: Split a tab into two or more panes, confirm nested rows appear under that tab's row in the sidebar, and confirm clicking a nested row focuses that exact pane.

**Acceptance Scenarios**:

1. **Given** a tab that has been split into multiple panes, **When** the sidebar is shown, **Then** a nested row appears under that tab's row for each pane, indented to show the parent-child relationship.
2. **Given** a tab with nested pane rows, **When** the user clicks a nested row for a pane that is not currently focused, **Then** that tab becomes active (if it was not already) and that specific pane receives focus.
3. **Given** a tab with no splits, **When** the sidebar is shown, **Then** no nested rows appear under that tab's row.
4. **Given** a split pane is closed, **When** only one pane remains in that tab, **Then** the nested rows are removed and the tab's row no longer shows nested children.

---

### User Story 5 - Notice background activity via attention indicators (Priority: P5)

A user running a long command in a background tab or pane wants to notice, without switching to it, that something happened (for example the command finished) while their attention was elsewhere.

**Why this priority**: This is a convenience/awareness enhancement on top of the row list; it is independently valuable but not required for basic tab navigation to work.

**Independent Test**: Trigger an attention-worthy event (e.g. a terminal bell or a completed long-running command) in a tab or pane that is not currently focused, and confirm its row shows a small indicator that clears once the user focuses that row.

**Acceptance Scenarios**:

1. **Given** a tab or pane row that is not currently focused, **When** its terminal has an attention-worthy event, **Then** the row displays a small visual indicator.
2. **Given** a row showing an attention indicator, **When** the user focuses that row's terminal, **Then** the indicator clears.
3. **Given** a tab row whose nested pane (not the tab itself) has an attention-worthy event, **When** the sidebar is shown, **Then** the indicator appears on that specific nested pane row.

---

### User Story 6 - Resize and collapse the sidebar (Priority: P6)

A user wants to reclaim horizontal space for terminal content, or make the sidebar wider to read longer titles, on demand.

**Why this priority**: This is a standard, expected affordance for any persistent sidebar panel; it is independently testable and valuable but not required for the sidebar's core listing/navigation function to work.

**Independent Test**: Drag the sidebar's edge to resize it and confirm the terminal content area adjusts accordingly; collapse the sidebar via its control and confirm it hides while remaining easy to re-expand.

**Acceptance Scenarios**:

1. **Given** the sidebar is visible, **When** the user drags its edge, **Then** the sidebar's width changes accordingly within a reasonable minimum and maximum, and the terminal content area resizes to fill the remaining space.
2. **Given** the sidebar is visible, **When** the user triggers the collapse control, **Then** the sidebar hides and the terminal content area expands to use the freed space.
3. **Given** the sidebar is collapsed, **When** the user triggers the expand control, **Then** the sidebar reappears at its last-used width.

---

### Edge Cases

- What happens when a window has only a single open tab with no splits? The sidebar still shows exactly one row and no nested rows.
- What happens when the user tries to close a tab whose process is still running from its sidebar row? The system follows the same confirmation behavior already used when closing that tab any other way.
- What happens when there are more rows (tabs and nested panes) than fit in the visible sidebar height? The row list scrolls independently of the terminal content.
- What happens when the sidebar is collapsed and a background row needs attention? The user is still notified through existing means (e.g. window/Dock-level indication) even though the row itself is not visible.
- What happens when a tab is renamed to an empty value? The row reverts to displaying the live shell-reported title, the same as explicitly clearing the custom title.
- What happens when multiple separate Ghostty windows are open at once, each with their own tabs? Each window shows its own independent sidebar reflecting only that window's own tabs; one window's sidebar never lists another window's tabs.
- What happens when entering or leaving fullscreen? The sidebar's shown/hidden and collapsed/expanded state is preserved across the transition.
- What happens when the currently focused row's tab or pane is closed? Focus and the sidebar's focus indicator move to an adjacent row, consistent with existing behavior when closing the active tab from the native tab bar.

## Requirements *(mandatory)*

### Functional Requirements

- **FR-001**: System MUST display a sidebar panel on the left edge of a terminal window that lists every currently open tab belonging to that window, with exactly one row per tab.
- **FR-002**: Each tab row MUST show that tab's current title, defaulting to the same live shell/process-reported title the tab would otherwise show.
- **FR-003**: Users MUST be able to edit a tab's title directly from its sidebar row.
- **FR-004**: Once a user sets a custom title for a tab, that title MUST persist and take precedence over any subsequent live title reported by the shell or running program, until the user clears it.
- **FR-005**: Users MUST be able to clear a tab's custom title so the row reverts to displaying the live shell-reported title.
- **FR-006**: Users MUST be able to assign a color, chosen from a small fixed preset palette (the same palette for every tab, not a custom/arbitrary color picker), to a tab row, and optionally give that color assignment a short text label, in order to visually group related tabs; each tab's color/label assignment is independent of other tabs (no shared, centrally managed tag list is required).
- **FR-007**: The sidebar MUST visibly reflect each tab's assigned color (and label, when set) on its row, and MUST visibly distinguish rows with no assignment from rows with an assignment.
- **FR-008**: Users MUST be able to remove a color/label assignment from a tab row, returning it to its unassigned appearance.
- **FR-009**: When a tab's terminal is split into multiple panes, the sidebar MUST show one nested row per pane beneath that tab's row, visually indented to indicate the parent-child relationship.
- **FR-010**: Nested pane rows MUST show that pane's own live title.
- **FR-011**: The sidebar MUST update its rows (added, removed, nested, retitled) immediately whenever tabs or panes are opened, closed, split, unsplit, or retitled.
- **FR-012**: Clicking a tab row MUST switch the window to that tab.
- **FR-013**: Clicking a nested pane row MUST switch to that tab (if it is not already active) and focus that specific pane.
- **FR-014**: The sidebar MUST visually indicate which row (tab or nested pane) currently has keyboard focus.
- **FR-015**: The sidebar MUST show a small visual indicator on any row that is not the currently focused row when that row's terminal has an attention-worthy event (reusing Ghostty's existing terminal bell / command-finished-notification signal as the source of the "needs attention" state, with no new detection mechanism introduced for this feature).
- **FR-016**: An attention indicator on a row MUST clear once the user focuses that row's terminal.
- **FR-017**: Users MUST be able to resize the sidebar's width by dragging its edge, within a reasonable minimum and maximum width, and the terminal content area MUST resize to fill the remaining space.
- **FR-018**: Users MUST be able to collapse the sidebar to hide it and re-expand it via a persistent, discoverable control (e.g. a toolbar/menu control), without losing its previously configured width.
- **FR-019**: Users MUST be able to close a tab directly from its sidebar row, producing the same result (including any existing confirmation prompts for a running process) as closing that tab through any other existing means.
- **FR-020**: When the sidebar is enabled for a window, System MUST hide that window's native macOS tab bar, since the sidebar replaces its function.
- **FR-021**: The sidebar feature MUST be available only on macOS.
- **FR-022**: The sidebar MUST be an opt-in, user-controlled setting; when the setting is off, windows MUST retain Ghostty's current native tab bar behavior unchanged.
- **FR-023**: Each terminal window MUST show only its own tabs in its own sidebar; a window's sidebar MUST NOT list tabs belonging to a different window.
- **FR-024**: Custom titles and color/label assignments MUST persist for a tab across an app restart when that tab's window is restored, consistent with how Ghostty already restores other per-tab state.
- **FR-025**: Existing keyboard shortcuts and menu commands for switching, creating, closing, and navigating tabs and panes MUST continue to work unchanged and MUST stay in sync with what the sidebar displays.
- **FR-026**: The sidebar MUST NOT require drag-and-drop to reorder tabs or to move a tab into a new window; reordering and moving tabs to a new window MUST remain available through Ghostty's existing non-drag commands.
- **FR-027**: The sidebar's rows MUST be fully operable via keyboard (arrow keys move focus between rows, an activation key such as Return/Space selects the focused row exactly as a click would) and MUST expose a proper accessibility label for each row for screen-reader (VoiceOver) use.

### Key Entities

- **Terminal Tab**: An open terminal tab within a window (what the native tab bar today shows as one tab). Has a live title, an optional user-set custom title that overrides it, an optional color/label assignment, an ordered set of one or more panes, and a focus state. Represented in the sidebar as one top-level row.
- **Pane (Split)**: A single terminal surface within a tab. A tab with no splits has exactly one pane; a split tab has two or more. Has its own live title and its own attention state. Represented in the sidebar as a nested row under its parent tab's row, only when its tab has more than one pane.
- **Color/Label Assignment**: An optional color chosen from a small fixed preset palette, and optional short text label, attached directly to one Terminal Tab for visual grouping. Not a shared or centrally managed list — each tab's assignment is independent.
- **Sidebar**: The panel itself, scoped to one terminal window. Has a width and a collapsed/expanded state, and lists that window's Terminal Tabs (and their nested Panes) as rows.

## Success Criteria *(mandatory)*

### Measurable Outcomes

- **SC-001**: A user with 10 or more open tabs in one window can locate and switch to any specific tab in a single click from the sidebar, without needing to scan a horizontally-scrolling native tab bar.
- **SC-002**: A custom tab title set by a user remains visible and unchanged regardless of how many times the underlying shell/program subsequently reports a new title, until the user explicitly clears it.
- **SC-003**: A user can tell which tabs belong to the same visually-grouped set (e.g. "personal" vs "work") within a couple of seconds of glancing at the sidebar, without reading every row's text.
- **SC-004**: For a tab split into panes, a user can jump directly to any specific pane from the sidebar in a single click, without first switching to the tab and then manually cycling through its panes.
- **SC-005**: A user working in one tab notices that a different, unfocused tab or pane needs attention (e.g. a finished command) without having to check each open tab individually.
- **SC-006**: A user can hide or reveal the sidebar, and adjust its width, in a single action each, and every existing tab/pane keyboard shortcut continues to work exactly as before the sidebar was enabled.
- **SC-007**: A user who never touches the mouse can open, switch between, and select any tab or pane row in the sidebar using only the keyboard, and a VoiceOver user can identify every row's content (title, and color/label if assigned) via its accessibility label.

## Assumptions

- The sidebar is scoped per terminal window: it lists only the tabs belonging to that window's own tab group, mirroring what that window's native tab bar would otherwise show. It is not a single global list spanning every open Ghostty window.
- The sidebar is an opt-in, user-controlled setting (off by default), consistent with how Ghostty already offers other optional window/titlebar presentation choices. Existing users who do not enable it see no change in behavior.
- Color/label grouping is a lightweight, per-tab assignment (a preset-palette color plus an optional short label chosen independently for each tab). It is not a centrally managed, shared tag system with its own create/rename/delete management screen; that is out of scope for this feature.
- The "needs attention" indicator reuses Ghostty's existing terminal bell and command-finished-notification signal. It does not introduce a new mechanism for detecting an idle shell prompt or a program blocked waiting on input; if the underlying terminal doesn't already surface an event through the existing bell/notification path, the sidebar will not flag it.
- Renaming and color/label assignment apply at the tab (top-level row) level only; individual panes are not independently renamed or colored, matching how tab titles already work today.
- The Quick Terminal (drop-down overlay terminal) has no tabs and is unaffected by this feature.
- Sidebar width and collapsed/expanded state are remembered per window across restarts, consistent with how other resizable panels in Ghostty behave.
