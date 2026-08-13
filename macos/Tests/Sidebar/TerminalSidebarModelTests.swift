import Testing
@testable import Ghostty

/// Tests for `TerminalSidebarModel`'s pure row-derivation logic: title precedence and the
/// "Untitled" fallback (see FR-002/FR-004 and checklists/ux.md CHK001). These target the
/// extracted pure functions rather than full row derivation from a live `TerminalController`,
/// matching this codebase's existing testing conventions (no existing test constructs a real
/// `TerminalController`/`Ghostty.App` — see SplitTreeTests/CommandPaletteTests, which likewise
/// test extracted pure logic). Integration-level behavior (row count matching open tabs, split
/// add/remove, bell propagation, color assignment against a live window) is covered by the
/// manual scenarios in specs/001-terminal-sidebar/quickstart.md instead.
@Suite
struct TerminalSidebarModelTests {
    // MARK: - Tab row title precedence (FR-002/FR-004)

    @Test func customTitleOverrideWinsWhenSet() {
        let title = TerminalSidebarModel.resolveTabTitle(
            titleOverride: "deploy",
            liveTitle: "zsh",
            windowTitle: "zsh"
        )
        #expect(title == "deploy")
    }

    @Test func emptyTitleOverrideFallsThroughToLiveTitle() {
        // An explicitly-cleared override (empty string) must not win over the live title.
        let title = TerminalSidebarModel.resolveTabTitle(
            titleOverride: "",
            liveTitle: "zsh",
            windowTitle: "zsh"
        )
        #expect(title == "zsh")
    }

    @Test func nilTitleOverrideFallsThroughToLiveTitle() {
        let title = TerminalSidebarModel.resolveTabTitle(
            titleOverride: nil,
            liveTitle: "npm run dev",
            windowTitle: "npm run dev"
        )
        #expect(title == "npm run dev")
    }

    @Test func emptyLiveTitleFallsThroughToWindowTitle() {
        let title = TerminalSidebarModel.resolveTabTitle(
            titleOverride: nil,
            liveTitle: "",
            windowTitle: "Ghostty"
        )
        #expect(title == "Ghostty")
    }

    /// Covers checklists/ux.md CHK001: a tab whose live title is still empty (not just an
    /// explicitly-cleared custom title) must fall all the way through to "Untitled".
    @Test func allEmptyTitlesFallBackToUntitled() {
        let title = TerminalSidebarModel.resolveTabTitle(
            titleOverride: nil,
            liveTitle: "",
            windowTitle: nil
        )
        #expect(title == "Untitled")
    }

    @Test func nilLiveAndWindowTitleFallsBackToUntitled() {
        let title = TerminalSidebarModel.resolveTabTitle(
            titleOverride: nil,
            liveTitle: nil,
            windowTitle: nil
        )
        #expect(title == "Untitled")
    }

    // MARK: - Nested pane row title fallback (FR-010)

    @Test func paneTitleUsesLiveTitleWhenPresent() {
        #expect(TerminalSidebarModel.resolvePaneTitle(liveTitle: "vim") == "vim")
    }

    @Test func paneTitleFallsBackToUntitledWhenEmpty() {
        #expect(TerminalSidebarModel.resolvePaneTitle(liveTitle: "") == "Untitled")
    }
}
