import SwiftUI

/// A single row in the terminal sidebar, representing one tab (and, when the tab is
/// split, its child surfaces as nested rows beneath it).
///
/// Observes the tab's controller directly so title, bell, and tab-color changes are
/// reflected immediately without waiting on `TerminalSidebarModel` to rebuild — the
/// model only tracks structural changes (tabs/splits added or removed).
struct TerminalSidebarRow: View {
    let row: TerminalSidebarModel.Row
    let isActive: Bool
    let onSelectTab: () -> Void
    let onSelectChild: (Ghostty.SurfaceView) -> Void

    @ObservedObject var controller: TerminalController

    init(
        row: TerminalSidebarModel.Row,
        isActive: Bool,
        onSelectTab: @escaping () -> Void,
        onSelectChild: @escaping (Ghostty.SurfaceView) -> Void
    ) {
        self.row = row
        self.isActive = isActive
        self.onSelectTab = onSelectTab
        self.onSelectChild = onSelectChild
        self._controller = ObservedObject(wrappedValue: row.controller)
    }

    private var displayName: String {
        TerminalSidebarDisplayName.resolve(
            titleOverride: controller.titleOverride,
            windowTitle: controller.window?.title)
    }

    private var tabColor: TerminalTabColor {
        (controller.window as? TerminalWindow)?.tabColor ?? .none
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            tabRow

            if !row.children.isEmpty {
                VStack(alignment: .leading, spacing: 0) {
                    ForEach(row.children) { child in
                        childRow(child)
                    }
                }
                .padding(.leading, 16)
            }
        }
    }

    private var tabRow: some View {
        HStack(spacing: 6) {
            colorDot

            Text(displayName)
                .lineLimit(1)
                .truncationMode(.tail)
                .fontWeight(isActive ? .semibold : .regular)

            Spacer(minLength: 4)

            bellBadge
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 4)
        .background(isActive ? Color.accentColor.opacity(0.15) : Color.clear)
        .clipShape(RoundedRectangle(cornerRadius: 4))
        .contentShape(Rectangle())
        .onTapGesture(count: 2) { controller.promptTabTitle() }
        .onTapGesture(perform: onSelectTab)
        .contextMenu { colorMenu }
        .accessibilityElement(children: .combine)
        .accessibilityLabel(Text("\(displayName)\(controller.bell ? ", needs attention" : "")"))
        .accessibilityAddTraits(isActive ? [.isButton, .isSelected] : .isButton)
    }

    private func childRow(_ child: TerminalSidebarModel.Row.Child) -> some View {
        HStack(spacing: 6) {
            Image(systemName: "arrow.turn.down.right")
                .font(.system(size: 10))
                .foregroundStyle(.secondary)

            Text(child.surface.title.isEmpty ? "Untitled" : child.surface.title)
                .lineLimit(1)
                .truncationMode(.tail)
                .foregroundStyle(.secondary)

            Spacer(minLength: 4)
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 2)
        .contentShape(Rectangle())
        .onTapGesture { onSelectChild(child.surface) }
        .accessibilityLabel(Text(child.surface.title.isEmpty ? "Untitled split" : child.surface.title))
        .accessibilityAddTraits(.isButton)
    }

    @ViewBuilder
    private var colorDot: some View {
        if let displayColor = tabColor.displayColor {
            Circle()
                .fill(Color(displayColor))
                .frame(width: 8, height: 8)
                .accessibilityHidden(true)
        } else {
            Circle()
                .strokeBorder(Color.secondary.opacity(0.4), lineWidth: 1)
                .frame(width: 8, height: 8)
                .accessibilityHidden(true)
        }
    }

    @ViewBuilder
    private var bellBadge: some View {
        if controller.bell {
            Circle()
                .fill(Color.accentColor)
                .frame(width: 6, height: 6)
                .accessibilityLabel("Needs attention")
        }
    }

    private var colorMenu: some View {
        ForEach(TerminalTabColor.allCases, id: \.rawValue) { color in
            Button {
                (controller.window as? TerminalWindow)?.tabColor = color
            } label: {
                if color == tabColor {
                    Label(color.localizedName, systemImage: "checkmark")
                } else {
                    Text(color.localizedName)
                }
            }
        }
    }
}
