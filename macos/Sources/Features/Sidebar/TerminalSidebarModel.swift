import AppKit
import Combine

/// Derives and publishes the sidebar's row list for one terminal window (one instance per
/// `TerminalController`), projecting existing per-tab state into a one-level folder tree:
/// folders first (each holding its member tabs), then ungrouped ("loose") tabs. This stores no
/// independent source of truth of its own for tabs — see data-model.md's "Sidebar row" section.
/// The one exception is folders (see `TerminalSidebarFolderStore`), which this model reads but
/// does not own. It also exposes the row-level actions (activate/rename/color/close/folder
/// management/reordering) the sidebar views need, each of which forwards directly to the
/// existing APIs those actions already use elsewhere in the app, or to `folderStore`.
///
/// Split panes are intentionally *not* rows (see spec.md Clarifications 2026-11-23): a split
/// tab is one row with an `isSplit` indicator, so only real folders ever show a disclosure arrow.
final class TerminalSidebarModel: ObservableObject {
    /// A single row in the sidebar: a tab, or a folder containing tabs as its `children`.
    struct Row: Identifiable, Equatable {
        enum RowID: Hashable {
            case tab(ObjectIdentifier)
            case folder(UUID)
        }

        enum Kind {
            case tab(controller: TerminalController)
            case folder(id: UUID)
        }

        let id: RowID
        let kind: Kind
        var title: String
        var color: TerminalTabColor
        var isAttentionNeeded: Bool
        var isActive: Bool
        /// Tab rows only: whether this tab is split into multiple panes.
        var isSplit: Bool = false
        /// Folder rows only: member tab rows, always populated regardless of collapsed state
        /// (the outline view itself hides them when collapsed). `nil` for tab rows.
        var children: [Row]?
        /// Folder rows only: mirrors the folder's persisted collapsed state.
        var isFolderCollapsed: Bool = false

        var memberCount: Int { children?.count ?? 0 }

        var isTab: Bool {
            if case .tab = kind { true } else { false }
        }

        var isFolder: Bool {
            if case .folder = kind { true } else { false }
        }

        var folderID: UUID? {
            if case .folder(let id) = kind { id } else { nil }
        }

        var controller: TerminalController? {
            if case .tab(let controller) = kind { controller } else { nil }
        }

        static func == (lhs: Row, rhs: Row) -> Bool {
            lhs.id == rhs.id &&
                lhs.title == rhs.title &&
                lhs.color == rhs.color &&
                lhs.isAttentionNeeded == rhs.isAttentionNeeded &&
                lhs.isActive == rhs.isActive &&
                lhs.isSplit == rhs.isSplit &&
                lhs.children == rhs.children &&
                lhs.isFolderCollapsed == rhs.isFolderCollapsed
        }
    }

    /// The current row list: folders first (in registry order), each with its member tabs as
    /// `children`, followed by ungrouped tabs in tab order.
    @Published private(set) var rows: [Row] = []

    /// The tab whose window hosts this sidebar.
    private weak var hostController: TerminalController?

    /// Cancellables tied to the host window itself (not the current sibling list), set up once.
    private var hostCancellables: Set<AnyCancellable> = []

    /// Cancellables for the currently-observed sibling controllers/windows. Rebuilt whenever
    /// the tab group's window list changes.
    private var siblingCancellables: Set<AnyCancellable> = []

    /// KVO observation of the host window's tab group membership (tabs opened/closed/reordered).
    private var tabGroupWindowsObservation: NSKeyValueObservation?

    /// KVO observation of which tab is currently selected within the tab group.
    private var tabGroupSelectionObservation: NSKeyValueObservation?

    /// The tab group the two observations above are attached to. A window's `tabGroup`
    /// object changes after creation (a new tab joins its parent's group a moment after its
    /// window is built), so `refresh()` re-checks this every time — see
    /// `ensureCurrentTabGroup()`.
    private weak var observedTabGroup: NSWindowTabGroup?

    /// Whether a coalesced `refresh()` is already queued (see `setNeedsRefresh`).
    private var refreshScheduled = false

    /// Set while `applyTabOrder` is removing/re-adding windows, so the transient tab-group
    /// churn it causes doesn't trigger refreshes (or auto-deletes) mid-reorder.
    private var isReorderingTabs = false

    /// Each folder's member count as of the previous `refresh()`, used to detect a folder that
    /// just became empty (see `scheduleAutoDeleteCheck`).
    private var previousMemberCounts: [UUID: Int] = [:]

    /// Set once the app begins terminating, so windows tearing down during quit never
    /// auto-delete folders that should be restored on next launch.
    private static var appIsTerminating = false
    private static let terminationObserver: NSObjectProtocol = NotificationCenter.default.addObserver(
        forName: NSApplication.willTerminateNotification,
        object: nil,
        queue: .main
    ) { _ in
        TerminalSidebarModel.appIsTerminating = true
    }

    init(host: TerminalController) {
        self.hostController = host
        _ = Self.terminationObserver
        attach()
    }

    /// (Re)attaches KVO/Combine observation to the host window's current tab group and
    /// refreshes the row list. Safe to call multiple times (e.g. if the window is replaced).
    private func attach() {
        guard let host = hostController else { return }

        hostCancellables.removeAll()
        NotificationCenter.default.publisher(for: Ghostty.Notification.ghosttyPresentTerminal)
            .sink { [weak self] _ in self?.setNeedsRefresh() }
            .store(in: &hostCancellables)
        NotificationCenter.default.publisher(for: NSWindow.didBecomeKeyNotification)
            .sink { [weak self] _ in self?.setNeedsRefresh() }
            .store(in: &hostCancellables)
        host.folderStore.didChange
            .sink { [weak self] _ in self?.refresh() }
            .store(in: &hostCancellables)

        host.folderStore.startObservingTabGroup()
        resubscribeToTabGroup(window: host.window)
        resubscribeToSiblings()
        refresh()
    }

    /// Re-establishes KVO observation of the host window's tab group (its window list and
    /// which window is currently selected).
    private func resubscribeToTabGroup(window: NSWindow?) {
        tabGroupWindowsObservation?.invalidate()
        tabGroupSelectionObservation?.invalidate()
        tabGroupWindowsObservation = nil
        tabGroupSelectionObservation = nil
        observedTabGroup = window?.tabGroup

        guard let tabGroup = window?.tabGroup else { return }

        tabGroupWindowsObservation = tabGroup.observe(\.windows, options: [.new]) { [weak self] _, _ in
            guard let self, !self.isReorderingTabs else { return }
            self.resubscribeToSiblings()
            self.setNeedsRefresh()
        }
        tabGroupSelectionObservation = tabGroup.observe(\.selectedWindow, options: [.new]) { [weak self] _, _ in
            guard let self, !self.isReorderingTabs else { return }
            self.setNeedsRefresh()
        }
    }

    /// Rebuilds the set of Combine subscriptions to every sibling tab's controller/window so
    /// `refresh()` runs again whenever any sibling's title, color, bell, split, or folder
    /// membership changes.
    private func resubscribeToSiblings() {
        siblingCancellables.removeAll()

        for controller in siblingControllers() {
            // `objectWillChange` fires from `willSet` — *before* e.g. `folderID` is actually
            // stored — so re-reading synchronously here would see stale values. Coalesce onto
            // the next main-queue turn instead (see `setNeedsRefresh`).
            controller.objectWillChange
                .sink { [weak self] _ in self?.setNeedsRefresh() }
                .store(in: &siblingCancellables)

            if let window = controller.window as? TerminalWindow {
                window.tabColorDidChange
                    .sink { [weak self] _ in self?.setNeedsRefresh() }
                    .store(in: &siblingCancellables)
            }
        }
    }

    /// The tab controllers to list, in tab order. Falls back to just the host controller if
    /// this window somehow has no tab group (e.g. a single detached window), and to every open
    /// terminal controller if even the host controller is unavailable (should not normally
    /// happen), per research.md decision #2.
    private func siblingControllers() -> [TerminalController] {
        guard let host = hostController else { return TerminalController.all }
        guard let tabGroup = host.window?.tabGroup else { return [host] }
        let controllers = tabGroup.windows.compactMap { $0.windowController as? TerminalController }
        return controllers.isEmpty ? [host] : controllers
    }

    /// Re-attaches observation if the host window has moved to a different tab group since we
    /// last looked (e.g. a new tab that just joined its parent's tabs), and makes the folder
    /// store sync its registry with that group. Without this, a new tab's sidebar watched a
    /// stale one-window group and showed no folders.
    private func ensureCurrentTabGroup() {
        guard let host = hostController else { return }
        if host.window?.tabGroup !== observedTabGroup {
            resubscribeToTabGroup(window: host.window)
            resubscribeToSiblings()
        }
        host.folderStore.reconcileWithTabGroup()
    }

    /// Queues a single `refresh()` on the next main-queue turn, coalescing bursts of change
    /// notifications (and letting `willSet`-based publishers finish storing their new value).
    private func setNeedsRefresh() {
        guard !refreshScheduled else { return }
        refreshScheduled = true
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            self.refreshScheduled = false
            self.refresh()
        }
    }

    /// Recomputes `rows` from current state. Cheap enough to call on every relevant change at
    /// the scale this feature targets (a few dozen tabs — see plan.md Scale/Scope).
    private func refresh() {
        guard !isReorderingTabs else { return }
        ensureCurrentTabGroup()
        let folders = hostController?.folderStore.records ?? []
        let tabs = siblingControllers().map { ($0, Self.row(for: $0)) }
        let newRows = Self.groupRows(folders: folders, tabs: tabs)

        let currentCounts = Dictionary(uniqueKeysWithValues: newRows.compactMap { row in
            row.folderID.map { ($0, row.memberCount) }
        })
        let emptied = Self.foldersToAutoDelete(previous: previousMemberCounts, current: currentCounts)
        if !emptied.isEmpty {
            scheduleAutoDeleteCheck(emptied)
        }
        previousMemberCounts = currentCounts

        if newRows != rows {
            rows = newRows
        }
    }

    // MARK: - Pure grouping/layout logic (unit tested)

    /// Partitions tab indices by folder membership: for each folder id (in the order given), the
    /// indices of `tabFolderIDs` belonging to it; then, separately, the indices belonging to no
    /// known folder — either because their `folderID` is `nil`, or because it points at a folder
    /// that no longer exists (e.g. deleted from another window a moment ago; treated as
    /// ungrouped rather than dropped).
    static func partition(folderIDs: [UUID], tabFolderIDs: [UUID?]) -> (byFolder: [UUID: [Int]], ungrouped: [Int]) {
        let known = Set(folderIDs)
        var byFolder: [UUID: [Int]] = [:]
        var ungrouped: [Int] = []

        for (index, folderID) in tabFolderIDs.enumerated() {
            if let folderID, known.contains(folderID) {
                byFolder[folderID, default: []].append(index)
            } else {
                ungrouped.append(index)
            }
        }

        return (byFolder, ungrouped)
    }

    /// Folders whose member count went from >0 to 0 (or that vanished from `current` while
    /// non-empty is *not* counted — a deleted folder has nothing left to delete). Folders that
    /// were created empty and have never had members are never returned.
    static func foldersToAutoDelete(previous: [UUID: Int], current: [UUID: Int]) -> [UUID] {
        current.compactMap { id, count in
            guard count == 0, let before = previous[id], before > 0 else { return nil }
            return id
        }
    }

    /// The one-level sidebar layout over arbitrary item identities: folders (in registry order)
    /// each holding member items, then ungrouped items. Flattening it gives the order the tab
    /// group's windows should be in so that Cmd+1…9 / next-tab follow what the sidebar shows.
    struct Layout<Item: Equatable>: Equatable {
        struct Folder: Equatable {
            let id: UUID
            var members: [Item]
        }

        var folders: [Folder]
        var ungrouped: [Item]

        init(folders: [Folder], ungrouped: [Item]) {
            self.folders = folders
            self.ungrouped = ungrouped
        }

        init(folderIDs: [UUID], items: [(Item, UUID?)]) {
            let (byFolder, ungroupedIndices) = TerminalSidebarModel.partition(
                folderIDs: folderIDs,
                tabFolderIDs: items.map(\.1)
            )
            self.folders = folderIDs.map { id in
                Folder(id: id, members: (byFolder[id] ?? []).map { items[$0].0 })
            }
            self.ungrouped = ungroupedIndices.map { items[$0].0 }
        }

        var flattened: [Item] {
            folders.flatMap(\.members) + ungrouped
        }

        /// The folder `item` currently belongs to (`nil` if ungrouped or absent).
        func folder(of item: Item) -> UUID? {
            folders.first { $0.members.contains(item) }?.id
        }

        /// `item`'s index within its current group (a folder or the ungrouped list).
        func index(of item: Item) -> Int? {
            if let folderID = folder(of: item),
               let folder = folders.first(where: { $0.id == folderID }) {
                return folder.members.firstIndex(of: item)
            }
            return ungrouped.firstIndex(of: item)
        }

        func members(of folderID: UUID?) -> [Item] {
            guard let folderID else { return ungrouped }
            return folders.first { $0.id == folderID }?.members ?? []
        }

        /// Removes `item` from wherever it is, then inserts it into `folderID` (`nil` =
        /// ungrouped) at `index` (clamped; `nil` = end). `index` is interpreted *after* removal.
        mutating func move(_ item: Item, to folderID: UUID?, at index: Int?) {
            for i in folders.indices {
                folders[i].members.removeAll { $0 == item }
            }
            ungrouped.removeAll { $0 == item }

            func insert(into list: inout [Item]) {
                let position = min(max(index ?? list.count, 0), list.count)
                list.insert(item, at: position)
            }

            if let folderID, let i = folders.firstIndex(where: { $0.id == folderID }) {
                insert(into: &folders[i].members)
            } else {
                insert(into: &ungrouped)
            }
        }
    }

    /// What the user is dragging in the sidebar.
    enum DragItem<Item: Hashable>: Equatable {
        case tab(Item)
        case folder(UUID)
    }

    /// Where the outline view proposes to drop: between rows at the root (`index` into
    /// `folders + ungrouped`), inside/onto a folder (`index == nil` means ON the folder row), or
    /// ON a tab row.
    enum DropTarget<Item: Hashable>: Equatable {
        case root(index: Int)
        case folder(UUID, index: Int?)
        case tab(Item)
    }

    /// The model-level effect of a drop. Indices are in post-removal coordinates, ready to pass
    /// to `Layout.move` / `TerminalSidebarFolderStore.move`.
    enum DropAction<Item: Hashable>: Equatable {
        case none
        /// Group the dragged tab with this (loose) target tab into a brand-new folder.
        case group(with: Item)
        case moveTab(toFolder: UUID?, index: Int?)
        case moveFolder(toIndex: Int)
    }

    /// Resolves a proposed drop into an action plus the (possibly retargeted) place the outline
    /// view should draw its drop indicator, implementing the drop-rule table from the plan:
    /// - tab ON loose tab → new folder; tab ON tab-in-folder → into that folder after it;
    /// - tab ON/inside folder → into that folder; tab between root rows → ungroup + reorder;
    /// - folder between root rows → reorder folders; folders never nest; self-drops are no-ops.
    static func resolveDrop<Item: Hashable>(
        dragging dragged: DragItem<Item>,
        onto target: DropTarget<Item>,
        layout: Layout<Item>
    ) -> (action: DropAction<Item>, indicator: DropTarget<Item>) {
        let none: (DropAction<Item>, DropTarget<Item>) = (.none, target)
        let folderCount = layout.folders.count

        switch dragged {
        case .folder(let draggedID):
            guard case .root(let rawIndex) = target else { return none }
            // Folders are pinned above loose tabs, so any root drop past the folder block
            // snaps to the end of the folder block.
            let clamped = min(rawIndex, folderCount)
            guard let current = layout.folders.firstIndex(where: { $0.id == draggedID }) else { return none }
            let adjusted = current < clamped ? clamped - 1 : clamped
            guard adjusted != current else { return (.none, .root(index: clamped)) }
            return (.moveFolder(toIndex: adjusted), .root(index: clamped))

        case .tab(let draggedTab):
            let currentFolder = layout.folder(of: draggedTab)
            let currentIndex = layout.index(of: draggedTab)

            /// Converts a raw (pre-removal) index within `folderID`'s list into a post-removal one.
            func adjusted(_ raw: Int, in folderID: UUID?) -> Int {
                if currentFolder == folderID, let currentIndex, currentIndex < raw {
                    return raw - 1
                }
                return raw
            }

            func isNoOp(_ folderID: UUID?, _ index: Int?) -> Bool {
                guard currentFolder == folderID, let currentIndex else { return false }
                let members = layout.members(of: folderID)
                let finalIndex = index ?? (members.count - 1)
                return finalIndex == currentIndex
            }

            switch target {
            case .tab(let targetTab):
                guard targetTab != draggedTab else { return none }
                if let targetFolder = layout.folder(of: targetTab) {
                    // ON a tab inside a folder: place right after it in that folder.
                    guard let targetIndex = layout.members(of: targetFolder).firstIndex(of: targetTab) else { return none }
                    let raw = targetIndex + 1
                    let index = adjusted(raw, in: targetFolder)
                    if isNoOp(targetFolder, index) { return (.none, .folder(targetFolder, index: raw)) }
                    return (.moveTab(toFolder: targetFolder, index: index), .folder(targetFolder, index: raw))
                }
                return (.group(with: targetTab), .tab(targetTab))

            case .folder(let folderID, let rawIndex):
                // Dropping ON the folder a tab already belongs to is a no-op (spec Edge Cases).
                if rawIndex == nil, currentFolder == folderID { return none }
                let index = rawIndex.map { adjusted($0, in: folderID) }
                if isNoOp(folderID, index) { return none }
                return (.moveTab(toFolder: folderID, index: index), target)

            case .root(let rawIndex):
                // Root children are `folders + ungrouped`; a drop inside the folder block
                // snaps to the top of the loose area.
                let looseRaw = max(rawIndex - folderCount, 0)
                let indicator = DropTarget<Item>.root(index: folderCount + looseRaw)
                let index = adjusted(looseRaw, in: nil)
                if isNoOp(nil, index) { return (.none, indicator) }
                return (.moveTab(toFolder: nil, index: index), indicator)
            }
        }
    }

    /// Assembles the final row list: folders always render first, in registry order —
    /// regardless of member count — each with its member tab rows as `children`, followed by
    /// every ungrouped tab in existing tab order.
    static func groupRows(folders: [FolderRecord], tabs: [(TerminalController, Row)]) -> [Row] {
        let (byFolder, ungroupedIndices) = partition(
            folderIDs: folders.map(\.id),
            tabFolderIDs: tabs.map { $0.0.folderID }
        )

        let folderRows = folders.map { record -> Row in
            let members = (byFolder[record.id] ?? []).map { tabs[$0].1 }
            return Row(
                id: .folder(record.id),
                kind: .folder(id: record.id),
                title: record.title,
                color: .none,
                isAttentionNeeded: members.contains { $0.isAttentionNeeded },
                isActive: members.contains { $0.isActive },
                children: members,
                isFolderCollapsed: record.isCollapsed
            )
        }

        let ungrouped = ungroupedIndices.map { tabs[$0].1 }
        return folderRows + ungrouped
    }

    private static func row(for controller: TerminalController) -> Row {
        let window = controller.window
        return Row(
            id: .tab(ObjectIdentifier(controller)),
            kind: .tab(controller: controller),
            title: resolvedTabTitle(controller: controller, window: window),
            color: (window as? TerminalWindow)?.tabColor ?? .none,
            isAttentionNeeded: controller.bell,
            isActive: isActiveTab(window: window),
            isSplit: controller.surfaceTree.isSplit,
            children: nil
        )
    }

    /// Title precedence: custom override (if set/non-empty) wins, else the live title, else
    /// "Untitled" — identical to the existing logic in `TerminalCommandPalette.jumpOptions`.
    private static func resolvedTabTitle(controller: TerminalController, window: NSWindow?) -> String {
        resolveTabTitle(
            titleOverride: controller.titleOverride,
            liveTitle: controller.focusedSurface?.title,
            windowTitle: window?.title
        )
    }

    /// Pure form of the tab title precedence rule (no live controller/window required),
    /// exposed so it can be unit tested directly. See CHK001 in checklists/ux.md: this also
    /// covers a tab whose live title is still empty (not just an explicitly-cleared custom
    /// title), by falling all the way through to "Untitled".
    static func resolveTabTitle(titleOverride: String?, liveTitle: String?, windowTitle: String?) -> String {
        if let titleOverride, !titleOverride.isEmpty {
            return titleOverride
        }

        let live = liveTitle ?? ""
        let terminalTitle = live.isEmpty ? (windowTitle ?? "") : live
        return terminalTitle.isEmpty ? "Untitled" : terminalTitle
    }

    /// Whether `window` is the currently selected tab within its tab group (or the only tab,
    /// if there is no tab group at all).
    private static func isActiveTab(window: NSWindow?) -> Bool {
        guard let window else { return false }
        guard let tabGroup = window.tabGroup else { return true }
        return tabGroup.selectedWindow === window
    }

    // MARK: - Row lookup

    func row(withID id: Row.ID) -> Row? {
        Self.findRow(withID: id, in: rows)
    }

    func containsRow(withID id: Row.ID?, in rows: [Row]? = nil) -> Bool {
        guard let id else { return false }
        return Self.findRow(withID: id, in: rows ?? self.rows) != nil
    }

    /// The active tab's row id (the tab itself, never its folder).
    func activeTabRowID() -> Row.ID? {
        for row in rows {
            if row.isTab, row.isActive { return row.id }
            if let active = row.children?.first(where: { $0.isActive }) { return active.id }
        }
        return nil
    }

    /// The sidebar's current layout over row identities (used by the view to resolve drops).
    func rowLayout() -> Layout<ObjectIdentifier> {
        var folders: [Layout<ObjectIdentifier>.Folder] = []
        var ungrouped: [ObjectIdentifier] = []
        for row in rows {
            switch row.kind {
            case .folder(let id):
                let members = (row.children ?? []).compactMap { row in row.controller.map { ObjectIdentifier($0) } }
                folders.append(.init(id: id, members: members))
            case .tab(let controller):
                ungrouped.append(ObjectIdentifier(controller))
            }
        }
        return Layout(folders: folders, ungrouped: ungrouped)
    }

    /// Every folder (id, title), in registry order — for the "Move to Folder" menu.
    var folders: [(id: UUID, title: String)] {
        rows.compactMap { row in row.folderID.map { ($0, row.title) } }
    }

    private static func findRow(withID id: Row.ID, in rows: [Row]) -> Row? {
        for row in rows {
            if row.id == id { return row }
            if let children = row.children, let found = findRow(withID: id, in: children) {
                return found
            }
        }
        return nil
    }

    // MARK: - Row actions

    /// Activates a tab row by switching to it, reusing the same notification the command
    /// palette's "Focus: …" entries already post (see research.md decision #7). Folder rows
    /// have no activation behavior of their own — see `setFolderCollapsed`.
    func activate(_ row: Row) {
        guard case .tab(let controller) = row.kind, let target = controller.focusedSurface else { return }
        NotificationCenter.default.post(name: Ghostty.Notification.ghosttyPresentTerminal, object: target)
    }

    /// Sets or clears a tab row's custom title, or renames a folder row. An empty/whitespace-only
    /// value clears a tab's title override, reverting the row to the live shell-reported title
    /// (FR-005); for a folder, an empty/whitespace-only value is ignored and the existing title
    /// is kept, since a folder has no "live" fallback title to revert to.
    func rename(_ row: Row, to newTitle: String?) {
        let trimmed = newTitle?.trimmingCharacters(in: .whitespacesAndNewlines)
        switch row.kind {
        case .tab(let controller):
            controller.titleOverride = (trimmed?.isEmpty ?? true) ? nil : trimmed
        case .folder(let id):
            guard let trimmed, !trimmed.isEmpty else { return }
            hostController?.folderStore.rename(id, to: trimmed)
        }
    }

    /// Assigns (or clears, via `.none`) a tab row's color.
    func setColor(_ row: Row, to color: TerminalTabColor) {
        guard case .tab(let controller) = row.kind else { return }
        (controller.window as? TerminalWindow)?.tabColor = color
    }

    /// Closes a tab row's tab through Ghostty's existing close-tab path (including any
    /// existing confirmation prompt for a running process) — satisfies FR-019.
    func close(_ row: Row) {
        guard case .tab(let controller) = row.kind else { return }
        controller.closeTab(nil)
    }

    /// Creates a new, initially-empty folder and returns its id.
    @discardableResult
    func createFolder() -> UUID? {
        hostController?.folderStore.createFolder()
    }

    /// Deletes a folder row, ungrouping (never closing) its member tabs first.
    func deleteFolder(_ row: Row) {
        guard let folderID = row.folderID else { return }
        deleteFolder(id: folderID)
    }

    private func deleteFolder(id folderID: UUID) {
        for controller in siblingControllers() where controller.folderID == folderID {
            controller.folderID = nil
        }
        hostController?.folderStore.deleteFolder(folderID)
        applyTabOrder(currentLayout().flattened)
        refresh()
    }

    func setFolderCollapsed(_ folderID: UUID, _ collapsed: Bool) {
        guard let store = hostController?.folderStore,
              store.records.first(where: { $0.id == folderID })?.isCollapsed != collapsed else { return }
        store.setCollapsed(folderID, collapsed)
    }

    /// Moves a tab into `folderID` (`nil` = ungrouped) at `index` within that group (post-removal
    /// coordinates, `nil` = end), then reorders the tab group so tab order matches the sidebar.
    func moveTab(_ controller: TerminalController, into folderID: UUID?, at index: Int? = nil) {
        var layout = currentLayout()
        layout.move(controller, to: folderID, at: index)
        controller.folderID = folderID
        applyTabOrder(layout.flattened)
        refresh()
    }

    /// Groups two tabs into a newly-created "Untitled Folder" — used when a tab is dragged onto
    /// another loose tab row. The target keeps its place; the dragged tab lands right after it.
    /// Returns the new folder's id so the view can immediately start renaming it.
    @discardableResult
    func groupTabs(_ dragged: TerminalController, with target: TerminalController) -> UUID? {
        guard let folderID = hostController?.folderStore.createFolder() else { return nil }
        var layout = currentLayout()
        layout.move(target, to: folderID, at: nil)
        layout.move(dragged, to: folderID, at: nil)
        target.folderID = folderID
        dragged.folderID = folderID
        applyTabOrder(layout.flattened)
        refresh()
        return folderID
    }

    /// Moves a folder to `index` in registry order (post-removal coordinates).
    func moveFolder(_ folderID: UUID, to index: Int) {
        hostController?.folderStore.move(folderID, toIndex: index)
        applyTabOrder(currentLayout().flattened)
        refresh()
    }

    /// Re-applies the sidebar's order to the tab group (e.g. after a new tab inherited its
    /// parent's folder but was placed elsewhere by `window-new-tab-position`).
    func syncTabOrder() {
        applyTabOrder(currentLayout().flattened)
        refresh()
    }

    /// Returns keyboard focus to the terminal content area, used when the user presses Escape
    /// to leave the sidebar (closes the checklists/ux.md CHK010 gap).
    func focusActiveTerminal() {
        guard let target = hostController?.focusedSurface else { return }
        Ghostty.moveFocus(to: target)
    }

    // MARK: - Tab order / auto-delete plumbing

    private func currentLayout() -> Layout<TerminalController> {
        let folderIDs = hostController?.folderStore.records.map(\.id) ?? []
        return Layout(folderIDs: folderIDs, items: siblingControllers().map { ($0, $0.folderID) })
    }

    /// Reorders the tab group's windows to `desired`, using the same remove + re-add sequence
    /// as `TerminalController.onMoveTab`. Only windows that are out of place are touched, and
    /// the previously-selected tab stays selected.
    private func applyTabOrder(_ desired: [TerminalController]) {
        guard let tabGroup = hostController?.window?.tabGroup else { return }
        let desiredWindows = desired.compactMap(\.window)
        guard desiredWindows.count == tabGroup.windows.count,
              desiredWindows != tabGroup.windows else { return }

        let selected = tabGroup.selectedWindow
        isReorderingTabs = true
        NSAnimationContext.beginGrouping()
        NSAnimationContext.current.duration = 0
        for (index, window) in desiredWindows.enumerated() {
            let current = tabGroup.windows
            guard index < current.count, current[index] !== window else { continue }
            tabGroup.removeWindow(window)
            let remaining = tabGroup.windows
            if index == 0 {
                _ = remaining.first?.addTabbedWindowSafely(window, ordered: .below)
            } else {
                _ = remaining[index - 1].addTabbedWindowSafely(window, ordered: .above)
            }
        }
        NSAnimationContext.endGrouping()
        selected?.makeKey()
        isReorderingTabs = false

        // The tab group's window list KVO was ignored while reordering; resubscribe once now.
        resubscribeToSiblings()
    }

    /// A folder just lost its last member (closed, dragged out, or torn off into another
    /// window). Re-check on the next main-queue turn — after any transient tab-group churn has
    /// settled — and delete it if it's still empty. Folders created empty via "+ New Folder"
    /// never trigger this (see `foldersToAutoDelete`).
    private func scheduleAutoDeleteCheck(_ candidates: [UUID]) {
        DispatchQueue.main.async { [weak self] in
            guard let self, !Self.appIsTerminating, !self.isReorderingTabs else { return }
            let layout = self.currentLayout()
            for folder in layout.folders where candidates.contains(folder.id) && folder.members.isEmpty {
                self.hostController?.folderStore.deleteFolder(folder.id)
            }
        }
    }

    /// Tears down observation and drops `rows`. Must be called from the host window's
    /// `windowWillClose` (see `TerminalController.windowWillClose`): `rows` holds a strong
    /// reference back to the host `TerminalController` itself (as one of its own tab-group
    /// siblings), and this model is in turn owned by that same controller, so without this the
    /// pair would retain each other forever instead of deallocating when the window closes.
    func invalidate() {
        hostCancellables.removeAll()
        siblingCancellables.removeAll()
        tabGroupWindowsObservation?.invalidate()
        tabGroupWindowsObservation = nil
        tabGroupSelectionObservation?.invalidate()
        tabGroupSelectionObservation = nil
        rows = []
    }
}
