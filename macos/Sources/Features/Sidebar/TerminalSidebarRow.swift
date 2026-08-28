import SwiftUI

/// A single row in the terminal sidebar: a top-level tab, a nested pane, or a folder. Rename is
/// offered on tab and folder rows; color/close are tab-only; delete is folder-only — matching
/// the spec's assumption that renaming applies at the tab/folder level and color/label
/// assignment applies at the tab level only.
struct TerminalSidebarRowView: View {
    let row: TerminalSidebarModel.Row
    let isSelected: Bool
    let onActivate: () -> Void
    let onRename: (String?) -> Void
    let onColorChange: (TerminalTabColor) -> Void
    let onClose: () -> Void
    let onToggleFolderCollapsed: () -> Void
    let onDeleteFolder: () -> Void
    /// Called when a tab is dropped onto this row. For a tab row, the caller groups the dropped
    /// tab with this one into a new folder; for a folder row, the caller moves the dropped tab
    /// into this folder.
    let onDropController: (TerminalController) -> Void

    @State private var isRenaming = false
    @State private var renameText = ""
    @State private var isColorPickerPresented = false
    @State private var isDropTargeted = false
    @FocusState private var renameFieldFocused: Bool

    var body: some View {
        dropTargetableContent
            .padding(.leading, row.parentTitle != nil ? 14 : 0)
            .contentShape(Rectangle())
            .background(isDropTargeted ? Color.accentColor.opacity(0.15) : Color.clear)
            .onTapGesture(perform: handleTap)
            .contextMenu {
                rowMenuContent
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(accessibilityLabel)
            .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    /// Tab and folder rows accept a dropped tab (see `onDropController`); pane rows don't
    /// participate in drag-and-drop at all.
    @ViewBuilder
    private var dropTargetableContent: some View {
        if row.isTab || row.isFolder {
            draggableContent
                .dropDestination(for: TerminalController.self) { items, _ in
                    guard let dropped = items.first, dropped !== row.controller else { return false }
                    onDropController(dropped)
                    return true
                } isTargeted: { targeted in
                    isDropTargeted = targeted
                }
        } else {
            draggableContent
        }
    }

    /// Only tab rows can be dragged (folders don't nest, and panes aren't part of this feature).
    @ViewBuilder
    private var draggableContent: some View {
        if let controller = row.controller {
            rowHStack.draggable(controller)
        } else {
            rowHStack
        }
    }

    private var rowHStack: some View {
        HStack(spacing: 6) {
            if row.isFolder {
                Image(systemName: row.isFolderCollapsed ? "chevron.right" : "chevron.down")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .frame(width: 10)
                    .accessibilityHidden(true)
                Image(systemName: "folder")
                    .foregroundStyle(.secondary)
                    .accessibilityHidden(true)
            } else if row.isTab {
                Circle()
                    .fill(row.color.displayColor.map { Color($0) } ?? Color.clear)
                    .frame(width: 8, height: 8)
                    .accessibilityHidden(true)
            }

            if isRenaming {
                TextField("Title", text: $renameText, onCommit: commitRename)
                    .textFieldStyle(.plain)
                    .focused($renameFieldFocused)
                    .onExitCommand { cancelRename() }
                    .onChange(of: renameFieldFocused) { isFocused in
                        // Clicking a different row (or otherwise moving focus away) without
                        // pressing Return/Escape still commits the rename rather than leaving
                        // it in an undefined half-edited state. See checklists/ux.md CHK007.
                        if !isFocused, isRenaming {
                            commitRename()
                        }
                    }
            } else {
                Text(row.title)
                    .lineLimit(1)
                    .truncationMode(.tail)
                    .foregroundStyle(row.isActive ? AnyShapeStyle(.primary) : AnyShapeStyle(.secondary))

                if row.isFolder, row.memberCount == 0, !row.isFolderCollapsed {
                    Text("Drag a tab here")
                        .font(.caption)
                        .foregroundStyle(.tertiary)
                        .lineLimit(1)
                }
            }

            Spacer(minLength: 4)

            if row.isAttentionNeeded {
                Circle()
                    .fill(Color.accentColor)
                    .frame(width: 6, height: 6)
                    .accessibilityHidden(true)
            }

            if row.isTab || row.isFolder {
                Menu {
                    rowMenuContent
                } label: {
                    Image(systemName: "ellipsis.circle")
                }
                .menuStyle(.borderlessButton)
                .fixedSize()
                .popover(isPresented: $isColorPickerPresented) {
                    TabColorMenuView(selectedColor: row.color) { newColor in
                        onColorChange(newColor)
                        isColorPickerPresented = false
                    }
                }
            }
        }
    }

    @ViewBuilder
    private var rowMenuContent: some View {
        switch row.kind {
        case .tab:
            Button("Rename…") { beginRename() }
            Button("Color…") { isColorPickerPresented = true }
            Divider()
            Button("Close", role: .destructive) { onClose() }
        case .folder:
            Button("Rename…") { beginRename() }
            Divider()
            Button("Delete Folder", role: .destructive) { onDeleteFolder() }
        case .pane:
            Button("Close", role: .destructive) { onClose() }
                .disabled(true)
        }
    }

    private var accessibilityLabel: String {
        var parts = [row.title]
        if row.isTab, row.color != .none {
            parts.append(row.color.localizedName)
        }
        if row.isFolder {
            parts.append(row.memberCount == 1 ? "1 tab" : "\(row.memberCount) tabs")
            parts.append(row.isFolderCollapsed ? "Collapsed" : "Expanded")
        }
        if row.isAttentionNeeded {
            parts.append("Needs attention")
        }
        if let parentTitle = row.parentTitle {
            parts.append("Pane of \(parentTitle)")
        }
        return parts.joined(separator: ", ")
    }

    /// Folder rows toggle collapse on tap instead of activating (folders have nothing to
    /// "present" — see `TerminalSidebarModel.activate`).
    private func handleTap() {
        if row.isFolder {
            onToggleFolderCollapsed()
        } else {
            onActivate()
        }
    }

    private func beginRename() {
        renameText = row.title
        isRenaming = true
        renameFieldFocused = true
    }

    private func commitRename() {
        isRenaming = false
        onRename(renameText)
    }

    private func cancelRename() {
        isRenaming = false
    }
}
