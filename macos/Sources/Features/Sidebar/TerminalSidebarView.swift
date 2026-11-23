import SwiftUI

/// The sidebar itself: a one-level folder tree of the host window's tabs (see
/// `TerminalSidebarModel`), rendered by `TerminalSidebarOutlineView`, plus a "New Folder"
/// button. Shown in place of the native tab bar when `macos-sidebar` is enabled (see
/// `Ghostty.Config.macosSidebarEnabled`). Used as the `sidebar:` column of a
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

    /// A just-created folder that should open straight into inline rename.
    @State private var pendingRenameFolderID: UUID?

    var body: some View {
        VStack(spacing: 0) {
            TerminalSidebarOutlineView(model: model, pendingRenameFolderID: $pendingRenameFolderID)
                .background(widthObserver)

            Divider()

            Button {
                pendingRenameFolderID = model.createFolder()
            } label: {
                Label("New Folder", systemImage: "folder.badge.plus")
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .buttonStyle(.plain)
            .padding(8)
        }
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
}
