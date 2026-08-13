# Implementation Plan: Terminal Sidebar

**Branch**: `001-terminal-sidebar` | **Date**: 2026-08-10 | **Spec**: [spec.md](./spec.md)

**Input**: Feature specification from `/specs/001-terminal-sidebar/spec.md`

**Note**: This template is filled in by the `/speckit.plan` command; its definition describes the execution workflow.

## Summary

Add an opt-in, per-window sidebar (macOS only) that lists a terminal window's tabs as rows, with nested rows for split panes, replacing that window's native tab bar when enabled. Per the explicit request to reuse the existing tech stack and per-tab state, the feature is designed as a thin SwiftUI presentation layer over state Ghostty already tracks: tab color (`TerminalTabColor` / `TerminalWindow.tabColor`, already a fixed-palette, already-persisted per-tab color, a direct match for the spec's clarified fixed-preset-palette decision), custom title (`BaseTerminalController.titleOverride`, already the rename-wins-over-live-title mechanism the spec calls for, doubling as the row's optional label so no separate label field is needed), splits (`SplitTree<Ghostty.SurfaceView>`), and attention (`bell`, already published per-pane on `Ghostty.SurfaceView` and aggregated per-tab on `BaseTerminalController`). Row activation reuses the existing `ghosttyPresentTerminal` notification/handler that already brings a window forward and focuses a specific surface. The only genuinely new state is the sidebar's own width/collapsed flag, added to the existing window-restoration `Codable` state alongside `tabColor`/`titleOverride`, and one new boolean config key (`macos-sidebar`) that gates the opt-in feature and hides the native tab bar when enabled. No new frameworks, third-party dependencies, or parallel data models are introduced.

## Technical Context

**Language/Version**: Swift (existing macOS app target, `macos/Ghostty.xcodeproj`); one small addition to the existing Zig core (`src/config/Config.zig`) for a single new config key. No new languages introduced.

**Primary Dependencies**: AppKit + SwiftUI (existing UI stack — windows are `NSWindowController`/`NSWindow` subclasses hosting SwiftUI content, e.g. `TerminalViewContainer` hosting `TerminalView`), Combine (existing — `@Published`/`AnyCancellable`, already used throughout `BaseTerminalController`), GhosttyKit (existing generated C bridge to libghostty). No new third-party dependencies.

**Storage**: N/A (no database). Per-window UI state persists through Ghostty's existing macOS window-restoration mechanism (`TerminalRestorableState` / `CodableBridge`, `Codable` to `NSSecureCoding`) — the same store that already persists `tabColor`, `titleOverride`, and `surfaceTree`.

**Testing**: XCTest via the existing `macos/Tests/` target (e.g. `macos/Tests/Terminal/`, `macos/Tests/Splits/`), run through Xcode/`xcodebuild test`; `zig build test -Dtest-filter=<filter>` for the Zig-side config key addition, per [AGENTS.md](/AGENTS.md).

**Target Platform**: macOS 13.0+ (matches the existing app-wide deployment target in `macos/Ghostty.xcodeproj/project.pbxproj`).

**Project Type**: Desktop app — existing single macOS app target within the larger Ghostty repo. No new project, target, or package is created.

**Performance Goals**: Sidebar row updates (open/close/split/retitle/recolor) must feel instantaneous; no perceptible regression to tab-switch latency versus today's native tab bar.

**Constraints**: macOS-only (FR-021); no new third-party dependencies or UI frameworks; must not change behavior for windows that don't opt in (FR-022); must reuse `TerminalTabColor`, `titleOverride`, `SplitTree`, `bell`, and the existing tab-group/window-restoration mechanisms rather than introduce parallel data models (explicit user instruction: stick with existing techstack).

**Scale/Scope**: Typical interactive usage — up to a few dozen tabs and a handful of panes per tab in one window; no special large-scale (100s of tabs) optimization required for v1.

## Constitution Check

*GATE: Must pass before Phase 0 research. Re-check after Phase 1 design.*

This repository's `.specify/memory/constitution.md` is still the unfilled template (no project-specific principles have been ratified), so there are no formal project gates to check against. In its place, this plan applies the explicit instruction given for this feature, stick with existing techstack, as the governing gate set:

| Gate | Result |
|---|---|
| No new external dependencies or UI frameworks | PASS — uses only existing AppKit, SwiftUI, Combine, GhosttyKit |
| No parallel data models where existing per-tab state suffices | PASS — reuses `TerminalTabColor`, `titleOverride`, `SplitTree`, `bell`; only net-new state is sidebar width/collapsed |
| Change stays scoped to the macOS app (doesn't alter shared/cross-platform core behavior) | PASS — isolated to `macos/Sources/**` plus one new Zig config key that other apprt backends simply won't read, consistent with existing macOS-only keys |
| Feature is opt-in and non-breaking by default | PASS — FR-022 requires the setting to default off with no behavior change for non-adopters |

No violations identified. Complexity Tracking below is intentionally empty.

## Project Structure

### Documentation (this feature)

```text
specs/001-terminal-sidebar/
├── plan.md              # This file (/speckit.plan command output)
├── research.md          # Phase 0 output (/speckit.plan command)
├── data-model.md        # Phase 1 output (/speckit.plan command)
├── quickstart.md        # Phase 1 output (/speckit.plan command)
├── contracts/           # Phase 1 output (/speckit.plan command)
│   └── config-schema.md
└── tasks.md             # Phase 2 output (/speckit.tasks command - NOT created by /speckit.plan)
```

### Source Code (repository root)

```text
# Existing files this feature extends (no new frameworks/targets)
macos/Sources/Features/Terminal/
├── TerminalController.swift                       # window/tab controller; wires the sidebar into windowDidLoad
├── BaseTerminalController.swift                   # per-tab state: surfaceTree, focusedSurface, bell, titleOverride
├── TerminalView.swift                             # existing SwiftUI window content; becomes the split-view detail
├── TerminalViewContainer.swift                    # existing NSView root hosting TerminalView
├── TerminalTabColor.swift                         # existing fixed-palette tab color enum + picker (reused as-is)
├── TerminalRestorable.swift                        # window-restoration glue
├── TerminalRestorableState+InteralState.swift      # Codable restoration state; gains sidebar width/collapsed fields
└── Window Styles/
    └── TerminalWindow.swift                        # tabColor storage, native tab bar visibility toggling

macos/Sources/Features/Sidebar/                     # NEW, matches the existing Features/<name> convention
├── TerminalSidebarView.swift                       # NEW SwiftUI sidebar (row list, nested pane rows)
├── TerminalSidebarModel.swift                      # NEW per-controller view model deriving rows from existing state
└── TerminalSidebarRow.swift                        # NEW row view (title, color swatch, attention dot, rename field)

macos/Sources/Ghostty/
├── Ghostty.Config.swift                            # gains one accessor for the new macos-sidebar key
└── GhosttyPackage.swift                            # existing notification names (ghosttyPresentTerminal) reused as-is

macos/Sources/App/macOS/MainMenu.xib                # gains a Toggle Sidebar menu item, alongside existing view toggles

src/config/Config.zig                               # gains the macos-sidebar: bool = false key (existing key pattern)

macos/Tests/Terminal/                               # existing test convention (e.g. TerminalRestorableTests.swift)
macos/Tests/Sidebar/                                # NEW; unit tests for TerminalSidebarModel row derivation
```

**Structure Decision**: Single existing macOS app project — all changes are additive within `macos/Sources/Features/` (one new `Sidebar` feature folder, following the same convention as `Command Palette`, `Splits`, `QuickTerminal`) plus one new key in the existing shared Zig config schema. No new build targets, packages, or frameworks are introduced.

## Post-Design Constitution Check

*Re-checked after Phase 1 design (data-model.md, contracts/, quickstart.md).*

The Phase 1 design did not introduce anything the Phase 0 gate table above didn't already anticipate — [data-model.md](./data-model.md) confirms nearly every entity maps onto an already-existing type (`TerminalController`, `Ghostty.SurfaceView`, `TerminalTabColor`, `titleOverride`), with the only net-new state being two small optional fields on the existing restoration struct and one new boolean config key ([contracts/config-schema.md](./contracts/config-schema.md)). All four gates remain PASS. No new violations to record in Complexity Tracking.

## Complexity Tracking

> **Fill ONLY if Constitution Check has violations that must be justified**

No violations were identified — this table is intentionally empty.
