import SwiftUI

/// A single row in the terminal sidebar, representing either a top-level tab or a nested pane.
/// Rename/color/close are only offered on tab rows, matching the spec's assumption that
/// renaming and color/label assignment apply at the tab level only.
struct TerminalSidebarRowView: View {
    let row: TerminalSidebarModel.Row
    let isSelected: Bool
    let onActivate: () -> Void
    let onRename: (String?) -> Void
    let onColorChange: (TerminalTabColor) -> Void
    let onClose: () -> Void

    @State private var isRenaming = false
    @State private var renameText = ""
    @State private var isColorPickerPresented = false
    @FocusState private var renameFieldFocused: Bool

    var body: some View {
        HStack(spacing: 6) {
            if row.isTab {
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
            }

            Spacer(minLength: 4)

            if row.isAttentionNeeded {
                Circle()
                    .fill(Color.accentColor)
                    .frame(width: 6, height: 6)
                    .accessibilityHidden(true)
            }

            if row.isTab {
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
        .padding(.leading, row.parentTitle != nil ? 14 : 0)
        .contentShape(Rectangle())
        .onTapGesture { onActivate() }
        .contextMenu {
            rowMenuContent
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(accessibilityLabel)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    @ViewBuilder
    private var rowMenuContent: some View {
        if row.isTab {
            Button("Rename…") { beginRename() }
            Button("Color…") { isColorPickerPresented = true }
            Divider()
        }
        Button("Close", role: .destructive) { onClose() }
            .disabled(!row.isTab)
    }

    private var accessibilityLabel: String {
        var parts = [row.title]
        if row.isTab, row.color != .none {
            parts.append(row.color.localizedName)
        }
        if row.isAttentionNeeded {
            parts.append("Needs attention")
        }
        if let parentTitle = row.parentTitle {
            parts.append("Pane of \(parentTitle)")
        }
        return parts.joined(separator: ", ")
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
