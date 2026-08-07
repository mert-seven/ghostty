# Spec: Terminal Sidebar for Ghostty (macOS)

**Status:** Phase 1 — Specify. Awaiting review. Do not implement yet.
**Fork:** `~/Desktop/SidePss/ghosty-merto/ghostty` @ `main` (7e567c3f0)
**Target install:** replace `/Applications/Ghostty.app` (currently stock 1.3.1)

---

## Assumptions I'm Making

Correct these now or I proceed with them.

1. **A sidebar row is a *tab*, not an individual split surface.** This is the biggest one. Ghostty already stores a user-editable name (`titleOverride`) and a color (`tabColor`) *per tab*, both already persisted across restarts. Surfaces have neither. Making rows = tabs means the MVP reuses existing, tested, persisted state instead of inventing a parallel system. Your "at most two terminals per page" maps cleanly: a row is the page, the 1–2 splits live inside it.
2. **Tabs still exist underneath; only the tab *bar* is hidden.** Ghostty implements a tab as a separate `NSWindow` joined by macOS native tabbing. Rewriting that is a large, risky change. Hiding the bar and driving tab switching from the sidebar gets your UX with a fraction of the risk.
3. **Split rows are shown as children.** When a tab holds 2 surfaces, the row expands to show both, so "see open terminals" is literally true. Single-surface tabs show no disclosure.
4. **The attention badge uses the terminal bell.** Claude Code rings the bell when it finishes or needs approval. `BaseTerminalController.bell` already aggregates this per tab and already self-clears on focus — the badge is a rendering change, not new logic.
5. **macOS only.** No GTK/Linux equivalent.
6. **This fork tracks upstream `main`, not the 1.3.1 tag.** Your installed app will jump from 1.3.1 to a tip build. Expect unrelated upstream changes.
7. **Nothing is contributed upstream.** This is a personal fork. (Repo `CLAUDE.md` forbids creating issues/PRs anyway.)

---

## Objective

Replace Ghostty's top tab bar with a left sidebar that lists your open terminals, so you can navigate between concurrent Claude Code sessions by name and color instead of by squinting at identical tabs.

**User:** you, running several Claude Code sessions across different projects, two terminals per screen.

**The problem today:** with 6 tabs open, the tab bar gives you truncated, near-identical titles at the top of the window. You cannot tell which session is which, and switching means hunting horizontally.

**Success looks like:** you glance left, see `api` (orange), `web` (blue), `notes` (green), click one, and you are there.

### Explicitly out of scope for MVP

- Group containers / nested folders (you cut these: *"groups are not important, let's skip that"*)
- Closed-terminal history — **M2, after MVP ships**
- Drag-to-reorder rows
- Anything Claude-specific beyond the bell badge — no parsing Claude output, no API integration
- Linux/GTK
- Sidebar on iOS

---

## Tech Stack

| Piece | Detail |
|---|---|
| Core | Zig, `minimum_zig_version = 0.16.0` (`build.zig.zon:6`) |
| macOS app | Swift 5.0 / SwiftUI + AppKit hybrid, `macos/Ghostty.xcodeproj` |
| Deployment target | macOS 13.0 |
| Build requirement | **Xcode 26 + macOS 26 SDK** (`HACKING.md:65`) |
| Local install config | `ReleaseLocal` — ad-hoc signed (`CODE_SIGN_IDENTITY = "-"`), no dev account needed |

### ⚠️ Prerequisites you do not currently have

Verified on your machine:

| Requirement | Status |
|---|---|
| macOS 26 | ✅ 26.5.2 |
| Homebrew | ✅ `/opt/homebrew/bin/brew` |
| **Zig 0.16.0** | ❌ not installed |
| **Full Xcode 26** | ❌ only Command Line Tools (`xcode-select -p` → `/Library/Developer/CommandLineTools`) |

Xcode is a ~10 GB download and is the long pole. Nothing can be built until it is installed and selected. See *Install Procedure* below.

---

## Commands

```shell
# One-time prerequisites
brew install zig                        # must resolve to 0.16.0; else use zigup/ziglang tarball
xcode-select --install                  # (already done — CLT present)
sudo xcode-select --switch /Applications/Xcode.app

# Build the Zig core + GhosttyKit framework
zig build

# Faster iteration when only touching Swift (skips app bundle)
zig build -Demit-macos-app=false

# Build the macOS app for local install
xcodebuild -project macos/Ghostty.xcodeproj -scheme Ghostty -configuration ReleaseLocal

# Formatting (run before every commit)
swiftlint lint --strict --fix
zig fmt .

# Tests
zig build test -Dtest-filter=<name>     # targeted; full suite is slow
xcodebuild test -project macos/Ghostty.xcodeproj -scheme Ghostty -testPlan Ghostty
```

---

## Project Structure

Only the files this feature touches.

```
macos/Sources/
├── Features/
│   ├── Sidebar/                       ← NEW: all sidebar code lives here
│   │   ├── TerminalSidebarView.swift      SwiftUI list + rows
│   │   ├── TerminalSidebarModel.swift     Observable model over the tab group
│   │   └── TerminalSidebarRow.swift       One row: title, color dot, badge, splits
│   └── Terminal/
│       ├── TerminalView.swift         ← MODIFY: wrap body in HSplitView with sidebar
│       ├── TerminalController.swift   ← MODIFY: hide tab bar; expose tab-group peers
│       ├── BaseTerminalController.swift   REUSE: titleOverride, bell, focusSurface
│       ├── TerminalTabColor.swift         REUSE: 10-color palette, already Codable
│       └── Window Styles/
│           └── TerminalWindow.swift   ← MODIFY: suppress tab bar chrome
└── Ghostty/Surface View/
    └── SurfaceView_AppKit.swift       REUSE: @Published title, bell, pwd
specs/
└── terminal-sidebar.md                ← this file
```

### What already exists and must be reused, not rebuilt

| Need | Existing implementation |
|---|---|
| Per-tab custom name | `BaseTerminalController.titleOverride` (`BaseTerminalController.swift:102`), persisted via `TerminalRestorableState` |
| Rename UI | `BaseTerminalController.swift:427-443` (prompt) and `TerminalWindow.swift:818-827` (inline edit) |
| Color palette | `TerminalTabColor` enum — 10 colors, `displayColor`, `localizedName`, `Codable` |
| Per-tab color storage | `TerminalWindow.tabColor` (`TerminalWindow.swift:63`), persisted |
| Attention signal | `BaseTerminalController.bell` (`:63`) — `@Published`, aggregated across surfaces, auto-clears on focus |
| Live title | `Ghostty.SurfaceView.title` — `@Published`, driven by escape codes |
| Focus a terminal | `BaseTerminalController.focusSurface(_:)` (`:320`) — handles `makeKeyAndOrderFront` + app activation |
| Enumerate tabs | `TerminalController.all` (`:212`) + `window.tabGroup?.windows` |
| Iterate splits | `SplitTree` conforms to `Sequence` (`SplitTree.swift:1181`) |

**Net new persisted state for MVP: none.** Title override and tab color already survive restarts.

---

## Code Style

Match the surrounding Swift. Four-space indent, `///` doc comments on types and non-obvious members, `// MARK:` section dividers, AppKit owns the data and SwiftUI observes it.

```swift
/// A single row in the terminal sidebar, representing one tab.
///
/// The displayed name prefers the user's explicit rename and falls back to the
/// live pty-driven window title.
struct TerminalSidebarRow: View {
    @ObservedObject var controller: TerminalController
    let isActive: Bool
    let onSelect: () -> Void

    private var displayName: String {
        if let override = controller.titleOverride, !override.isEmpty {
            return override
        }
        return controller.window?.title ?? "Terminal"
    }

    var body: some View {
        HStack(spacing: 6) {
            if let color = (controller.window as? TerminalWindow)?.tabColor.displayColor {
                Circle()
                    .fill(Color(color))
                    .frame(width: 8, height: 8)
            }

            Text(displayName)
                .lineLimit(1)
                .truncationMode(.tail)

            Spacer(minLength: 4)

            // The bell is Ghostty's existing attention signal; it self-clears on focus.
            if controller.bell {
                Image(systemName: "circle.fill")
                    .font(.system(size: 6))
                    .foregroundStyle(.tint)
                    .accessibilityLabel("Needs attention")
            }
        }
        .contentShape(Rectangle())
        .onTapGesture(perform: onSelect)
    }
}
```

Conventions:
- Reuse `TerminalTabColor` for every color decision; never hardcode a hex value.
- Sidebar code observes controllers; it must not mutate `surfaceTree` directly.
- Every new user-visible string needs an accessibility label.
- No force-unwraps in view code.

---

## Testing Strategy

`swiftlint --strict` must pass clean; it gates everything else.

| Level | Where | What |
|---|---|---|
| Unit | `macos/Tests/` (XCTest) | Row display-name resolution: override wins over live title; empty override falls back; missing window falls back to `"Terminal"`. Sidebar model derives the correct ordered tab list from a tab group. |
| Unit | `macos/Tests/` | Badge state maps from `controller.bell` and clears when the controller becomes key. |
| Integration | `macos/GhosttyUITests` | Open 3 tabs → sidebar shows 3 rows. Click row 3 → row 3 becomes active and its window is key. Rename row 2 → name persists after quit/relaunch. |
| Manual | Real app | Two terminals split in one tab render as two child rows. Tab bar is not visible. Bell in an unfocused tab badges its row; focusing clears it. |

Coverage expectation: every new non-view type has unit tests. SwiftUI view bodies are covered by UI tests, not unit tests.

**Regression watch:** window/tab restoration after quit (`TerminalRestorable.swift`) is the most likely thing to break, because we are changing window chrome. Verify explicitly.

---

## Boundaries

**Always:**
- Run `swiftlint lint --strict --fix` and `zig fmt .` before committing
- Reuse `titleOverride`, `tabColor`, `bell`, and `focusSurface` rather than adding parallel state
- Keep sidebar code inside `macos/Sources/Features/Sidebar/`
- Verify window restoration still works after any change to window styles
- Work on a branch off `main`, never commit to `main` directly

**Ask first:**
- Adding any Swift package dependency
- Changing `SplitTree` or `BaseTerminalController.surfaceTree` semantics
- Introducing new persisted state or touching `TerminalRestorableState`
- Abandoning native tabbing in favor of the single-controller rewrite (see Risks)
- Any change under `src/` (the Zig core)

**Never:**
- Create a GitHub issue or PR (repo `CLAUDE.md` forbids it)
- Edit `vendor/`
- Delete or skip failing tests to get green
- Force-push over `main`
- Overwrite `/Applications/Ghostty.app` without the backup step below

---

## Implementation Shape

Two milestones. MVP ships and gets installed before M2 starts.

### M1 — MVP

1. **`TerminalSidebarModel`** — observes `TerminalController.all` filtered to the current `window.tabGroup`, publishes an ordered row list, tracks which is key.
2. **`TerminalSidebarView` / `TerminalSidebarRow`** — the list. Row shows color dot, name, badge; expands to child rows when its tab has >1 surface.
3. **Mount it** — wrap `TerminalView.body` (`TerminalView.swift:74`) in an `HSplitView`, sidebar leading. Width persisted in `UserDefaults`, collapsible via a keybind.
4. **Hide the tab bar** — suppress tab bar chrome in `TerminalWindow` while keeping `tabbingMode` intact so tabs still function as containers.
5. **Wire interactions** — click → resolve owning controller → `focusSurface`; double-click → existing rename; right-click → existing tab color menu.
6. **Badge** — bind row indicator to `controller.bell`.

### M2 — Closed terminals (after MVP is installed and used)

A dimmed "Recently closed" section below the open list, showing name + last working directory, click to reopen there. Requires new persisted state, so it needs its own spec addendum.

---

## Install Procedure

Written out fully because it is an explicit deliverable. Do not run these until the spec is approved and M1 is built.

```shell
# 0. Prerequisites (one time)
#    Install Xcode 26 from the App Store (~10 GB), then:
sudo xcode-select --switch /Applications/Xcode.app
xcodebuild -version                     # expect 26.x
brew install zig && zig version         # expect 0.16.0

# 1. Build
cd ~/Desktop/SidePss/ghosty-merto/ghostty
zig build
xcodebuild -project macos/Ghostty.xcodeproj \
           -scheme Ghostty \
           -configuration ReleaseLocal \
           -derivedDataPath /tmp/ghostty-build

# 2. Back up the stock app FIRST — this is the rollback
sudo cp -R /Applications/Ghostty.app /Applications/Ghostty-1.3.1-stock.app

# 3. Quit Ghostty completely, then swap in the new build
osascript -e 'quit app "Ghostty"'
sudo rm -rf /Applications/Ghostty.app
sudo cp -R /tmp/ghostty-build/Build/Products/ReleaseLocal/Ghostty.app /Applications/

# 4. Clear the quarantine flag so Gatekeeper allows the ad-hoc signature
sudo xattr -cr /Applications/Ghostty.app
open /Applications/Ghostty.app

# Rollback if anything is wrong:
#   sudo rm -rf /Applications/Ghostty.app
#   sudo mv /Applications/Ghostty-1.3.1-stock.app /Applications/Ghostty.app
```

Note: your config at `~/Library/Application Support/com.mitchellh.ghostty/config.ghostty` is currently empty (all defaults) and is untouched by this procedure.

---

## Success Criteria

Testable conditions for M1. All must hold.

1. With 3+ tabs open, a left sidebar lists one row per tab, in tab order.
2. The macOS tab bar is not visible in any window.
3. Each row shows a name: the user's rename if set, otherwise the live pty title, updating as the title changes.
4. Double-clicking a row renames it; the name survives quit and relaunch.
5. Each row can be assigned one of the 10 `TerminalTabColor` values; the color shows as a dot and survives quit and relaunch.
6. Clicking a row makes that tab key and focuses its terminal, in under one second.
7. A tab containing 2 splits renders 2 child rows; clicking a child focuses that specific surface.
8. A bell in an unfocused tab badges its row; focusing the tab clears the badge.
9. The sidebar is collapsible and its width persists across launches.
10. Existing window/tab restoration still works after quit and relaunch.
11. `swiftlint lint --strict` passes with no new warnings.
12. The `ReleaseLocal` build installs over `/Applications/Ghostty.app` and launches without a Gatekeeper block.

---

## Risks

| Risk | Likelihood | Mitigation |
|---|---|---|
| **Xcode 26 not installed** — nothing builds until it is | Certain | Start the ~10 GB download before any code work |
| Hiding the tab bar fights macOS native tabbing chrome, especially across the 4 titlebar styles (`hidden`, `transparent`, `tabs-tahoe`, `tabs-ventura`) | High | Support one titlebar style first; treat the others as follow-up |
| Sidebar redraws or flickers on tab switch, since each tabbed window renders its own sidebar instance | Medium | Identical content across tabs should make the swap invisible; if it flickers, fall back to the single-controller rewrite |
| Fallback rewrite (one controller holding N split trees, sidebar swaps the active tree) is a much larger change | Medium if triggered | Explicitly gated — "ask first" boundary |
| Fork drifts from upstream `main` | Medium | Keep the diff small and confined to `Features/Sidebar/` |
| Zig 0.16.0 not in Homebrew as a stable formula | Medium | Fall back to `zigup` or an official tarball |

---

## Open Questions

1. **Sidebar placement vs. titlebar style.** Which of Ghostty's four titlebar styles do you actually use? Answering this cuts real work — I would implement that one first and defer the rest. Default assumption if you do not answer: the current default style.
2. **Collapse keybind.** Proposed `cmd+b` (VS Code muscle memory). Ghostty may already bind it; I will check and pick the nearest free chord if so.
3. **Row ordering.** Tab order, or most-recently-used? Default assumption: tab order.

None of these block starting M1.
