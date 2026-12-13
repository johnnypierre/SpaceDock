import SwiftUI
import UniformTypeIdentifiers

/// Files dragged from the Finder onto the preview; `DockInteraction` decides where they go.
struct FileDrop: DropDelegate {
    static let types: [UTType] = [.fileURL]

    let interaction: DockInteraction
    let size: CGSize

    func dropUpdated(info: DropInfo) -> DropProposal? {
        DropProposal(operation: interaction.filesHovered(at: info.location, in: size) ? .copy : .forbidden)
    }

    func dropExited(info: DropInfo) {
        interaction.filesExited()
    }

    func performDrop(info: DropInfo) -> Bool {
        interaction.dropFiles(info.itemProviders(for: Self.types), at: info.location, in: size)
    }
}
