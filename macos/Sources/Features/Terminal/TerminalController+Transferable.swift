#if canImport(AppKit)
import AppKit
#endif
import CoreTransferable
import UniformTypeIdentifiers

/// Conformance to `Transferable` enables drag-and-drop of tabs in the terminal sidebar (see
/// `TerminalSidebarRow.swift`). Mirrors `Ghostty.SurfaceView`'s conformance in
/// `SurfaceView+Transferable.swift`.
extension TerminalController: Transferable {
    static var transferRepresentation: some TransferRepresentation {
        DataRepresentation(contentType: .ghosttyTerminalTabId) { controller in
            withUnsafeBytes(of: controller.id.uuid) { Data($0) }
        } importing: { data in
            guard data.count == 16 else {
                throw TransferError.invalidData
            }

            let uuid = data.withUnsafeBytes {
                $0.load(as: UUID.self)
            }

            guard let imported = await Self.find(uuid: uuid) else {
                throw TransferError.invalidData
            }

            return imported
        }
    }

    enum TransferError: Error {
        case invalidData
    }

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
