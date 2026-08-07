import AppKit
import Combine

/// Observable list of sidebar rows derived from a terminal window's tab group.
///
/// This model owns no terminal state of its own. It is a thin, always-rebuilt view over
/// the existing `TerminalController` / `SplitTree` / `TerminalWindow` state so the sidebar
/// never becomes a second source of truth. Cosmetic properties (title, bell, tab color)
/// are read live by `TerminalSidebarRow` via its own `@ObservedObject` on the controller;
/// this model only tracks the *structure* of what tabs and splits exist.
final class TerminalSidebarModel: ObservableObject {
    /// One row per tab (i.e. per `TerminalController`) in the owning window's tab group,
    /// in tab order.
    @Published private(set) var rows: [Row] = []

    /// The controller currently backing the key window, if any. Used to highlight the
    /// active row.
    @Published private(set) var keyControllerID: ObjectIdentifier?

    struct Row: Identifiable {
        let id: ObjectIdentifier
        let controller: TerminalController
        /// Non-empty only when the tab has more than one surface (i.e. it's split).
        let children: [Child]

        struct Child: Identifiable {
            let id: Ghostty.SurfaceView.ID
            let surface: Ghostty.SurfaceView
        }
    }

    private weak var owningWindow: NSWindow?

    private weak var observedTabGroup: NSWindowTabGroup?
    private var tabGroupWindowsObservation: NSKeyValueObservation?
    private var surfaceTreeCancellables: [ObjectIdentifier: AnyCancellable] = [:]
    private var keyWindowObservers: [NSObjectProtocol] = []

    init(window: NSWindow) {
        self.owningWindow = window

        let center = NotificationCenter.default
        keyWindowObservers = [
            center.addObserver(
                forName: NSWindow.didBecomeKeyNotification,
                object: nil,
                queue: .main
            ) { [weak self] _ in
                self?.refreshTabGroupObservationIfNeeded()
                self?.refreshKeyController()
            },
            center.addObserver(
                forName: NSWindow.didResignKeyNotification,
                object: nil,
                queue: .main
            ) { [weak self] _ in
                self?.refreshKeyController()
            },
        ]

        refreshTabGroupObservationIfNeeded()
        refreshKeyController()
        rebuild()
    }

    deinit {
        tabGroupWindowsObservation?.invalidate()
        let center = NotificationCenter.default
        keyWindowObservers.forEach { center.removeObserver($0) }
    }

    // MARK: Tab Group Observation

    /// (Re)establishes KVO on the owning window's tab group. The tab group a window
    /// belongs to can change (e.g. a tab is dragged into or out of this window), so this
    /// is re-checked whenever any window becomes key rather than just once at init.
    private func refreshTabGroupObservationIfNeeded() {
        guard let tabGroup = owningWindow?.tabGroup else { return }
        guard observedTabGroup !== tabGroup else { return }

        observedTabGroup = tabGroup
        tabGroupWindowsObservation?.invalidate()
        tabGroupWindowsObservation = tabGroup.observe(
            \.windows,
             options: [.new]
        ) { [weak self] _, _ in
            self?.rebuild()
        }
    }

    private func refreshKeyController() {
        keyControllerID = NSApp.keyWindow
            .flatMap { $0.windowController as? TerminalController }
            .map(ObjectIdentifier.init)
    }

    // MARK: Row Derivation

    private func rebuild() {
        guard let owningWindow else {
            rows = []
            surfaceTreeCancellables = [:]
            return
        }

        let windows = owningWindow.tabGroup?.windows ?? [owningWindow]
        let controllers = windows.compactMap { $0.windowController as? TerminalController }

        rows = controllers.map { controller in
            let surfaces = Array(controller.surfaceTree)
            let children = TerminalSidebarChildVisibility.shouldShowChildren(surfaceCount: surfaces.count)
                ? surfaces.map { Row.Child(id: $0.id, surface: $0) }
                : []
            return Row(id: ObjectIdentifier(controller), controller: controller, children: children)
        }

        subscribeToSurfaceTrees(of: controllers)
    }

    /// Subscribes to each controller's split-tree changes so splits being added or removed
    /// re-derive the child rows. Deferred to the next main-queue turn so the tree we read
    /// back out has already finished updating (avoids racing `@Published`'s willSet timing).
    private func subscribeToSurfaceTrees(of controllers: [TerminalController]) {
        let currentIDs = Set(controllers.map(ObjectIdentifier.init))
        surfaceTreeCancellables = surfaceTreeCancellables.filter { currentIDs.contains($0.key) }

        for controller in controllers {
            let id = ObjectIdentifier(controller)
            guard surfaceTreeCancellables[id] == nil else { continue }
            surfaceTreeCancellables[id] = controller.$surfaceTree
                .dropFirst()
                .receive(on: DispatchQueue.main)
                .sink { [weak self] _ in
                    self?.rebuild()
                }
        }
    }
}
