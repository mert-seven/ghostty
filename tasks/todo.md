# Tasks: Terminal Sidebar (M1)

Phase 3/4 of `specs/terminal-sidebar.md`. All six tasks are implemented on
`feature/terminal-sidebar`. Every file listed below was checked with
`swiftc -parse` (syntax only — no type checker was available in this
environment), and every existing usage pattern (KVO idioms, `Color(NSColor)`,
`ForEach` id types, etc.) was cross-checked against real precedent elsewhere
in the codebase before use. **None of this has been built or run.** Treat the
first real `xcodebuild` as the actual verification step.

Legend: `[x]` implemented, syntax-checked · `[!]` implemented, but see note

---

- [x] **T1 — Make per-tab state observable**
  - `titleOverride` is now `@Published`; `TerminalWindow.tabColor`'s `didSet` calls `terminalController?.objectWillChange.send()` since `TerminalWindow` isn't itself an `ObservableObject`.
  - Files: `macos/Sources/Features/Terminal/BaseTerminalController.swift`, `macos/Sources/Features/Terminal/Window Styles/TerminalWindow.swift`

- [x] **T2 — `TerminalSidebarModel`**
  - Publishes ordered `[Row]` from `window.tabGroup?.windows`; tracks the key controller via `didBecomeKey`/`didResignKey` notifications; rebuilds on tab-group KVO (mirrors `TransparentTitlebarTerminalWindow`'s existing pattern) and on each controller's `$surfaceTree` (deferred via `.receive(on: .main)` to avoid reading mid-`willSet` state).
  - Deliberately does **not** subscribe to generic `objectWillChange` for rebuilds — title/bell/color are cosmetic and read live by each row's own `@ObservedObject`, not by the model.
  - Files: `macos/Sources/Features/Sidebar/TerminalSidebarModel.swift`

- [x] **T3 — `TerminalSidebarRow` view**
  - Color dot, name, bell badge, nested child rows when split. Rename via double-click reuses `promptTabTitle()`; color via context menu reuses `TerminalTabColor`.
  - Files: `macos/Sources/Features/Sidebar/TerminalSidebarRow.swift`

- [x] **T4 — Mount the sidebar**
  - `TerminalWorkspaceView` wraps `TerminalController`'s content at the single call site in `windowDidLoad()`. `TerminalView.swift` itself is untouched, so the quick terminal is unaffected.
  - Deviation from plan: dropped the earlier `NotificationCenter`-based collapse toggle (nothing posted to it) for a plain in-view toggle button, since a real keybind would cross into Ghostty's Zig-side config/input system — out of scope for a blind-coded change.
  - Files: `macos/Sources/Features/Sidebar/TerminalSidebarView.swift`, `macos/Sources/Features/Sidebar/TerminalWorkspaceView.swift`, `macos/Sources/Features/Terminal/TerminalController.swift`

- [!] **T5 — Hide the native tab bar**
  - Hooked into `syncAppearance`, the one funnel point `TransparentTitlebarTerminalWindow` already re-runs on every relevant trigger (tab group changes, tab bar visibility changes, becoming main). Hides the tab bar's titlebar accessory view (`.isHidden = true`) rather than removing it, to avoid fighting AppKit's own accessory bookkeeping.
  - Gated by `UserDefaults` key `terminalSidebarHideTabBar`, default on: `defaults write com.mitchellh.ghostty terminalSidebarHideTabBar -bool false` to revert without a rebuild.
  - ⚠️ **Genuinely uncertain, flagged in the code comment**: `.isHidden` may not collapse the titlebar's reserved space for that accessory, which could leave a blank strip. No public API exists for this; I could not verify visually. If this is wrong, it's a cosmetic gap, not a crash — check first, report back if it looks off.
  - Files: `macos/Sources/Features/Terminal/Window Styles/TransparentTitlebarTerminalWindow.swift`
  - Only the `transparent` titlebar style is covered (your default, per `Config.zig:3327` and your empty config).

- [!] **T6 — Unit tests**
  - **Scope narrowed from the original plan.** `TerminalSidebarModel` holds concrete `TerminalController`/`Ghostty.SurfaceView`, both of which need a live `ghostty_app_t` to construct — the existing test suite avoids this too (that's why `MockView` exists in `SplitTreeTests.swift` instead of testing against real surfaces). Row-ordering-from-tab-group and bell-badge-mapping are therefore not independently unit tested; they're both direct, branchless reads with no logic of their own to isolate.
  - What's covered for real: extracted the two actual decision points — `TerminalSidebarDisplayName.resolve` (override → window title → "Untitled" fallback chain) and `TerminalSidebarChildVisibility.shouldShowChildren` (>1 surface) — into pure functions with no `TerminalController` dependency, then tested those directly. The child-visibility test reuses `SplitTreeTests.makeHorizontalSplit()` and `MockView`, exactly as the existing Splits tests do.
  - Files: `macos/Sources/Features/Sidebar/TerminalSidebarDisplayName.swift` (new pure logic, used by both `TerminalSidebarRow` and `TerminalSidebarModel`), `macos/Tests/Sidebar/TerminalSidebarTests.swift`

---

## Gate before you run any of this

- [ ] Install Xcode 26 from the App Store (~10 GB) — **nothing builds without it**
- [ ] `sudo xcode-select --switch /Applications/Xcode.app`
- [ ] `brew install zig` (Homebrew has exactly 0.16.0, the required version)
- [ ] `zig build`
- [ ] `xcodebuild -project macos/Ghostty.xcodeproj -scheme Ghostty -configuration ReleaseLocal`
- [ ] `xcodebuild test -project macos/Ghostty.xcodeproj -scheme Ghostty` (runs T6's tests)
- [ ] `swiftlint lint --strict` (not installed in this environment; not run at all — install via `brew install swiftlint` before or as part of your first build)
- [ ] **Expect a type-error fix-up round.** `-parse` only catches syntax; every type, property, and API call was checked by hand against the real source, not by a compiler. Most likely trouble spots, ranked by how much I had to guess:
  1. `NSCursor.resizeLeftRight` in the resize handle — cosmetic if wrong
  2. `Image(systemName: "sidebar.left"/"sidebar.leading")` — verify these exact SF Symbol names exist on your SDK
  3. T5's tab-bar hiding, per the note above

## Deferred to M2

- [ ] Closed-terminal history section
- [ ] Real Zig config keys replacing the `UserDefaults` escape hatch
- [ ] The other three titlebar styles (`native`, `tabs`, `hidden`)
- [ ] Drag-to-reorder rows
