#if canImport(AppKit)
import AppKit
#endif
import UniformTypeIdentifiers

/// Identity helpers for dragging tabs within the terminal sidebar (see
/// `TerminalSidebarOutlineView`). The sidebar writes a tab's `id` UUID bytes to the pasteboard
/// under `ghosttyTerminalTabId` and looks the controller back up on drop.
extension TerminalController {
    @MainActor
    static func find(uuid: UUID) -> Self? {
        TerminalController.all.first { $0.id == uuid } as? Self
    }
}

extension UTType {
    /// A format that encodes the bare UUID only for a terminal tab. This can be used if you
    /// have a way to look up a tab's controller by ID (see `TerminalController.find(uuid:)`).
    static let ghosttyTerminalTabId = UTType(exportedAs: "com.mitchellh.ghosttyTerminalTabId")
}

#if canImport(AppKit)
extension NSPasteboard.PasteboardType {
    /// Pasteboard type for dragging terminal tab IDs.
    static let ghosttyTerminalTabId = NSPasteboard.PasteboardType(UTType.ghosttyTerminalTabId.identifier)
}
#endif
