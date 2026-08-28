import SwiftUI

/// The sidebar itself: one row per tab in the host window (see `TerminalSidebarModel`), with
/// nested rows for split panes. Shown in place of the native tab bar when `macos-sidebar` is
/// enabled (see `Ghostty.Config.macosSidebarEnabled`). Used as the `sidebar:` column of a
/// `NavigationSplitView` constructed by `TerminalController`.
struct TerminalSidebarView: View {
    /// Default/bounds for the sidebar's width, applied via `.navigationSplitViewColumnWidth`
    /// at the call site. Satisfies FR-017's "reasonable minimum and maximum width."
    static let defaultWidth: CGFloat = 220
    static let minWidth: CGFloat = 150
    static let maxWidth: CGFloat = 400

    @ObservedObject var model: TerminalSidebarModel

    /// Called whenever the rendered sidebar width changes (e.g. the user drags its edge), so
    /// the host controller can persist it. See TerminalRestorableState+InteralState.swift.
    var onWidthChange: ((Double) -> Void)?

    @State private var selection: TerminalSidebarModel.Row.ID?
    @FocusState private var sidebarFocused: Bool

    var body: some View {
        VStack(spacing: 0) {
            List(model.rows, children: \.children, selection: $selection) { row in
                rowView(for: row)
            }
            .listStyle(.sidebar)
            .focused($sidebarFocused)
            .onExitCommand {
                // Return keyboard focus to the terminal content area. Closes the
                // checklists/ux.md CHK010 gap (entering/leaving the sidebar via keyboard).
                model.focusActiveTerminal()
            }
            .onChange(of: model.rows) { newRows in
                synchronizeSelection(with: newRows)
            }
            .onAppear {
                synchronizeSelection(with: model.rows)
            }
            .background(activationShortcuts)
            .background(widthObserver)

            Divider()

            Button {
                model.createFolder()
            } label: {
                Label("New Folder", systemImage: "folder.badge.plus")
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .buttonStyle(.plain)
            .padding(8)
        }
    }

    /// Hidden buttons that map Return/Space to activating the current selection, matching
    /// FR-027 ("an activation key such as Return/Space selects the focused row exactly as a
    /// click would") without changing selection on plain arrow-key navigation.
    @ViewBuilder
    private var activationShortcuts: some View {
        Button("", action: activateSelection)
            .keyboardShortcut(.defaultAction)
            .opacity(0)
            .disabled(selection == nil)
        Button("", action: activateSelection)
            .keyboardShortcut(" ", modifiers: [])
            .opacity(0)
            .disabled(selection == nil)
    }

    @ViewBuilder
    private var widthObserver: some View {
        if let onWidthChange {
            GeometryReader { geometry in
                Color.clear
                    .onChange(of: geometry.size.width) { newWidth in
                        onWidthChange(Double(newWidth))
                    }
            }
        }
    }

    private func activateSelection() {
        guard let selection, let row = model.row(withID: selection) else { return }
        activate(row)
    }

    private func activate(_ row: TerminalSidebarModel.Row) {
        selection = row.id
        model.activate(row)
    }

    /// Handles a tab dropped onto `row`: moved into an existing folder, or grouped with a
    /// target tab into a newly-created one. Extracted from the `List` row builder below to keep
    /// its type-checking time reasonable (see checklists/ux.md: this mirrors the existing
    /// `activate`/`activateSelection` extraction pattern).
    private func handleDrop(of dropped: TerminalController, onto row: TerminalSidebarModel.Row) {
        if let folderID = row.folderID {
            model.moveTab(dropped, into: folderID)
        } else if let target = row.controller {
            model.groupTabs(dropped, with: target)
        }
    }

    private func rowView(for row: TerminalSidebarModel.Row) -> TerminalSidebarRowView {
        TerminalSidebarRowView(
            row: row,
            isSelected: selection == row.id,
            onActivate: { activate(row) },
            onRename: { model.rename(row, to: $0) },
            onColorChange: { model.setColor(row, to: $0) },
            onClose: { model.close(row) },
            onToggleFolderCollapsed: { model.toggleFolderCollapsed(row) },
            onDeleteFolder: { model.deleteFolder(row) },
            onDropController: { handleDrop(of: $0, onto: row) }
        )
    }

    /// Keeps `selection` pointing at a row that still exists, falling back to whichever row
    /// is currently active (e.g. after the previously-selected row's tab/pane closed — see
    /// spec.md's Edge Case on focus moving to an adjacent row after a close).
    private func synchronizeSelection(with rows: [TerminalSidebarModel.Row]) {
        if let selection, model.containsRow(withID: selection, in: rows) {
            return
        }
        selection = model.firstActiveRowID(in: rows)
    }
}
