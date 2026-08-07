import SwiftUI

/// The scrollable list of tabs shown in the terminal sidebar.
struct TerminalSidebarView: View {
    @ObservedObject var model: TerminalSidebarModel
    let onCollapse: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            header

            Divider()

            ScrollView {
                LazyVStack(alignment: .leading, spacing: 2) {
                    ForEach(model.rows) { row in
                        TerminalSidebarRow(
                            row: row,
                            isActive: ObjectIdentifier(row.controller) == model.keyControllerID,
                            onSelectTab: { selectTab(row) },
                            onSelectChild: { selectChild($0, in: row) })
                    }
                }
                .padding(.horizontal, 6)
                .padding(.vertical, 8)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color(nsColor: .windowBackgroundColor))
        .accessibilityLabel("Terminal sidebar")
    }

    private var header: some View {
        HStack {
            Text("Terminals")
                .font(.subheadline)
                .fontWeight(.semibold)
                .foregroundStyle(.secondary)

            Spacer()

            Button(action: onCollapse) {
                Image(systemName: "sidebar.leading")
            }
            .buttonStyle(.plain)
            .help("Hide Terminal Sidebar")
            .accessibilityLabel("Hide Terminal Sidebar")
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
    }

    private func selectTab(_ row: TerminalSidebarModel.Row) {
        if let focused = row.controller.focusedSurface {
            row.controller.focusSurface(focused)
            return
        }

        row.controller.window?.makeKeyAndOrderFront(nil)
        if !NSApp.isActive {
            NSApp.activate(ignoringOtherApps: true)
        }
    }

    private func selectChild(_ surface: Ghostty.SurfaceView, in row: TerminalSidebarModel.Row) {
        row.controller.focusSurface(surface)
    }
}
