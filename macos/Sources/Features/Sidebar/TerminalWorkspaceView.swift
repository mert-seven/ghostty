import SwiftUI

/// Wraps a terminal window's content with a left sidebar listing its open tabs.
///
/// Mounted once per terminal window, in `TerminalController.windowDidLoad()`. Deliberately
/// kept out of `TerminalView` itself: that view is also used by the quick terminal
/// (`QuickTerminalController`), which must not show a sidebar. `HSplitView` was avoided
/// here because it fights the terminal's own `idealWidth`/`idealHeight` sizing
/// (see `TerminalView.body`); a plain `HStack` with a manual drag handle keeps that
/// sizing behavior intact.
///
/// Collapsing is a plain in-view toggle rather than a keybind: wiring a new keybind
/// action end-to-end crosses into the Zig-side config/input system, which is out of
/// scope for this change. A slim strip remains on the left when collapsed so the
/// sidebar can always be brought back.
struct TerminalWorkspaceView<Content: View>: View {
    @ViewBuilder let content: () -> Content

    @StateObject private var sidebarModel: TerminalSidebarModel

    @AppStorage("terminalSidebarWidth") private var sidebarWidth: Double = 220
    @AppStorage("terminalSidebarCollapsed") private var isSidebarCollapsed: Bool = false

    private static let minWidth: Double = 140
    private static let maxWidth: Double = 400

    init(window: NSWindow, @ViewBuilder content: @escaping () -> Content) {
        self.content = content
        self._sidebarModel = StateObject(wrappedValue: TerminalSidebarModel(window: window))
    }

    var body: some View {
        HStack(spacing: 0) {
            if isSidebarCollapsed {
                CollapsedSidebarStrip { isSidebarCollapsed = false }
            } else {
                TerminalSidebarView(model: sidebarModel, onCollapse: { isSidebarCollapsed = true })
                    .frame(width: sidebarWidth.clamped(to: Self.minWidth...Self.maxWidth))

                SidebarResizeHandle(width: $sidebarWidth, range: Self.minWidth...Self.maxWidth)
            }

            content()
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .layoutPriority(1)
        }
    }
}

/// The slim strip shown in place of the sidebar when it's collapsed, so it can
/// always be brought back without a keybind.
private struct CollapsedSidebarStrip: View {
    let onExpand: () -> Void

    var body: some View {
        VStack {
            Button(action: onExpand) {
                Image(systemName: "sidebar.left")
            }
            .buttonStyle(.plain)
            .padding(.top, 8)
            .help("Show Terminal Sidebar")
            .accessibilityLabel("Show Terminal Sidebar")

            Spacer()
        }
        .frame(width: 24)
        .background(Color(nsColor: .windowBackgroundColor))
    }
}

extension Double {
    func clamped(to range: ClosedRange<Double>) -> Double {
        min(max(self, range.lowerBound), range.upperBound)
    }
}

/// A draggable divider between the sidebar and the terminal content.
private struct SidebarResizeHandle: View {
    @Binding var width: Double
    let range: ClosedRange<Double>

    @State private var dragStartWidth: Double?

    var body: some View {
        Divider()
            .frame(width: 4)
            .contentShape(Rectangle())
            .onHover { hovering in
                if hovering {
                    NSCursor.resizeLeftRight.push()
                } else {
                    NSCursor.pop()
                }
            }
            .gesture(
                DragGesture(minimumDistance: 1)
                    .onChanged { value in
                        let startWidth = dragStartWidth ?? width
                        if dragStartWidth == nil { dragStartWidth = startWidth }
                        width = (startWidth + value.translation.width).clamped(to: range)
                    }
                    .onEnded { _ in
                        dragStartWidth = nil
                    }
            )
            .accessibilityHidden(true)
    }
}
