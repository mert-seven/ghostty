import Testing
@testable import Ghostty

@Suite
struct TerminalSidebarDisplayNameTests {
    @Test func explicitOverrideWins() {
        let name = TerminalSidebarDisplayName.resolve(titleOverride: "api", windowTitle: "zsh")
        #expect(name == "api")
    }

    @Test func emptyOverrideFallsBackToWindowTitle() {
        let name = TerminalSidebarDisplayName.resolve(titleOverride: "", windowTitle: "zsh")
        #expect(name == "zsh")
    }

    @Test func nilOverrideFallsBackToWindowTitle() {
        let name = TerminalSidebarDisplayName.resolve(titleOverride: nil, windowTitle: "zsh")
        #expect(name == "zsh")
    }

    @Test func emptyWindowTitleFallsBackToUntitled() {
        let name = TerminalSidebarDisplayName.resolve(titleOverride: nil, windowTitle: "")
        #expect(name == "Untitled")
    }

    @Test func nilEverythingFallsBackToUntitled() {
        let name = TerminalSidebarDisplayName.resolve(titleOverride: nil, windowTitle: nil)
        #expect(name == "Untitled")
    }
}

@Suite
struct TerminalSidebarChildVisibilityTests {
    @Test func singleSurfaceTabHasNoChildren() {
        let tree = SplitTree<MockView>(view: MockView())
        #expect(!TerminalSidebarChildVisibility.shouldShowChildren(surfaceCount: Array(tree).count))
    }

    @Test func splitTabShowsChildren() throws {
        let (tree, _, _) = try SplitTreeTests.makeHorizontalSplit()
        #expect(TerminalSidebarChildVisibility.shouldShowChildren(surfaceCount: Array(tree).count))
    }

    @Test func emptyTreeHasNoChildren() {
        let tree = SplitTree<MockView>()
        #expect(!TerminalSidebarChildVisibility.shouldShowChildren(surfaceCount: Array(tree).count))
    }
}
