import AppKit
import Combine

/// A user-created folder in the terminal sidebar. Holds no membership list — a tab belongs to
/// a folder when its `TerminalController.folderID` matches this record's `id`. Keeping
/// membership derived (rather than stored here) is what lets an empty, manually-created folder
/// exist without needing a separate reconciliation step against the live tab list.
struct FolderRecord: Codable, Identifiable, Equatable {
    let id: UUID
    var title: String
    var isCollapsed: Bool
}

/// Owns the `[FolderRecord]` registry for one tab group. One instance is lazily created per
/// window (see `TerminalController.folderStore`), but every read/write redirects to whichever
/// window is first in the tab group, so there is exactly one logical registry per tab group no
/// matter which window's store is asked. This mirrors `TabGroupCloseCoordinator`'s
/// delegate-to-first-window idiom (see `TabGroupCloseCoordinator.windowShouldClose`'s
/// `firstController` redirect) rather than inventing a new ownership pattern.
final class TerminalSidebarFolderStore: ObservableObject {
    /// Protocol window controllers must implement to use the store, mirroring
    /// `TabGroupCloseCoordinator.Controller`.
    protocol Controller: AnyObject {
        var folderStore: TerminalSidebarFolderStore { get }
        var window: NSWindow? { get }
    }

    /// The folder registry, in creation order. Always read this on `canonical`, never on a
    /// non-canonical sibling instance directly (both `records` and every mutating method below
    /// already redirect for you).
    @Published private(set) var records: [FolderRecord] = []

    private weak var owner: Controller?
    private var tabGroupWindowsObservation: NSKeyValueObservation?
    private var canonicalSubscription: AnyCancellable?

    init(owner: Controller, seed: [FolderRecord]) {
        self.owner = owner
        self.records = seed
    }

    /// Resolves to the first window's store in the tab group — the single logical owner of this
    /// tab group's registry. Falls back to `self` if there's no tab group (a detached window)
    /// or the owner has already been deallocated.
    private var canonical: TerminalSidebarFolderStore {
        guard let owner, let tabGroup = owner.window?.tabGroup else { return self }
        guard let firstController = tabGroup.windows.first?.windowController as? Controller,
              firstController.folderStore !== self else {
            return self
        }
        return firstController.folderStore.canonical
    }

    /// Applies `body` to the canonical store's records and broadcasts the result to every
    /// sibling window's store so all `TerminalSidebarModel`s in the tab group observe the same
    /// logical state, each via its own `@Published records`.
    private func mutate(_ body: (inout [FolderRecord]) -> Void) {
        let target = canonical
        var updated = target.records
        body(&updated)
        target.records = updated
        target.broadcast()
    }

    /// Mirrors the canonical store's current `records` onto every sibling window's store.
    private func broadcast() {
        guard let tabGroup = owner?.window?.tabGroup else { return }
        for window in tabGroup.windows {
            guard let controller = window.windowController as? Controller,
                  controller.folderStore !== self else { continue }
            controller.folderStore.records = records
        }
    }

    /// Creates a new, initially-empty "Untitled Folder" and returns its id, so callers can
    /// immediately move tabs into it (or, for the "+ New Folder" button, begin renaming it).
    @discardableResult
    func createFolder() -> UUID {
        let record = FolderRecord(id: UUID(), title: "Untitled Folder", isCollapsed: false)
        canonical.mutate { $0.append(record) }
        return record.id
    }

    /// Removes a folder record. Callers must clear `folderID` on any member tabs first —
    /// this store has no membership list to clean up on their behalf.
    func deleteFolder(_ id: UUID) {
        canonical.mutate { $0.removeAll { $0.id == id } }
    }

    func rename(_ id: UUID, to newTitle: String) {
        canonical.mutate { records in
            guard let index = records.firstIndex(where: { $0.id == id }) else { return }
            records[index].title = newTitle
        }
    }

    func setCollapsed(_ id: UUID, _ collapsed: Bool) {
        canonical.mutate { records in
            guard let index = records.firstIndex(where: { $0.id == id }) else { return }
            records[index].isCollapsed = collapsed
        }
    }

    /// Seeds this store's records directly, bypassing canonical redirection. Used exactly once
    /// per window at restore time, before the tab group KVO observation below has had a chance
    /// to run — see `TerminalSidebarModel.attach()`.
    func seed(with seedRecords: [FolderRecord]) {
        records = seedRecords
    }

    /// Starts this store's own KVO observation of the host window's tab group membership, so a
    /// window that joins/leaves a tab group re-resolves `canonical` and re-broadcasts. This is
    /// deliberately independent of `TerminalController.relabelTabs()`/`tabWindowsHash`, which is
    /// an unrelated tab-keyboard-shortcut-relabeling mechanism.
    func startObservingTabGroup() {
        tabGroupWindowsObservation?.invalidate()
        guard let tabGroup = owner?.window?.tabGroup else { return }

        tabGroupWindowsObservation = tabGroup.observe(\.windows, options: [.new]) { [weak self] _, _ in
            self?.canonical.broadcast()
        }
    }

    /// Tears down observation. Must be called from the host window's `windowWillClose`, same
    /// requirement as `TerminalSidebarModel.invalidate()`.
    func invalidate() {
        tabGroupWindowsObservation?.invalidate()
        tabGroupWindowsObservation = nil
    }
}
