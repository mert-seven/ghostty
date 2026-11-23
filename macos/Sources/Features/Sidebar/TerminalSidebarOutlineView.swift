import AppKit
import Combine
import SwiftUI
import UniformTypeIdentifiers

/// The sidebar's row list, as an AppKit `NSOutlineView` (source-list style) wrapped for SwiftUI.
///
/// This replaces the earlier SwiftUI `List(children:)`: `List(.sidebar)` is backed by
/// `NSTableView`, which claims the mouse-down for row selection before SwiftUI's drag gesture
/// sees it, so click-hold-drag was unreliable and between-row reordering was impossible.
/// `NSOutlineView` has native, Finder-style drag-and-drop (drop lines, drop-on-folder
/// highlighting, retargeting), which is what the one-level folder tree needs. All decisions
/// about what a drop *means* live in `TerminalSidebarModel.resolveDrop` (unit tested); this
/// file only translates between AppKit and that model.
struct TerminalSidebarOutlineView: NSViewRepresentable {
    @ObservedObject var model: TerminalSidebarModel

    /// Set by the host view to request that a folder's title enter inline-rename as soon as its
    /// row exists (e.g. right after "+ New Folder"). Cleared once handled.
    @Binding var pendingRenameFolderID: UUID?

    func makeCoordinator() -> Coordinator {
        Coordinator(model: model)
    }

    func makeNSView(context: Context) -> NSScrollView {
        let outline = SidebarOutlineView()
        outline.headerView = nil
        outline.style = .sourceList
        outline.rowSizeStyle = .default
        outline.floatsGroupRows = false
        outline.indentationPerLevel = 14
        outline.autoresizesOutlineColumn = false
        outline.allowsMultipleSelection = false
        outline.allowsEmptySelection = true
        outline.focusRingType = .none

        let column = NSTableColumn(identifier: .init("main"))
        column.resizingMask = .autoresizingMask
        outline.addTableColumn(column)
        outline.outlineTableColumn = column
        outline.columnAutoresizingStyle = .firstColumnOnlyAutoresizingStyle

        outline.registerForDraggedTypes([.ghosttyTerminalTabId, .ghosttySidebarFolderId])
        // Drags stay inside the sidebar: dropping a row anywhere else (the terminal, another
        // app, the desktop) does nothing — never a new window or a split.
        outline.setDraggingSourceOperationMask(.move, forLocal: true)
        outline.setDraggingSourceOperationMask([], forLocal: false)
        outline.draggingDestinationFeedbackStyle = .sourceList

        let coordinator = context.coordinator
        outline.dataSource = coordinator
        outline.delegate = coordinator
        outline.target = coordinator
        outline.action = #selector(Coordinator.handleClick(_:))
        outline.doubleAction = #selector(Coordinator.handleDoubleClick(_:))
        outline.keyHandler = { [weak coordinator] event in coordinator?.handleKey(event) ?? false }

        let menu = NSMenu()
        menu.delegate = coordinator
        outline.menu = menu

        let scroll = NSScrollView()
        scroll.documentView = outline
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true
        scroll.drawsBackground = false

        coordinator.outlineView = outline
        coordinator.apply(rows: model.rows)
        return scroll
    }

    func updateNSView(_ nsView: NSScrollView, context: Context) {
        let coordinator = context.coordinator
        coordinator.model = model
        coordinator.apply(rows: model.rows)
        if let folderID = pendingRenameFolderID {
            DispatchQueue.main.async {
                coordinator.beginRename(id: .folder(folderID))
                pendingRenameFolderID = nil
            }
        }
    }

    // MARK: - Coordinator

    final class Coordinator: NSObject, NSOutlineViewDataSource, NSOutlineViewDelegate, NSMenuDelegate,
        NSTextFieldDelegate {
        typealias Row = TerminalSidebarModel.Row

        /// `NSOutlineView` identifies items by object identity, so each row id gets one stable
        /// box for as long as it exists.
        final class Item: NSObject {
            let id: Row.ID
            init(id: Row.ID) { self.id = id }
        }

        var model: TerminalSidebarModel
        weak var outlineView: SidebarOutlineView?

        private var rows: [Row] = []
        private var items: [Row.ID: Item] = [:]

        /// Suppresses expand/collapse/selection delegate callbacks while we sync the outline
        /// view to the model, so programmatic changes don't write back into the model.
        private var isSyncing = false

        /// The row currently being renamed inline, if any. While set, structural reloads are
        /// deferred (a reload would tear down the field mid-edit).
        private var renamingID: Row.ID?
        private var renameCancelled = false
        private var pendingRows: [Row]?

        /// The last active tab we selected, so we only move the selection when the *active
        /// tab* changes — not on every refresh (which would fight arrow-key navigation).
        private var lastActiveID: Row.ID?

        init(model: TerminalSidebarModel) {
            self.model = model
        }

        private func item(for id: Row.ID) -> Item {
            if let existing = items[id] { return existing }
            let created = Item(id: id)
            items[id] = created
            return created
        }

        /// Looks rows up in the coordinator's own `rows` snapshot, never `model.rows` directly:
        /// the outline view's cached tree shape matches the snapshot last passed to `apply`,
        /// and `model.rows` can be newer (e.g. while a reload is deferred during a rename).
        /// Mixing the two could hand `NSOutlineView` child counts that disagree with its cache.
        private func row(for item: Any?) -> Row? {
            guard let item = item as? Item else { return nil }
            return Self.find(item.id, in: rows)
        }

        private static func find(_ id: Row.ID, in rows: [Row]) -> Row? {
            for row in rows {
                if row.id == id { return row }
                if let match = row.children?.first(where: { $0.id == id }) { return match }
            }
            return nil
        }

        private func children(of item: Any?) -> [Row] {
            guard let item else { return rows }
            return row(for: item)?.children ?? []
        }

        // MARK: Syncing

        /// The tree's shape as a flat id sequence. Each row's id is emitted again after its
        /// children as a closing marker, so moving the last member of a folder out to the root
        /// (same flat order, different nesting) still counts as a structural change.
        private static func structure(of rows: [Row]) -> [Row.ID] {
            rows.flatMap { [$0.id] + ($0.children ?? []).map(\.id) + [$0.id] }
        }

        func apply(rows newRows: [Row]) {
            guard let outlineView else { return }
            if renamingID != nil {
                pendingRows = newRows
                return
            }

            let structureChanged = Self.structure(of: newRows) != Self.structure(of: rows)
            rows = newRows

            isSyncing = true
            defer { isSyncing = false }

            if structureChanged {
                let live = Set(Self.structure(of: newRows))
                items = items.filter { live.contains($0.key) }
                outlineView.reloadData()
            } else {
                // Same tree shape: refresh each visible cell in place (titles, colors, bells…).
                for index in 0..<outlineView.numberOfRows {
                    guard let item = outlineView.item(atRow: index) as? Item,
                          let row = Self.find(item.id, in: newRows),
                          let cell = outlineView.view(atColumn: 0, row: index, makeIfNecessary: false) as? SidebarCellView
                    else { continue }
                    cell.configure(with: row)
                }
            }

            for row in newRows where row.isFolder {
                let folderItem = item(for: row.id)
                if row.isFolderCollapsed {
                    if outlineView.isItemExpanded(folderItem) { outlineView.collapseItem(folderItem) }
                } else if !outlineView.isItemExpanded(folderItem) {
                    outlineView.expandItem(folderItem)
                }
            }

            let activeID = model.activeTabRowID()
            if structureChanged || activeID != lastActiveID {
                lastActiveID = activeID
                selectActiveRow(activeID)
            }
        }

        private func selectActiveRow(_ activeID: Row.ID?) {
            guard let outlineView else { return }
            guard let activeID else {
                outlineView.deselectAll(nil)
                return
            }
            var index = outlineView.row(forItem: item(for: activeID))
            if index < 0 {
                // The active tab is inside a collapsed folder: highlight the folder instead.
                if let folder = rows.first(where: { $0.children?.contains { $0.id == activeID } ?? false }) {
                    index = outlineView.row(forItem: item(for: folder.id))
                }
            }
            if index >= 0 {
                outlineView.selectRowIndexes([index], byExtendingSelection: false)
            } else {
                outlineView.deselectAll(nil)
            }
        }

        // MARK: Data source

        func outlineView(_ outlineView: NSOutlineView, numberOfChildrenOfItem item: Any?) -> Int {
            children(of: item).count
        }

        func outlineView(_ outlineView: NSOutlineView, child index: Int, ofItem item: Any?) -> Any {
            self.item(for: children(of: item)[index].id)
        }

        func outlineView(_ outlineView: NSOutlineView, isItemExpandable item: Any) -> Bool {
            row(for: item)?.isFolder ?? false
        }

        // MARK: Delegate

        func outlineView(_ outlineView: NSOutlineView, viewFor tableColumn: NSTableColumn?, item: Any) -> NSView? {
            guard let row = row(for: item) else { return nil }
            let identifier = NSUserInterfaceItemIdentifier("SidebarCell")
            let cell = (outlineView.makeView(withIdentifier: identifier, owner: nil) as? SidebarCellView)
                ?? SidebarCellView(identifier: identifier)
            cell.configure(with: row)
            cell.titleField.delegate = self
            return cell
        }

        func outlineView(_ outlineView: NSOutlineView, heightOfRowByItem item: Any) -> CGFloat {
            24
        }

        func outlineViewItemDidExpand(_ notification: Notification) {
            folderExpansionChanged(notification, collapsed: false)
        }

        func outlineViewItemDidCollapse(_ notification: Notification) {
            folderExpansionChanged(notification, collapsed: true)
        }

        private func folderExpansionChanged(_ notification: Notification, collapsed: Bool) {
            guard !isSyncing,
                  let item = notification.userInfo?["NSObject"] as? Item,
                  case .folder(let folderID) = item.id else { return }
            model.setFolderCollapsed(folderID, collapsed)
        }

        // MARK: Mouse & keyboard

        @objc func handleClick(_ sender: Any?) {
            guard let outlineView, renamingID == nil else { return }
            let index = outlineView.clickedRow
            guard index >= 0, let item = outlineView.item(atRow: index) as? Item,
                  let row = model.row(withID: item.id) else { return }

            if row.isFolder {
                // Clicking the disclosure triangle already toggled it natively.
                if let event = NSApp.currentEvent {
                    let point = outlineView.convert(event.locationInWindow, from: nil)
                    if outlineView.frameOfOutlineCell(atRow: index).insetBy(dx: -4, dy: -4).contains(point) { return }
                }
                if outlineView.isItemExpanded(item) {
                    outlineView.animator().collapseItem(item)
                } else {
                    outlineView.animator().expandItem(item)
                }
            } else {
                model.activate(row)
            }
        }

        @objc func handleDoubleClick(_ sender: Any?) {
            guard let outlineView else { return }
            let index = outlineView.clickedRow
            guard index >= 0, let item = outlineView.item(atRow: index) as? Item else { return }
            if case .folder = item.id {
                // The first click of the double-click already toggled the folder; undo that
                // so double-click means only "rename".
                if outlineView.isItemExpanded(item) {
                    outlineView.collapseItem(item)
                } else {
                    outlineView.expandItem(item)
                }
            }
            beginRename(id: item.id)
        }

        /// Return/Enter/Space activate the selected row exactly as a click would (FR-027);
        /// Escape returns focus to the terminal (CHK010). Arrow keys keep their native
        /// outline-view behavior (move selection, left/right collapse/expand folders).
        func handleKey(_ event: NSEvent) -> Bool {
            guard let outlineView else { return false }
            switch event.keyCode {
            case 36, 76, 49: // Return, keypad Enter, Space
                let index = outlineView.selectedRow
                guard index >= 0, let item = outlineView.item(atRow: index) as? Item,
                      let row = model.row(withID: item.id) else { return true }
                if row.isFolder {
                    if outlineView.isItemExpanded(item) {
                        outlineView.animator().collapseItem(item)
                    } else {
                        outlineView.animator().expandItem(item)
                    }
                } else {
                    model.activate(row)
                }
                return true
            case 53: // Escape
                model.focusActiveTerminal()
                return true
            default:
                return false
            }
        }

        // MARK: Inline rename

        func beginRename(id: Row.ID) {
            guard let outlineView else { return }
            let target = item(for: id)

            // A tab inside a collapsed folder must be visible to edit it.
            if case .tab = id, let folder = rows.first(where: { $0.children?.contains { $0.id == id } ?? false }) {
                outlineView.expandItem(item(for: folder.id))
            }

            let index = outlineView.row(forItem: target)
            guard index >= 0,
                  let cell = outlineView.view(atColumn: 0, row: index, makeIfNecessary: true) as? SidebarCellView,
                  let row = model.row(withID: id) else { return }

            outlineView.scrollRowToVisible(index)
            renamingID = id
            renameCancelled = false
            cell.beginEditing(title: row.title)
        }

        func control(_ control: NSControl, textView: NSTextView, doCommandBy selector: Selector) -> Bool {
            if selector == #selector(NSResponder.cancelOperation(_:)) {
                renameCancelled = true
                outlineView?.window?.makeFirstResponder(outlineView)
                return true
            }
            return false
        }

        /// Fires for Return (commit), Escape (cancelled above), and focus loss (commit — see
        /// checklists/ux.md CHK007).
        func controlTextDidEndEditing(_ notification: Notification) {
            guard let field = notification.object as? NSTextField, let id = renamingID else { return }
            let text = field.stringValue
            let cancelled = renameCancelled
            renamingID = nil
            renameCancelled = false
            var ancestor = field.superview
            while let view = ancestor, !(view is SidebarCellView) { ancestor = view.superview }
            (ancestor as? SidebarCellView)?.endEditing()

            if !cancelled, let row = model.row(withID: id) {
                model.rename(row, to: text)
            }

            outlineView?.window?.makeFirstResponder(outlineView)
            if let pending = pendingRows {
                pendingRows = nil
                apply(rows: pending)
            } else {
                apply(rows: model.rows)
            }
        }

        // MARK: Drag source

        func outlineView(_ outlineView: NSOutlineView, pasteboardWriterForItem item: Any) -> NSPasteboardWriting? {
            guard renamingID == nil, let row = row(for: item) else { return nil }
            let pasteboardItem = NSPasteboardItem()
            switch row.kind {
            case .tab(let controller):
                let data = withUnsafeBytes(of: controller.id.uuid) { Data($0) }
                pasteboardItem.setData(data, forType: .ghosttyTerminalTabId)
            case .folder(let id):
                let data = withUnsafeBytes(of: id.uuid) { Data($0) }
                pasteboardItem.setData(data, forType: .ghosttySidebarFolderId)
            }
            return pasteboardItem
        }

        // MARK: Drop destination

        private func dragItem(from info: NSDraggingInfo) -> TerminalSidebarModel.DragItem<ObjectIdentifier>? {
            guard info.draggingSource as? NSOutlineView === outlineView,
                  let pasteboardItem = info.draggingPasteboard.pasteboardItems?.first else { return nil }

            func uuid(_ type: NSPasteboard.PasteboardType) -> UUID? {
                guard let data = pasteboardItem.data(forType: type), data.count == 16 else { return nil }
                return data.withUnsafeBytes { $0.load(as: UUID.self) }
            }

            if let tabID = uuid(.ghosttyTerminalTabId) {
                guard let controller = TerminalController.all.first(where: { $0.id == tabID }) else {
                    return nil
                }
                return .tab(ObjectIdentifier(controller))
            }
            if let folderID = uuid(.ghosttySidebarFolderId) {
                return .folder(folderID)
            }
            return nil
        }

        private func dropTarget(item: Any?, childIndex: Int) -> TerminalSidebarModel.DropTarget<ObjectIdentifier>? {
            guard let item = item as? Item else {
                // Root level. "ON the root" (no index) means "at the end of the loose tabs".
                return .root(index: childIndex == NSOutlineViewDropOnItemIndex ? rows.count : childIndex)
            }
            switch item.id {
            case .folder(let id):
                return .folder(id, index: childIndex == NSOutlineViewDropOnItemIndex ? nil : childIndex)
            case .tab(let tabID):
                // Tabs have no children, so this is always ON the tab.
                return .tab(tabID)
            }
        }

        private func resolve(
            _ info: NSDraggingInfo,
            item: Any?,
            childIndex: Int
        ) -> (TerminalSidebarModel.DragItem<ObjectIdentifier>, TerminalSidebarModel.DropAction<ObjectIdentifier>,
              TerminalSidebarModel.DropTarget<ObjectIdentifier>)? {
            guard let dragged = dragItem(from: info),
                  let target = dropTarget(item: item, childIndex: childIndex) else { return nil }
            let (action, indicator) = TerminalSidebarModel.resolveDrop(
                dragging: dragged,
                onto: target,
                layout: model.rowLayout()
            )
            return (dragged, action, indicator)
        }

        func outlineView(
            _ outlineView: NSOutlineView,
            validateDrop info: NSDraggingInfo,
            proposedItem item: Any?,
            proposedChildIndex index: Int
        ) -> NSDragOperation {
            guard let resolved = resolve(info, item: item, childIndex: index) else { return [] }
            let (_, action, indicator) = resolved
            guard action != .none else { return [] }

            switch indicator {
            case .root(let rootIndex):
                outlineView.setDropItem(nil, dropChildIndex: rootIndex)
            case .folder(let id, let folderIndex):
                outlineView.setDropItem(self.item(for: .folder(id)), dropChildIndex: folderIndex ?? NSOutlineViewDropOnItemIndex)
            case .tab(let tabID):
                outlineView.setDropItem(self.item(for: .tab(tabID)), dropChildIndex: NSOutlineViewDropOnItemIndex)
            }
            return .move
        }

        func outlineView(
            _ outlineView: NSOutlineView,
            acceptDrop info: NSDraggingInfo,
            item: Any?,
            childIndex index: Int
        ) -> Bool {
            guard let resolved = resolve(info, item: item, childIndex: index) else { return false }
            let (dragged, action, _) = resolved

            func controller(_ id: ObjectIdentifier) -> TerminalController? {
                model.row(withID: .tab(id))?.controller
            }

            switch (dragged, action) {
            case (.tab(let tabID), .group(let targetID)):
                guard let source = controller(tabID), let target = controller(targetID),
                      let folderID = model.groupTabs(source, with: target) else { return false }
                // Let the new folder's row appear, then drop straight into renaming it.
                DispatchQueue.main.async { [weak self] in
                    self?.apply(rows: self?.model.rows ?? [])
                    self?.beginRename(id: .folder(folderID))
                }
                return true

            case (.tab(let tabID), .moveTab(let folderID, let targetIndex)):
                guard let source = controller(tabID) else { return false }
                model.moveTab(source, into: folderID, at: targetIndex)
                return true

            case (.folder(let folderID), .moveFolder(let targetIndex)):
                model.moveFolder(folderID, to: targetIndex)
                return true

            default:
                return false
            }
        }

        // MARK: Context menu

        func menuNeedsUpdate(_ menu: NSMenu) {
            menu.removeAllItems()
            guard let outlineView else { return }
            let index = outlineView.clickedRow
            guard index >= 0, let item = outlineView.item(atRow: index) as? Item,
                  let row = model.row(withID: item.id) else { return }

            func add(_ title: String, _ action: Selector, _ represented: Any? = nil) -> NSMenuItem {
                let menuItem = NSMenuItem(title: title, action: action, keyEquivalent: "")
                menuItem.target = self
                menuItem.representedObject = represented ?? item
                menu.addItem(menuItem)
                return menuItem
            }

            switch row.kind {
            case .tab(let controller):
                _ = add("Rename…", #selector(menuRename(_:)))

                let paletteItem = NSMenuItem()
                let palette = NSHostingView(rootView: TabColorMenuView(selectedColor: row.color) { [weak self] color in
                    guard let self, let current = self.model.row(withID: item.id) else { return }
                    self.model.setColor(current, to: color)
                    menu.cancelTracking()
                })
                palette.frame.size = palette.intrinsicContentSize
                paletteItem.view = palette
                menu.addItem(paletteItem)

                menu.addItem(.separator())
                let moveItem = NSMenuItem(title: "Move to Folder", action: nil, keyEquivalent: "")
                let submenu = NSMenu()
                for folder in model.folders where folder.id != controller.folderID {
                    let folderItem = NSMenuItem(title: folder.title, action: #selector(menuMoveToFolder(_:)), keyEquivalent: "")
                    folderItem.target = self
                    folderItem.representedObject = MoveRequest(tab: item, folderID: folder.id)
                    submenu.addItem(folderItem)
                }
                if !submenu.items.isEmpty { submenu.addItem(.separator()) }
                let newFolderItem = NSMenuItem(title: "New Folder", action: #selector(menuMoveToNewFolder(_:)), keyEquivalent: "")
                newFolderItem.target = self
                newFolderItem.representedObject = item
                submenu.addItem(newFolderItem)
                moveItem.submenu = submenu
                menu.addItem(moveItem)

                if controller.folderID != nil, model.folders.contains(where: { $0.id == controller.folderID }) {
                    _ = add("Remove from Folder", #selector(menuMoveToFolder(_:)), MoveRequest(tab: item, folderID: nil))
                }

                menu.addItem(.separator())
                _ = add("Close", #selector(menuClose(_:)))

            case .folder:
                _ = add("Rename…", #selector(menuRename(_:)))
                menu.addItem(.separator())
                _ = add("Delete Folder", #selector(menuDeleteFolder(_:)))
            }
        }

        private final class MoveRequest: NSObject {
            let tab: Item
            let folderID: UUID?
            init(tab: Item, folderID: UUID?) {
                self.tab = tab
                self.folderID = folderID
            }
        }

        @objc private func menuRename(_ sender: NSMenuItem) {
            guard let item = sender.representedObject as? Item else { return }
            // Wait for the menu to finish closing before taking first responder.
            DispatchQueue.main.async { [weak self] in self?.beginRename(id: item.id) }
        }

        @objc private func menuClose(_ sender: NSMenuItem) {
            guard let item = sender.representedObject as? Item, let row = model.row(withID: item.id) else { return }
            model.close(row)
        }

        @objc private func menuDeleteFolder(_ sender: NSMenuItem) {
            guard let item = sender.representedObject as? Item, let row = model.row(withID: item.id) else { return }
            model.deleteFolder(row)
        }

        @objc private func menuMoveToFolder(_ sender: NSMenuItem) {
            guard let request = sender.representedObject as? MoveRequest,
                  let controller = model.row(withID: request.tab.id)?.controller else { return }
            model.moveTab(controller, into: request.folderID)
        }

        @objc private func menuMoveToNewFolder(_ sender: NSMenuItem) {
            guard let item = sender.representedObject as? Item,
                  let controller = model.row(withID: item.id)?.controller,
                  let folderID = model.createFolder() else { return }
            model.moveTab(controller, into: folderID)
            DispatchQueue.main.async { [weak self] in
                self?.apply(rows: self?.model.rows ?? [])
                self?.beginRename(id: .folder(folderID))
            }
        }
    }
}

// MARK: - Outline view subclass

/// Routes key presses to the coordinator first (Return/Space/Escape), falling back to the
/// native outline-view handling (arrow-key navigation, left/right expand/collapse).
final class SidebarOutlineView: NSOutlineView {
    var keyHandler: ((NSEvent) -> Bool)?

    override func keyDown(with event: NSEvent) {
        if keyHandler?(event) == true { return }
        super.keyDown(with: event)
    }

    /// Right-clicking a row shouldn't change which tab is active; just show its menu.
    override func menu(for event: NSEvent) -> NSMenu? {
        let point = convert(event.locationInWindow, from: nil)
        guard row(at: point) >= 0 else { return nil }
        return super.menu(for: event)
    }
}

// MARK: - Cell

/// One sidebar row: [folder icon | color dot] [title] [split icon] [caption] … [attention dot].
final class SidebarCellView: NSTableCellView {
    let iconView = NSImageView()
    let titleField = NSTextField(labelWithString: "")
    let splitIcon = NSImageView()
    let captionField = NSTextField(labelWithString: "Drag a terminal here")
    let attentionDot = NSImageView()

    init(identifier: NSUserInterfaceItemIdentifier) {
        super.init(frame: .zero)
        self.identifier = identifier
        textField = titleField

        titleField.lineBreakMode = .byTruncatingTail
        titleField.cell?.isScrollable = false
        titleField.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        titleField.focusRingType = .none

        captionField.font = .preferredFont(forTextStyle: .caption1)
        captionField.textColor = .tertiaryLabelColor
        captionField.lineBreakMode = .byTruncatingTail
        captionField.setContentCompressionResistancePriority(.init(100), for: .horizontal)

        splitIcon.image = NSImage(systemSymbolName: "rectangle.split.2x1", accessibilityDescription: "Split")
        splitIcon.contentTintColor = .secondaryLabelColor
        splitIcon.symbolConfiguration = .init(pointSize: 10, weight: .regular)

        attentionDot.image = NSImage(systemSymbolName: "circle.fill", accessibilityDescription: "Needs attention")
        attentionDot.contentTintColor = .controlAccentColor
        attentionDot.symbolConfiguration = .init(pointSize: 6, weight: .regular)

        let spacer = NSView()
        spacer.setContentHuggingPriority(.init(1), for: .horizontal)

        let stack = NSStackView(views: [iconView, titleField, splitIcon, captionField, spacer, attentionDot])
        stack.orientation = .horizontal
        stack.spacing = 6
        stack.alignment = .centerY
        stack.translatesAutoresizingMaskIntoConstraints = false
        addSubview(stack)

        NSLayoutConstraint.activate([
            iconView.widthAnchor.constraint(equalToConstant: 16),
            stack.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 2),
            stack.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -6),
            stack.centerYAnchor.constraint(equalTo: centerYAnchor),
        ])
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func configure(with row: TerminalSidebarModel.Row) {
        guard !titleField.isEditable else { return }

        switch row.kind {
        case .folder:
            iconView.image = NSImage(systemSymbolName: "folder", accessibilityDescription: nil)
            iconView.contentTintColor = .secondaryLabelColor
            iconView.symbolConfiguration = .init(pointSize: 12, weight: .regular)
        case .tab:
            iconView.image = NSImage(systemSymbolName: "circle.fill", accessibilityDescription: nil)
            iconView.contentTintColor = row.color.displayColor ?? .clear
            iconView.symbolConfiguration = .init(pointSize: 7, weight: .regular)
        }

        titleField.stringValue = row.title
        titleField.textColor = row.isActive || row.isFolder ? .labelColor : .secondaryLabelColor
        splitIcon.isHidden = !row.isSplit
        captionField.isHidden = !(row.isFolder && row.memberCount == 0)
        attentionDot.isHidden = !row.isAttentionNeeded

        setAccessibilityLabel(Self.accessibilityLabel(for: row))
    }

    func beginEditing(title: String) {
        titleField.isEditable = true
        titleField.isSelectable = true
        titleField.isBordered = false
        titleField.drawsBackground = true
        titleField.backgroundColor = .textBackgroundColor
        titleField.textColor = .labelColor
        titleField.stringValue = title
        captionField.isHidden = true
        window?.makeFirstResponder(titleField)
        titleField.currentEditor()?.selectAll(nil)
    }

    func endEditing() {
        titleField.isEditable = false
        titleField.isSelectable = false
        titleField.drawsBackground = false
    }

    private static func accessibilityLabel(for row: TerminalSidebarModel.Row) -> String {
        var parts = [row.title]
        if row.isTab, row.color != .none {
            parts.append(row.color.localizedName)
        }
        if row.isSplit {
            parts.append("Split")
        }
        if row.isFolder {
            parts.append(row.memberCount == 1 ? "1 tab" : "\(row.memberCount) tabs")
            parts.append(row.isFolderCollapsed ? "Collapsed" : "Expanded")
        }
        if row.isAttentionNeeded {
            parts.append("Needs attention")
        }
        return parts.joined(separator: ", ")
    }
}

extension NSPasteboard.PasteboardType {
    /// Private, in-app-only pasteboard type for dragging a sidebar folder row (its UUID bytes).
    static let ghosttySidebarFolderId = NSPasteboard.PasteboardType("com.mitchellh.ghosttySidebarFolderId")
}
