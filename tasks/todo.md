# Tasks: Terminal Sidebar (M1)

Phase 3 of `specs/terminal-sidebar.md`. Execute in order; T3/T6 may run alongside T4.

Legend: `[ ]` todo · `[x]` done · `[!]` done but unverified (no compiler on this machine)

---

- [!] **T1 — Make per-tab state observable**
  - Acceptance: `titleOverride` publishes changes to SwiftUI observers; `applyTitleToWindow()` behavior unchanged; `TerminalWindow.tabColor` changes notify the owning controller.
  - Verify: `swiftc -parse` clean. At runtime, renaming a tab updates its sidebar row live.
  - Files: `macos/Sources/Features/Terminal/BaseTerminalController.swift`, `macos/Sources/Features/Terminal/Window Styles/TerminalWindow.swift`

- [!] **T2 — `TerminalSidebarModel`**
  - Acceptance: publishes an ordered `[Row]` derived from `window.tabGroup?.windows`; tracks the key controller; refreshes on tab add/remove, controller change, and key-window change. All controller refs weak.
  - Verify: unit tests in T6; `swiftc -parse` clean.
  - Files: `macos/Sources/Features/Sidebar/TerminalSidebarModel.swift`

- [!] **T3 — `TerminalSidebarRow` view**
  - Acceptance: renders color dot, display name (override → live title → `"Terminal"`), bell badge, and child rows when the tab holds >1 surface. Active row is visually distinct. Accessibility labels on dot and badge.
  - Verify: `swiftc -parse` clean; visual check at T4.
  - Files: `macos/Sources/Features/Sidebar/TerminalSidebarRow.swift`

- [!] **T4 — `TerminalSidebarView` + `TerminalWorkspaceView`, mounted**
  - Acceptance: sidebar renders left of the terminal at a persisted width, drag-resizable, collapsible. Clicking a row focuses that tab; clicking a child focuses that surface. Double-click renames; right-click sets color. `TerminalView.swift` unmodified; quick terminal unaffected.
  - Verify: **build and run** — this is the first checkpoint that needs a real build. Tab bar still visible at this point, which is expected.
  - Files: `macos/Sources/Features/Sidebar/TerminalSidebarView.swift`, `macos/Sources/Features/Sidebar/TerminalWorkspaceView.swift`, `macos/Sources/Features/Terminal/TerminalController.swift`

- [!] **T5 — Hide the native tab bar**
  - Acceptance: with `sidebar-hide-tab-bar` on, no tab bar in `transparent` titlebar style at any tab count; titlebar appearance unbroken; setting it off restores stock behavior without a rebuild.
  - Verify: manual — open 3 tabs, confirm no bar; quit and relaunch, confirm restoration; toggle off, confirm bar returns.
  - Files: `macos/Sources/Features/Terminal/Window Styles/TransparentTitlebarTerminalWindow.swift`
  - ⚠️ Riskiest task. Lands last so everything before it is usable without it.

- [!] **T6 — Unit tests**
  - Acceptance: covers display-name resolution (override wins, empty falls back, nil window falls back), row ordering from tab group, child-row derivation from `SplitTree`, badge mapping from `bell`.
  - Verify: `xcodebuild test -project macos/Ghostty.xcodeproj -scheme Ghostty`
  - Files: `macos/Tests/Sidebar/TerminalSidebarModelTests.swift`

---

## Gate before you run any of this

- [ ] Install Xcode 26 from the App Store (~10 GB) — **nothing builds without it**
- [ ] `sudo xcode-select --switch /Applications/Xcode.app`
- [ ] `brew install zig` (Homebrew has exactly 0.16.0, the required version)
- [ ] `zig build`
- [ ] `xcodebuild -project macos/Ghostty.xcodeproj -scheme Ghostty -configuration ReleaseLocal`
- [ ] Expect a type-error fix-up round on first compile — the code was written without a compiler

## Deferred to M2

- [ ] Closed-terminal history section
- [ ] Real Zig config keys replacing the `UserDefaults` escape hatch
- [ ] The other three titlebar styles (`native`, `tabs`, `hidden`)
- [ ] Drag-to-reorder rows
