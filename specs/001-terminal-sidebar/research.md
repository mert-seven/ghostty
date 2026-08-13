# Phase 0 Research: Terminal Sidebar

All product-level ambiguities were already resolved in [spec.md](./spec.md) (see its `Clarifications` and `Assumptions` sections). This document resolves the *technical* approach, grounded in the existing macOS app codebase, per the explicit instruction to stick with the existing tech stack and reuse existing per-tab state.

## 1. Sidebar container / layout mechanism

- **Decision**: Compose the sidebar at the SwiftUI level using `NavigationSplitView` (available since macOS 13, the app's existing deployment target), with the new sidebar view as the `sidebar:` column and the existing `TerminalView` as the `detail:` column. Constructed inside the existing `TerminalViewContainer` / `TerminalController.windowDidLoad` content-setup path.
- **Rationale**: The window's content root is already 100% SwiftUI — `windowDidLoad` builds `TerminalViewContainer { TerminalView(ghostty:viewModel:delegate:) }` and assigns it directly to `window.contentView`. Composing the split at the SwiftUI layer keeps the change in the same layer the app already uses for window content, rather than re-plumbing the AppKit content-view assignment through a new `NSSplitViewController`. `NavigationSplitView` also provides resize and collapse behavior natively, which directly satisfies FR-017/FR-018.
- **Alternatives considered**: `NSSplitViewController` (AppKit-native) — gives free divider-position autosaving via `autosaveName`, but would require bridging AppKit↔SwiftUI a second time at the window-content boundary and duplicating logic the SwiftUI layer already owns (focus, command palette overlay, update overlay). Rejected as more invasive than the existing architecture calls for. Plain `HSplitView` — simpler but has weaker built-in collapse semantics than `NavigationSplitView`; rejected in favor of the more purpose-built API.

## 2. Row enumeration (tabs + nested panes)

- **Decision**: A new per-controller view model (`TerminalSidebarModel`) derives its row list from state each `TerminalController` (a window/tab) already owns or can already reach:
  - Sibling tabs: `window?.tabGroup?.windows`, mapped to their owning `TerminalController` — the exact pattern already used in `AppDelegate`, `ScriptWindow.swift`, `Fullscreen.swift`, and `TabGroupCloseCoordinator.swift` (`windowController as? TerminalController`).
  - Panes within a tab: `controller.surfaceTree` (`SplitTree<Ghostty.SurfaceView>`, already `Sequence`-conforming — already iterated the same way in `TerminalCommandPalette.jumpOptions`).
- **Rationale**: Reuses existing, already-correct enumeration code paths instead of introducing a new registry. `TerminalController.all` (a static list of every open controller, already used by the command palette) is available as a fallback if `tabGroup` membership is ever unavailable (e.g. a single-window/no-tab-group case).
- **Alternatives considered**: A new global `SidebarRegistry` singleton tracking tabs independently — rejected as an unnecessary parallel data model that could drift from the real `tabGroup`/`surfaceTree` state.

## 3. Title resolution (row label)

- **Decision**: Reuse the exact title-precedence logic already implemented in `TerminalCommandPalette.jumpOptions`: `titleOverride` (if set and non-empty) wins, else the live surface/window title, else "Untitled".
- **Rationale**: This is already the FR-002/FR-004 behavior, byte-for-byte, shipping today for the command palette's "Focus: …" entries. No new title-resolution logic is needed for the sidebar.
- **Alternatives considered**: None — this is a direct lift of existing, tested behavior.

## 4. Color assignment (FR-006/007/008)

- **Decision**: Reuse `TerminalTabColor` (an existing `Int, CaseIterable, Codable` enum with a fixed 10-entry palette: none/blue/purple/pink/red/orange/yellow/green/teal/graphite) and the existing `TerminalWindow.tabColor` property, already surfaced today via a right-click "Tab Color" palette (`TabColorMenuView`) on the native tab bar and already persisted through window restoration.
- **Rationale**: This is an exact, pre-existing match for the spec's clarified decision (fixed preset palette, no custom color picker) — literally the same enum and picker UI the native tab bar already uses. The sidebar only needs to (a) display `tabColor` per row and (b) present the same `TabColorMenuView`/palette picker from a row's context menu or inline control instead of the tab bar's context menu. No new color model, palette, or persistence path is introduced.
- **Alternatives considered**: A new `Color`/hex-based per-tab field — rejected; would duplicate an already-shipping, already-persisted concept and contradict the "no new data models" instruction.

## 5. Label assignment (FR-006)

- **Decision**: The "optional short text label" the spec calls for is the tab's existing custom title (`titleOverride`) — i.e., renaming a tab already gives it a descriptive label; no separate label field is introduced.
- **Rationale**: `titleOverride` already exists, is already editable inline (via the existing `TabTitleEditor` pattern), already persists (`TerminalRestorableState.InternalState.titleOverride`), and already appears in the sidebar row per decision #3. Introducing a second, independent "label" string alongside the title would create two overlapping naming concepts with unclear precedence — directly counter to the reuse instruction. This was not raised as a spec clarification because it does not change any user-visible behavior described in the spec; it only decides that "title" and "label" are the same underlying field.
- **Alternatives considered**: A distinct `tabLabel: String?` field stored next to `tabColor` — rejected per above.

## 6. Attention indicator (FR-015/016)

- **Decision**: Reuse `Ghostty.SurfaceView.bell: Bool` (already `@Published`, per-pane, already wired to the terminal bell and, when configured, to command-finished notifications) for nested pane rows, and `BaseTerminalController.bell: Bool` (already `@Published`, the existing per-tab aggregate of all its panes' bell state) for top-level tab rows.
- **Rationale**: Exactly matches the spec's Assumption that the indicator reuses the existing bell/command-finished signal with no new detection mechanism. Both properties already exist and are already Combine-published, so the sidebar can bind to them directly.
- **Alternatives considered**: None — this was already decided at the spec level; this entry records where the reused signal lives in code.

## 7. Row activation — switch tab / focus pane (FR-012/013)

- **Decision**: Post the existing `Ghostty.Notification.ghosttyPresentTerminal` notification with the target `Ghostty.SurfaceView` as its object — for a tab-row click, target `controller.focusedSurface` (the tab's last-focused pane); for a nested pane-row click, target that specific `SurfaceView`.
- **Rationale**: `BaseTerminalController` already listens for this exact notification (`ghosttyDidPresentTerminal`) and already implements the full desired behavior: bring the owning window to the front (which correctly selects that tab within its `tabGroup`), focus the target surface, and show a brief highlight. This is the same mechanism the command palette already uses for its "Focus: …" entries. No new activation/focus code is required.
- **Alternatives considered**: Calling `window.makeKeyAndOrderFront` / `NSWindow.tabGroup.selectedWindow` directly from the sidebar — rejected as a needless duplication of logic `BaseTerminalController` already owns and tests.

## 8. Hiding the native tab bar (FR-020)

- **Decision**: When the sidebar is enabled for a window, hide that window's tab bar using the same lever already used elsewhere in the codebase for suppressing native tab chrome (e.g. `tabbingMode = .disallowed`, used today by the `.hidden` titlebar style, and/or the existing `tabGroup.isTabBarVisible` toggle already KVO-observed in `TransparentTitlebarTerminalWindow.swift`).
- **Rationale**: Reuses an existing, already-understood mechanism rather than inventing new AppKit window-chrome manipulation.
- **Alternatives considered**: None new — exact mechanism choice (disallow tabbing vs. force-hide the bar while keeping tabbing enabled) is an implementation detail to finalize during task breakdown, since both levers already exist in the codebase today.

## 9. Sidebar width / collapsed persistence (FR-018/024, assumption on remembered state)

- **Decision**: Add two small optional fields (e.g. `sidebarWidth: Double?`, `sidebarCollapsed: Bool?`) to the existing `TerminalRestorableState.InternalState` `Codable` struct, versioned the same way `tabColor`/`titleOverride` were added ("Version 7 (1.3.0)" in the existing file) — i.e. a new "Version 8" comment block.
- **Rationale**: This is the exact existing mechanism already used to persist other per-window UI state (`tabColor`, `titleOverride`, `effectiveFullscreenMode`) across app restarts via macOS window restoration. Reusing it avoids introducing a second, parallel persistence path (e.g. a new `UserDefaults` key or `NSSplitViewController.autosaveName`, which would not be scoped/restored consistently with the rest of the window's state).
- **Alternatives considered**: `NSSplitViewController.autosaveName` (AppKit-native autosave) — rejected because it would live outside the existing restoration `Codable` struct and could fall out of sync with it (e.g. during "restore all windows" flows); also moot since decision #1 stays in SwiftUI (`NavigationSplitView`), not `NSSplitViewController`.

## 10. Reactivity gap for `titleOverride` / `tabColor`

- **Consideration (not a new data model, but a small existing-code adjustment)**: `BaseTerminalController.titleOverride` and `TerminalWindow.tabColor` are today plain `didSet`-observed properties (not `@Published`), sufficient for their current AppKit-only consumers (`applyTitleToWindow()`, `tabColorIndicator.rootView = …`). For the sidebar's SwiftUI rows to live-update (FR-011) when a rename or recolor happens elsewhere (e.g. from the native tab context menu or AppleScript), these two properties need to become observable by SwiftUI — either by marking them `@Published` directly, or by having `TerminalSidebarModel` re-publish on the same hooks that already fire today (`applyTitleToWindow()`, the `tabColorIndicator` update site).
- **Rationale**: Flagging this now avoids a surprise during implementation; it is a small, localized change to two existing files, not a new data model or storage mechanism.

## 11. Keyboard navigation & VoiceOver (FR-027)

- **Decision**: Build sidebar rows with SwiftUI `List`, matching the app's existing list-like UI (e.g. the Command Palette's option list), and rely on `List`'s native macOS keyboard navigation (arrow keys move selection) and accessibility support, adding explicit `.accessibilityLabel` per row (title + color name + attention state) to meet the "proper accessibility label" requirement.
- **Rationale**: `List` already provides most of FR-027 for free on macOS; the remaining work is making sure activation (Return/Space) maps to the same row-activation path as a click (decision #7), and that each row's accessibility label is descriptive.
- **Alternatives considered**: A custom `NSOutlineView`-backed `NSViewRepresentable` — would give the most native outline/disclosure behavior (useful for the nested-pane hierarchy) at the cost of more custom AppKit code; left as a fallback if `List`'s built-in hierarchical support (`List(_:children:)`) proves insufficient for the nested tab/pane rows during implementation.

## 12. Testing approach

- **Decision**: Unit-test `TerminalSidebarModel`'s row derivation (title precedence, color mapping, nested pane rows, attention propagation) with XCTest under a new `macos/Tests/Sidebar/` directory, matching the existing convention (`macos/Tests/Terminal/`, `macos/Tests/Splits/`). Add/extend a Zig test for the new `macos-sidebar` config key's default and parsing, run via `zig build test -Dtest-filter=<filter>` per [AGENTS.md](/AGENTS.md).
- **Rationale**: Matches existing project test conventions exactly; no new test framework or runner introduced.
