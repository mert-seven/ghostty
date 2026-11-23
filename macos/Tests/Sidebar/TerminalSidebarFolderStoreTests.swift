import AppKit
import Testing
@testable import Ghostty

/// Tests for `TerminalSidebarFolderStore`'s mutation methods. These use a detached fake
/// `Controller` (`window` always `nil`), which puts every mutation on the `self == canonical`
/// path (`canonical`'s guard falls back to `self` when there's no tab group to redirect
/// through) — so these exercise the same registry logic a real single-window controller would
/// hit, without constructing a live `NSWindow`/`NSWindowTabGroup`, matching this codebase's
/// existing testing conventions (see TerminalSidebarModelTests.swift's doc comment). The
/// multi-window canonical-redirection/broadcast behavior itself has no unit test coverage here,
/// same as its precedent `TabGroupCloseCoordinator`, which has none either — it's covered by
/// specs/002-sidebar-folders/quickstart.md's sibling-window-consistency manual scenario instead.
@Suite
struct TerminalSidebarFolderStoreTests {
    private final class FakeController: TerminalSidebarFolderStore.Controller {
        lazy var folderStore = TerminalSidebarFolderStore(owner: self, seed: [])
        var window: NSWindow? { nil }
    }

    @Test func createFolderAppendsAnUntitledUncollapsedRecord() {
        let controller = FakeController()
        let id = controller.folderStore.createFolder()
        #expect(controller.folderStore.records.map(\.id) == [id])
        #expect(controller.folderStore.records.first?.title == "Untitled Folder")
        #expect(controller.folderStore.records.first?.isCollapsed == false)
    }

    @Test func createFolderAppendsInCreationOrder() {
        let controller = FakeController()
        let first = controller.folderStore.createFolder()
        let second = controller.folderStore.createFolder()
        #expect(controller.folderStore.records.map(\.id) == [first, second])
    }

    @Test func renameUpdatesOnlyTheMatchingRecord() {
        let controller = FakeController()
        let a = controller.folderStore.createFolder()
        let b = controller.folderStore.createFolder()
        controller.folderStore.rename(b, to: "Work")
        #expect(controller.folderStore.records.first { $0.id == a }?.title == "Untitled Folder")
        #expect(controller.folderStore.records.first { $0.id == b }?.title == "Work")
    }

    @Test func setCollapsedUpdatesOnlyTheMatchingRecord() {
        let controller = FakeController()
        let a = controller.folderStore.createFolder()
        let b = controller.folderStore.createFolder()
        controller.folderStore.setCollapsed(a, true)
        #expect(controller.folderStore.records.first { $0.id == a }?.isCollapsed == true)
        #expect(controller.folderStore.records.first { $0.id == b }?.isCollapsed == false)
    }

    @Test func deleteFolderRemovesOnlyThatRecord() {
        let controller = FakeController()
        let a = controller.folderStore.createFolder()
        let b = controller.folderStore.createFolder()
        controller.folderStore.deleteFolder(a)
        #expect(controller.folderStore.records.map(\.id) == [b])
    }

    @Test func deleteFolderOfUnknownIDIsANoOp() {
        let controller = FakeController()
        let a = controller.folderStore.createFolder()
        controller.folderStore.deleteFolder(UUID())
        #expect(controller.folderStore.records.map(\.id) == [a])
    }

    @Test func moveReordersFolders() {
        let controller = FakeController()
        let a = controller.folderStore.createFolder()
        let b = controller.folderStore.createFolder()
        let c = controller.folderStore.createFolder()
        controller.folderStore.move(c, toIndex: 0)
        #expect(controller.folderStore.records.map(\.id) == [c, a, b])
        controller.folderStore.move(c, toIndex: 99)
        #expect(controller.folderStore.records.map(\.id) == [a, b, c])
    }

    @Test func seedReplacesRecordsDirectly() {
        let controller = FakeController()
        controller.folderStore.createFolder()
        let seeded = [FolderRecord(id: UUID(), title: "Saved", isCollapsed: true)]
        controller.folderStore.seed(with: seeded)
        #expect(controller.folderStore.records == seeded)
    }
}
