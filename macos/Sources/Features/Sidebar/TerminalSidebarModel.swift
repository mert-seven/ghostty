import AppKit
import Combine

/// Derives and publishes the sidebar's row list for one terminal window (one instance per
/// `TerminalController`), projecting existing per-tab/per-pane state into a flat, hierarchical
/// row list. This stores no independent source of truth of its own for tabs/panes — see
/// data-model.md's "Sidebar row" section. The one exception is folders (see
/// `TerminalSidebarFolderStore`), which this model reads but does not own. It also exposes the
/// row-level actions (activate/rename/color/close/folder management) the sidebar views need,
/// each of which forwards directly to the existing APIs those actions already use elsewhere in
/// the app (native tab bar, command palette, etc), or to `folderStore` for folder-specific ones.
final class TerminalSidebarModel: ObservableObject {
    /// A single row in the sidebar: a top-level tab, a nested pane beneath one, or a folder
    /// (also top-level, containing tabs as its own nested rows).
    struct Row: Identifiable, Equatable {
        enum RowID: Hashable {
            case tab(ObjectIdentifier)
            case pane(ObjectIdentifier)
            case folder(UUID)
        }

        enum Kind {
            case tab(controller: TerminalController)
            case pane(surface: Ghostty.SurfaceView, parentTitle: String)
            case folder(id: UUID)
        }

        let id: RowID
        let kind: Kind
        var title: String
        var color: TerminalTabColor
        var isAttentionNeeded: Bool
        var isActive: Bool
        var children: [Row]?
        /// Folder rows only: how many tabs currently belong to this folder. Drives the
        /// empty-folder "drag a tab here" caption.
        var memberCount: Int = 0
        /// Folder rows only: mirrors the folder's persisted collapsed state.
        var isFolderCollapsed: Bool = false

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

        var parentTitle: String? {
            if case .pane(_, let parentTitle) = kind { parentTitle } else { nil }
        }

        static func == (lhs: Row, rhs: Row) -> Bool {
            lhs.id == rhs.id &&
                lhs.title == rhs.title &&
                lhs.color == rhs.color &&
                lhs.isAttentionNeeded == rhs.isAttentionNeeded &&
                lhs.isActive == rhs.isActive &&
                lhs.children == rhs.children &&
                lhs.memberCount == rhs.memberCount &&
                lhs.isFolderCollapsed == rhs.isFolderCollapsed
        }
    }

    /// The current row list: folders first (in creation order), each with nested entries for
    /// their member tabs when expanded, followed by ungrouped tabs — each tab in turn with
    /// nested entries for its panes when that tab is split. Recomputed immediately whenever any
    /// dependency (tab list, title, color, split state, bell, folder registry) changes.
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

    init(host: TerminalController) {
        self.hostController = host
        attach()
    }

    /// (Re)attaches KVO/Combine observation to the host window's current tab group and
    /// refreshes the row list. Safe to call multiple times (e.g. if the window is replaced).
    private func attach() {
        guard let host = hostController else { return }

        hostCancellables.removeAll()
        NotificationCenter.default.publisher(for: Ghostty.Notification.ghosttyPresentTerminal)
            .sink { [weak self] _ in self?.refresh() }
            .store(in: &hostCancellables)
        NotificationCenter.default.publisher(for: NSWindow.didBecomeKeyNotification)
            .sink { [weak self] _ in self?.refresh() }
            .store(in: &hostCancellables)
        host.folderStore.objectWillChange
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

        guard let tabGroup = window?.tabGroup else { return }

        tabGroupWindowsObservation = tabGroup.observe(\.windows, options: [.new]) { [weak self] _, _ in
            self?.resubscribeToSiblings()
            self?.refresh()
        }
        tabGroupSelectionObservation = tabGroup.observe(\.selectedWindow, options: [.new]) { [weak self] _, _ in
            self?.refresh()
        }
    }

    /// Rebuilds the set of Combine subscriptions to every sibling tab's controller/window so
    /// `refresh()` runs again whenever any sibling's title, color, bell, split, or folder
    /// membership changes.
    private func resubscribeToSiblings() {
        siblingCancellables.removeAll()

        for controller in siblingControllers() {
            controller.objectWillChange
                .sink { [weak self] _ in self?.refresh() }
                .store(in: &siblingCancellables)

            if let window = controller.window as? TerminalWindow {
                window.tabColorDidChange
                    .sink { [weak self] _ in self?.refresh() }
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

    /// Recomputes `rows` from current state. Cheap enough to call on every relevant change at
    /// the scale this feature targets (a few dozen tabs, a handful of panes each — see plan.md
    /// Scale/Scope).
    private func refresh() {
        let folders = hostController?.folderStore.records ?? []
        let tabs = siblingControllers().map { ($0, Self.row(for: $0)) }
        rows = Self.groupRows(folders: folders, tabs: tabs)
    }

    /// Partitions tab indices by folder membership: for each folder id (in the order given), the
    /// indices of `tabFolderIDs` belonging to it; then, separately, the indices belonging to no
    /// known folder — either because their `folderID` is `nil`, or because it points at a folder
    /// that no longer exists (e.g. deleted from another window a moment ago; treated as
    /// ungrouped rather than dropped). Expressed over bare indices/ids (no `Row`/
    /// `TerminalController` involved) so this — the only real logic in folder grouping — can be
    /// unit tested directly, mirroring `resolveTabTitle`'s extracted-pure-core pattern above.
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

    /// Assembles the final row list: folders always render first, in registry (creation) order
    /// — regardless of member count — each showing its member tab rows as `children` when
    /// expanded, followed by every ungrouped tab in existing tab order.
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
                children: (record.isCollapsed || members.isEmpty) ? nil : members,
                memberCount: members.count,
                isFolderCollapsed: record.isCollapsed
            )
        }

        let ungrouped = ungroupedIndices.map { tabs[$0].1 }
        return folderRows + ungrouped
    }

    private static func row(for controller: TerminalController) -> Row {
        let window = controller.window
        let color = (window as? TerminalWindow)?.tabColor ?? .none
        let title = resolvedTabTitle(controller: controller, window: window)
        let tabIsActive = isActiveTab(window: window)
        let children: [Row]? = controller.surfaceTree.isSplit
            ? controller.surfaceTree.map { paneRow(for: $0, parentTitle: title, controller: controller, tabIsActive: tabIsActive) }
            : nil

        return Row(
            id: .tab(ObjectIdentifier(controller)),
            kind: .tab(controller: controller),
            title: title,
            color: color,
            isAttentionNeeded: controller.bell,
            isActive: tabIsActive,
            children: children
        )
    }

    private static func paneRow(
        for surface: Ghostty.SurfaceView,
        parentTitle: String,
        controller: TerminalController,
        tabIsActive: Bool
    ) -> Row {
        return Row(
            id: .pane(ObjectIdentifier(surface)),
            kind: .pane(surface: surface, parentTitle: parentTitle),
            title: resolvePaneTitle(liveTitle: surface.title),
            color: .none,
            isAttentionNeeded: surface.bell,
            isActive: tabIsActive && controller.focusedSurface === surface,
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

    /// Pure form of a nested pane row's title fallback (live title, else "Untitled").
    /// Renaming does not apply to panes (see spec.md Assumptions), so there's no override.
    static func resolvePaneTitle(liveTitle: String) -> String {
        liveTitle.isEmpty ? "Untitled" : liveTitle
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

    func firstActiveRowID(in rows: [Row]? = nil) -> Row.ID? {
        Self.findActiveRow(in: rows ?? self.rows)?.id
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

    /// Finds the currently-active row, preferring the active tab's active nested pane (if any)
    /// over the tab row itself. For a folder, this naturally falls through to the folder row
    /// itself when it's collapsed (its active member isn't present in `children` to recurse
    /// into), and to the active member/pane when expanded.
    private static func findActiveRow(in rows: [Row]) -> Row? {
        for row in rows where row.isActive {
            if let children = row.children, let activeChild = children.first(where: { $0.isActive }) {
                return findActiveRow(in: [activeChild]) ?? activeChild
            }
            return row
        }
        return nil
    }

    // MARK: - Row actions

    /// Activates a row: switches to its tab (and, for a nested row, focuses that specific
    /// pane), reusing the same notification the command palette's "Focus: …" entries already
    /// post (see research.md decision #7). Folder rows have no activation behavior of their
    /// own — see `toggleFolderCollapsed`.
    func activate(_ row: Row) {
        switch row.kind {
        case .tab(let controller):
            guard let target = controller.focusedSurface else { return }
            NotificationCenter.default.post(name: Ghostty.Notification.ghosttyPresentTerminal, object: target)
        case .pane(let surface, _):
            NotificationCenter.default.post(name: Ghostty.Notification.ghosttyPresentTerminal, object: surface)
        case .folder:
            return
        }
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
        case .pane:
            return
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
        for controller in siblingControllers() where controller.folderID == folderID {
            controller.folderID = nil
        }
        hostController?.folderStore.deleteFolder(folderID)
    }

    /// Toggles a folder row's collapsed state.
    func toggleFolderCollapsed(_ row: Row) {
        guard let folderID = row.folderID else { return }
        hostController?.folderStore.setCollapsed(folderID, !row.isFolderCollapsed)
    }

    /// Moves a tab into a folder, or ungroups it (`folderID: nil`).
    func moveTab(_ controller: TerminalController, into folderID: UUID?) {
        controller.folderID = folderID
    }

    /// Groups two ungrouped tabs into a newly-created folder — used when a tab is dragged onto
    /// another tab row directly (rather than onto an existing folder row).
    func groupTabs(_ dragged: TerminalController, with target: TerminalController) {
        guard let folderID = hostController?.folderStore.createFolder() else { return }
        dragged.folderID = folderID
        target.folderID = folderID
    }

    /// Returns keyboard focus to the terminal content area, used when the user presses Escape
    /// to leave the sidebar (closes the checklists/ux.md CHK010 gap).
    func focusActiveTerminal() {
        guard let target = hostController?.focusedSurface else { return }
        Ghostty.moveFocus(to: target)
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
