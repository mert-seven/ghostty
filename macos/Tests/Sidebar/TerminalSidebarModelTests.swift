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

    // MARK: - Folder partitioning (Sidebar Folders feature)
    //
    // `partition` is the only real logic in folder grouping, deliberately extracted to operate
    // on bare indices/ids rather than `Row`/`TerminalController` so it's directly testable —
    // see its doc comment in TerminalSidebarModel.swift.

    @Test func partitionGroupsTabsByMatchingFolderIDPreservingOrder() {
        let folderA = UUID()
        let folderB = UUID()
        let result = TerminalSidebarModel.partition(
            folderIDs: [folderA, folderB],
            tabFolderIDs: [folderA, nil, folderB, folderA]
        )
        #expect(result.byFolder[folderA] == [0, 3])
        #expect(result.byFolder[folderB] == [2])
        #expect(result.ungrouped == [1])
    }

    @Test func partitionTreatsNilFolderIDAsUngrouped() {
        let result = TerminalSidebarModel.partition(folderIDs: [UUID()], tabFolderIDs: [nil])
        #expect(result.byFolder.isEmpty)
        #expect(result.ungrouped == [0])
    }

    /// A tab's `folderID` can point at a folder deleted from another sibling window moments
    /// ago. That tab must be treated as ungrouped, not dropped.
    @Test func partitionTreatsOrphanedFolderIDAsUngrouped() {
        let known = UUID()
        let deleted = UUID()
        let result = TerminalSidebarModel.partition(folderIDs: [known], tabFolderIDs: [deleted, known])
        #expect(result.byFolder[known] == [1])
        #expect(result.byFolder[deleted] == nil)
        #expect(result.ungrouped == [0])
    }

    @Test func partitionWithNoFoldersUngroupsEverything() {
        let result = TerminalSidebarModel.partition(folderIDs: [], tabFolderIDs: [UUID(), nil])
        #expect(result.byFolder.isEmpty)
        #expect(result.ungrouped == [0, 1])
    }

    // MARK: - Auto-delete of emptied folders

    @Test func autoDeleteReturnsFolderThatJustBecameEmpty() {
        let folder = UUID()
        #expect(TerminalSidebarModel.foldersToAutoDelete(previous: [folder: 1], current: [folder: 0]) == [folder])
    }

    @Test func autoDeleteIgnoresFolderCreatedEmpty() {
        let folder = UUID()
        // First sighting while empty ("+ New Folder"), and staying empty.
        #expect(TerminalSidebarModel.foldersToAutoDelete(previous: [:], current: [folder: 0]).isEmpty)
        #expect(TerminalSidebarModel.foldersToAutoDelete(previous: [folder: 0], current: [folder: 0]).isEmpty)
    }

    @Test func autoDeleteIgnoresFolderStillHoldingMembers() {
        let folder = UUID()
        #expect(TerminalSidebarModel.foldersToAutoDelete(previous: [folder: 2], current: [folder: 1]).isEmpty)
    }

    // MARK: - Layout (tab order follows the sidebar)

    private typealias Layout = TerminalSidebarModel.Layout<String>

    @Test func layoutFlattensFoldersBeforeUngroupedInRegistryOrder() {
        let a = UUID()
        let b = UUID()
        let layout = Layout(folderIDs: [b, a], items: [("t0", a), ("t1", nil), ("t2", b), ("t3", a)])
        #expect(layout.flattened == ["t2", "t0", "t3", "t1"])
    }

    @Test func layoutMoveIntoFolderAtIndex() {
        let f = UUID()
        var layout = Layout(folders: [.init(id: f, members: ["a", "b"])], ungrouped: ["c", "d"])
        layout.move("d", to: f, at: 1)
        #expect(layout.folders[0].members == ["a", "d", "b"])
        #expect(layout.ungrouped == ["c"])
    }

    @Test func layoutMoveOutOfFolderToRoot() {
        let f = UUID()
        var layout = Layout(folders: [.init(id: f, members: ["a", "b"])], ungrouped: ["c"])
        layout.move("a", to: nil, at: 0)
        #expect(layout.folders[0].members == ["b"])
        #expect(layout.ungrouped == ["a", "c"])
    }

    @Test func layoutMoveWithNilIndexAppends() {
        let f = UUID()
        var layout = Layout(folders: [.init(id: f, members: ["a"])], ungrouped: ["b", "c"])
        layout.move("b", to: f, at: nil)
        #expect(layout.folders[0].members == ["a", "b"])
    }

    // MARK: - Drop rules

    private typealias Drag = TerminalSidebarModel.DragItem<String>
    private typealias Target = TerminalSidebarModel.DropTarget<String>
    private typealias Action = TerminalSidebarModel.DropAction<String>

    private func resolve(_ drag: Drag, _ target: Target, _ layout: Layout) -> (Action, Target) {
        let result = TerminalSidebarModel.resolveDrop(dragging: drag, onto: target, layout: layout)
        return (result.action, result.indicator)
    }

    @Test func dropLooseTabOnLooseTabGroupsThem() {
        let layout = Layout(folders: [], ungrouped: ["claude", "copilot"])
        let (action, indicator) = resolve(.tab("claude"), .tab("copilot"), layout)
        #expect(action == .group(with: "copilot"))
        #expect(indicator == .tab("copilot"))
    }

    @Test func dropTabOnItselfIsRejected() {
        let layout = Layout(folders: [], ungrouped: ["a"])
        #expect(resolve(.tab("a"), .tab("a"), layout).0 == .none)
    }

    @Test func dropTabOnTabInsideFolderMovesIntoFolderAfterIt() {
        let f = UUID()
        let layout = Layout(folders: [.init(id: f, members: ["a", "b"])], ungrouped: ["c"])
        let (action, indicator) = resolve(.tab("c"), .tab("a"), layout)
        #expect(action == .moveTab(toFolder: f, index: 1))
        #expect(indicator == .folder(f, index: 1))
    }

    @Test func dropTabOnFolderRowAppendsToFolder() {
        let f = UUID()
        let layout = Layout(folders: [.init(id: f, members: ["a"])], ungrouped: ["b"])
        #expect(resolve(.tab("b"), .folder(f, index: nil), layout).0 == .moveTab(toFolder: f, index: nil))
    }

    @Test func dropTabOnItsOwnFolderRowIsNoOp() {
        let f = UUID()
        let layout = Layout(folders: [.init(id: f, members: ["a", "b"])], ungrouped: [])
        #expect(resolve(.tab("a"), .folder(f, index: nil), layout).0 == .none)
    }

    @Test func reorderWithinFolderAdjustsForRemoval() {
        let f = UUID()
        let layout = Layout(folders: [.init(id: f, members: ["a", "b", "c"])], ungrouped: [])
        // Drag "a" to between "b" and "c" (raw index 2) → index 1 after removing "a".
        #expect(resolve(.tab("a"), .folder(f, index: 2), layout).0 == .moveTab(toFolder: f, index: 1))
        // Dropping "a" right where it already is does nothing.
        #expect(resolve(.tab("a"), .folder(f, index: 0), layout).0 == .none)
        #expect(resolve(.tab("a"), .folder(f, index: 1), layout).0 == .none)
    }

    @Test func dropTabBetweenRootRowsUngroupsIt() {
        let f = UUID()
        let layout = Layout(folders: [.init(id: f, members: ["a"])], ungrouped: ["b", "c"])
        // Root children: [f, b, c]; index 2 = between b and c.
        let (action, indicator) = resolve(.tab("a"), .root(index: 2), layout)
        #expect(action == .moveTab(toFolder: nil, index: 1))
        #expect(indicator == .root(index: 2))
    }

    @Test func dropTabInsideFolderBlockAtRootSnapsToTopOfLooseTabs() {
        let f = UUID()
        let g = UUID()
        let layout = Layout(folders: [.init(id: f, members: ["a"]), .init(id: g, members: [])], ungrouped: ["b"])
        let (action, indicator) = resolve(.tab("a"), .root(index: 0), layout)
        #expect(action == .moveTab(toFolder: nil, index: 0))
        #expect(indicator == .root(index: 2))
    }

    @Test func reorderFoldersAtRoot() {
        let f = UUID()
        let g = UUID()
        let h = UUID()
        let layout = Layout(
            folders: [.init(id: f, members: []), .init(id: g, members: []), .init(id: h, members: [])],
            ungrouped: ["a"]
        )
        // Move f to after g (raw 2) → index 1 post-removal.
        #expect(resolve(.folder(f), .root(index: 2), layout).0 == .moveFolder(toIndex: 1))
        // Move h to top.
        #expect(resolve(.folder(h), .root(index: 0), layout).0 == .moveFolder(toIndex: 0))
        // A drop past the folder block snaps to its end.
        let (action, indicator) = resolve(.folder(f), .root(index: 4), layout)
        #expect(action == .moveFolder(toIndex: 2))
        #expect(indicator == .root(index: 3))
    }

    @Test func foldersNeverNest() {
        let f = UUID()
        let g = UUID()
        let layout = Layout(folders: [.init(id: f, members: ["a"]), .init(id: g, members: [])], ungrouped: ["b"])
        #expect(resolve(.folder(f), .folder(g, index: nil), layout).0 == .none)
        #expect(resolve(.folder(f), .folder(g, index: 0), layout).0 == .none)
        #expect(resolve(.folder(f), .tab("b"), layout).0 == .none)
    }
}
