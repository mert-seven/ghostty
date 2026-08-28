import AppKit

extension TerminalRestorableState {
    /// Internal State we use to perform unit tests
    ///
    /// Since we can't really change the type of `TerminalRestorableState`
    /// due to `CodableBridge<TerminalRestorableState>` supporting secure coding,
    /// we use an internal type to perform migration and tests
    struct InternalState<ViewType: NSView & Codable & Identifiable>: Codable {
        // MARK: - Version 5 (1.2.3)
        let focusedSurface: String?
        let surfaceTree: SplitTree<ViewType>

        // MARK: - Version 7 (1.3.0)
        let effectiveFullscreenMode: FullscreenMode?
        let tabColor: TerminalTabColor?
        let titleOverride: String?

        // MARK: - Version 8
        /// The sidebar's last user-chosen width in points. `nil` means "use the default width"
        /// — this keeps state saved before the sidebar feature existed restoring cleanly.
        let sidebarWidth: Double?
        /// Whether the sidebar was collapsed. `nil` means "expanded" (the default).
        let sidebarCollapsed: Bool?

        // MARK: - Version 9
        /// This tab's sidebar folder, if any. `nil` means ungrouped, including all state saved
        /// before this feature existed.
        let folderID: UUID?
        /// A full snapshot of this tab group's folder registry, redundantly copied per window
        /// like every other field here (see `TerminalSidebarFolderStore`). `nil` means state
        /// saved before this feature existed; `[]` means the feature existed with zero folders.
        let folderRecords: [FolderRecord]?
    }
}

extension TerminalRestorableState.InternalState where ViewType == Ghostty.SurfaceView {
    init(from controller: TerminalController) {
        self.init(
            focusedSurface: controller.focusedSurface?.id.uuidString,
            surfaceTree: controller.surfaceTree,
            effectiveFullscreenMode: controller.fullscreenStyle?.fullscreenMode,
            tabColor: (controller.window as? TerminalWindow)?.tabColor,
            titleOverride: controller.titleOverride,
            sidebarWidth: controller.sidebarWidth,
            sidebarCollapsed: controller.sidebarCollapsed,
            folderID: controller.folderID,
            folderRecords: controller.folderStore.records,
        )
    }
}
