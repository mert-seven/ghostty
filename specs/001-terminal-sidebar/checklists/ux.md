# UX & Accessibility Checklist: Terminal Sidebar

**Purpose**: Lightweight author self-review of requirements quality for the sidebar's UX/interaction flows and keyboard/VoiceOver accessibility, before proceeding to `/speckit.tasks`
**Created**: 2026-08-10
**Feature**: [spec.md](../spec.md)

**Note**: This checklist tests whether the *requirements* for these two areas are complete, clear, consistent, and measurable — it does not test whether any implementation behaves correctly.

## UX & Interaction Flow Requirements

- [x] CHK001 Is the row title's fallback behavior specified for a tab whose live title is still empty (e.g. a shell that hasn't reported one yet), not just for an explicitly-cleared custom title? [Gap, Spec §FR-002] — Resolved: `TerminalSidebarModel.resolveTabTitle` falls through override → live title → window title → "Untitled"; unit-tested.
- [x] CHK002 Is the mechanism for initiating a color assignment on a row (e.g. click a swatch, right-click menu, dedicated control) specified, or left entirely open? [Gap, Spec §FR-006] — Resolved: a "Color…" item in the row's overflow/context menu opens a popover with the existing `TabColorMenuView` palette.
- [x] CHK003 Are the interaction patterns for renaming (FR-003) and assigning a color (FR-006) from a row specified consistently with each other (e.g. both inline vs. both via a menu)? [Consistency, Spec §FR-003, §FR-006] — Resolved: both "Rename…" and "Color…" are entries in the same overflow/context menu.
- [x] CHK004 Is behavior defined for what a row displays when its title or label text is too long to fit the row's width (truncation, wrap, tooltip)? [Gap, Edge Case] — Resolved: single-line truncation (`.lineLimit(1)`, `.truncationMode(.tail)`).
- [x] CHK005 Is there a requirement (not just an edge-case note) describing where keyboard/row focus moves after the focused row's tab or pane is closed? [Traceability, Consistency, Edge Case] — Resolved: selection falls back to whichever row is currently active once the previously-selected row disappears.
- [x] CHK006 Are acceptance scenarios defined for dragging the sidebar's edge past its minimum or maximum width (clamping behavior), not only within the normal range? [Coverage, Spec §FR-017] — Resolved: `NavigationSplitView`'s `.navigationSplitViewColumnWidth(min:ideal:max:)` enforces hard bounds; the user cannot drag past them.
- [x] CHK007 Is it specified whether an in-progress inline rename is committed, cancelled, or blocks other row interactions if the user clicks a different row before confirming? [Gap, Edge Case] — Resolved: losing focus for any reason (e.g. clicking another row) commits the rename, matching Return; only Escape cancels.
- [x] CHK008 Are the requirements for "switching to a tab" (FR-012) and "focusing a pane" (FR-013) specific enough to distinguish them from merely scrolling the row into view? [Clarity, Spec §FR-012, §FR-013] — Resolved: activation explicitly posts `ghosttyPresentTerminal`, distinct from the List's own keyboard-navigation scrolling, which does not activate.

## Accessibility (Keyboard & VoiceOver) Requirements

- [x] CHK009 Is the complete set of required keyboard interactions enumerated precisely, or does "an activation key such as Return/Space" (FR-027) leave the exact required key(s) ambiguous? [Ambiguity, Spec §FR-027] — Resolved by implementation: arrow keys (List-native focus movement), Return and Space (activate), Escape (leave the sidebar), Tab (enter/exit the sidebar via standard List focusability).
- [x] CHK010 Are keyboard requirements defined for moving focus between the sidebar and the terminal content area (entering/leaving the row list), not only for moving between rows? [Gap, Spec §FR-027] — Resolved: `onExitCommand` (Escape) returns focus to the terminal; the sidebar `List` is Tab-reachable like any other list control.
- [x] CHK011 Does the required accessibility label content include the row's attention state (FR-015/FR-016), or is the indicator specified as visual-only with no non-visual equivalent? [Gap, Spec §FR-015, §FR-027] — Resolved: accessibility label appends "Needs attention" when set.
- [x] CHK012 Is the required accessibility label content precise enough to verify (e.g. must it include color/label, attention state, and parent-tab context for nested rows), beyond "a proper accessibility label"? [Measurability, Spec §FR-027, §SC-007] — Resolved: label is title + color name (if assigned) + attention state (if needed) + parent tab context (for nested rows).
- [x] CHK013 Are keyboard-only paths specified for triggering rename (FR-003) and color assignment (FR-006) on the focused row, or only for navigation and tab-switch activation? [Gap, Coverage, Spec §FR-027] — Resolved: both are reachable via the row's Tab-focusable overflow menu (Return/Space to open, arrow keys + Return to choose an item).
- [x] CHK014 Are accessibility requirements consistent between top-level tab rows and nested pane rows (e.g. must a nested row's label convey which tab it belongs to)? [Consistency, Spec §FR-009, §FR-027] — Resolved: the same label-building logic is shared by both; nested rows additionally append "Pane of ‹parent title›".

## Notes

- Scope for this pass: UX & interaction flows + accessibility only (by request). Data integrity/persistence/reuse-state risk and configuration/opt-in behavior were deliberately left out of this checklist and are good candidates for a follow-up `/speckit.checklist` pass.
- Check items off as completed: `[x]`
- Items found to be genuine gaps should be resolved by editing [spec.md](../spec.md) (via `/speckit.clarify` or direct edits) before running `/speckit.tasks`, not by silently deciding them during implementation.
- **Update (post-implementation)**: all 14 items were re-reviewed against the shipped code in `macos/Sources/Features/Sidebar/` and checked off above, each with a one-line note on how it's resolved. The underlying Swift changes were compiled (`xcodebuild build`) and the automated test suite (317 tests) passes, but the notes above describe *implemented* behavior, not yet a human-run visual/VoiceOver confirmation — see [tasks.md](../tasks.md) T015/T021/T027/T033/T038/T045/T048 for the outstanding manual validation passes.
