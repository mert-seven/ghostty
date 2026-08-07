# Implementation Plan: Terminal Sidebar

Phase 2 of `specs/terminal-sidebar.md`. Read the spec first; this covers *how*, not *what*.

---

## Decisions locked during planning

Four things were unresolved when the spec was written. All are now settled by evidence from the codebase, not by guessing.

### 1. Mount the sidebar in `TerminalController`, not `TerminalView`

`TerminalView` is generic over `TerminalViewModel`, a protocol that exposes neither the window nor the tab group — the sidebar needs both. It is also shared with `QuickTerminalController` (`QuickTerminalController.swift:141`), which must *not* grow a sidebar.

So we wrap at the single call site in `TerminalController.swift:1086`:

```swift
let container = TerminalViewContainer {
    TerminalWorkspaceView(controller: self) {
        TerminalView(ghostty: ghostty, viewModel: self, delegate: self)
    }
}
```

`TerminalView.swift` is left **untouched**. The quick terminal is unaffected for free.

### 2. Target the `transparent` titlebar style only

`macos-titlebar-style` defaults to `.transparent` (`src/config/Config.zig:3327`) and your config is empty, so that is what you run. The other three styles (`native`, `tabs`, `hidden`) are out of scope for M1. Note `hidden` already sets `tabbingMode = .disallowed` (`HiddenTitlebarTerminalWindow.swift:64`), so it has no tab bar to hide anyway.

### 3. Hide the tab bar by hiding its titlebar accessory

`NSWindowTabGroup.isTabBarVisible` is read-only and macOS force-shows the bar at 2+ tabs, so there is no public API for this. Ghostty already works around this class of problem: `TitlebarTabsVenturaTerminalWindow.swift:182` looks the tab bar up as an `NSTitlebarAccessoryViewController` by identifier and relocates it. We use the same handle to hide it.

This is the **fragile part of the change** and is deliberately isolated into one small, reversible, config-gated method.

### 4. Rejected: rewriting tabs as in-window sessions

`tabbingMode = .disallowed` plus a session array inside one controller would eliminate the tab-bar fight entirely and is the "purer" VS Code architecture. Rejected because it means reimplementing tabs — session model, switching, `TerminalRestorableState`, undo/redo, and every `new_tab`/`next_tab`/`close_tab` binding — as deep surgery inside a 1,715-line controller, **with no ability to compile or run it on this machine**. The risk of shipping an app that does not launch outweighs the architectural gain. Revisit only if the tab-bar hiding proves unworkable in practice.

---

## Components and dependencies

```
                    ┌──────────────────────────────┐
                    │ T1  Observability foundation │   titleOverride → @Published
                    │     BaseTerminalController   │   + tabColor change notification
                    └───────────────┬──────────────┘
                                    │
                    ┌───────────────▼──────────────┐
                    │ T2  TerminalSidebarModel     │   observes tab group, publishes rows
                    └───────────────┬──────────────┘
                                    │
                ┌───────────────────┼───────────────────┐
                │                   │                   │
    ┌───────────▼─────────┐ ┌───────▼─────────┐ ┌───────▼──────────┐
    │ T3 TerminalSidebar  │ │ T4 Sidebar +    │ │ T6 Unit tests    │
    │    Row (view)       │ │    Workspace,   │ │    (parallel     │
    └───────────┬─────────┘ │    mounted      │ │     with T3/T4)  │
                └───────────►└───────┬─────────┘ └──────────────────┘
                                     │
                        ┌────────────▼────────────┐
                        │ T5  Hide the tab bar    │   independent; can land last
                        └─────────────────────────┘
```

**Sequential:** T1 → T2 → T4. T2 cannot publish changes the UI sees until T1 makes the state observable.
**Parallel:** T3 and T6 alongside T4. T5 is fully independent and lands last precisely because it is the riskiest.

Each task is a vertical slice that leaves the app in a working state. After T4 you have a functioning sidebar with the tab bar still showing — usable, shippable, and worth living with for a day before T5 touches window chrome.

---

## Key design points

**Row identity.** One row per `TerminalController` in the current `window.tabGroup`. Rows carry the controller's `ObjectIdentifier` as `Identifiable.id`.

**Ordering.** `tabGroup.windows` order, which is the visual tab order (spec open question #3, defaulted to tab order).

**Child rows.** A row expands only when its controller's `surfaceTree` holds more than one leaf. `SplitTree` conforms to `Sequence` (`SplitTree.swift:1181`), so `Array(controller.surfaceTree)` gives the surfaces.

**Selecting a row** → `controller.window?.makeKeyAndOrderFront(nil)`.
**Selecting a child row** → `BaseTerminalController.controller(owning: surface)?.focusSurface(surface)`. Both already exist (`BaseTerminalController.swift:249` and `:320`); no new focus logic.

**Rename** → double-click calls the existing `promptTabTitle()` (`BaseTerminalController.swift:418`). No new UI.

**Color** → context menu writing `(window as? TerminalWindow)?.tabColor`, which already persists via `invalidateRestorableState()`.

**Badge** → binds to `controller.bell`, already `@Published` and already self-clearing on focus.

**Observation strategy.** The model holds three subscriptions: KVO on `tabGroup.windows` (rebuild the row list — the pattern `TransparentTitlebarTerminalWindow` already uses), `objectWillChange` on each controller (bell, title, splits), and `NSWindow.didBecomeKeyNotification` (active highlight).

**Retain cycles.** The model is owned by the view, which is owned by the window, which owns the controller. Every controller reference in the model is `weak`, and every closure captures `[weak self]`.

---

## Verification checkpoints

| After | Check |
|---|---|
| T1 | `swiftc -parse` clean. `titleOverride` still applies to the window title. |
| T2 | Unit tests: row derivation, ordering, display-name fallback. |
| T4 | **Build and run.** Sidebar appears with correct rows; clicking switches tabs; rename and color persist across relaunch. Tab bar still visible — expected. |
| T5 | Tab bar gone. Restoration still works. Toggle the config off and confirm the bar returns. |
| All | `swiftlint lint --strict` clean; `xcodebuild test` green. |

---

## Risks specific to implementation

| Risk | Mitigation |
|---|---|
| **No compiler on this machine.** Code is written blind; type errors are certain to exist. | Every new file gets `swiftc -parse` for syntax. Type errors surface at your first real build — expect a fix-up round and budget for it. This is the dominant risk. |
| `HSplitView` fights the terminal's `idealWidth/idealHeight` sizing (`TerminalView.swift:104`), causing bad window sizing on open | Use a plain `HStack` with a fixed-width sidebar and a `Divider`, not `HSplitView`. Width is a stored `@AppStorage` value adjusted by a drag gesture, so the terminal keeps its own sizing behavior. |
| Hiding the tab bar breaks `TransparentTitlebarTerminalWindow.syncAppearance`, which already re-runs on tab bar visibility changes | Hide after `syncAppearance`, and re-apply on the existing `tabBarVisibleObservation` callback. |
| Window restoration regressions (`TerminalRestorable.swift`) | No changes to restorable state; T5 is config-gated so it can be switched off without a rebuild. |
| New files not compiled by Xcode | Not a risk: `Sources/` and `Tests/` are `PBXFileSystemSynchronizedRootGroup`s (`project.pbxproj:274`), so files are picked up automatically. |

---

## Escape hatch

Everything is gated behind a new macOS-only config key, defaulting **on** for you but trivially disabled:

```
sidebar = true          # show the terminal sidebar
sidebar-hide-tab-bar = true   # also hide the native tab bar
```

If the tab bar hack misbehaves after an OS update, `sidebar-hide-tab-bar = false` restores stock behavior without a rebuild. Because config lives in Zig (`src/config/Config.zig`) and crossing into Zig widens the change surface, M1 reads these from `UserDefaults` instead and defers real config keys to M2.
