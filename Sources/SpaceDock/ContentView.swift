import AppKit
import SwiftUI

struct ContentView: View {
    @ObservedObject var model: DockModel
    @State private var confirmRestore = false
    @State private var confirmReload = false

    var body: some View {
        DockCanvas(model: model)
            .frame(minWidth: 900, minHeight: 360)
            .toolbar { toolbar }
            .confirmationDialog("Restore the last backup?", isPresented: $confirmRestore) {
                Button("Restore and Restart Dock") { model.restoreLastBackup() }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("The Dock will go back to how it was before the last apply. Its current state is backed up, so restoring again brings it back."
                     + (model.dirty ? " Unapplied changes will be lost." : ""))
            }
            .confirmationDialog("Discard changes?", isPresented: $confirmReload) {
                Button("Reload", role: .destructive) { model.reload() }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("Unapplied changes will be lost.")
            }
            .confirmationDialog("The Dock has changed", isPresented: $model.conflict) {
                Button("Overwrite Anyway", role: .destructive) { model.apply(force: true) }
                Button("Reload Current Dock") { model.reload() }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("The Dock was modified since SpaceDock loaded it. Applying would overwrite those changes; reloading discards the changes made here.")
            }
            .alert("Error", isPresented: Binding(
                get: { model.errorMessage != nil },
                set: { if !$0 { model.errorMessage = nil } }
            )) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(model.errorMessage ?? "")
            }
    }

    /// History on the left; on the right, the two occasional actions as icons, then Apply on its own
    /// as the one prominent button.
    @ToolbarContentBuilder
    private var toolbar: some ToolbarContent {
        ToolbarItemGroup(placement: .navigation) {
            Button {
                model.undo()
            } label: {
                Label("Undo", systemImage: "arrow.uturn.backward")
            }
            .disabled(!model.canUndo)
            .help("Undo the last change")
            Button {
                model.redo()
            } label: {
                Label("Redo", systemImage: "arrow.uturn.forward")
            }
            .disabled(!model.canRedo)
            .help("Redo the undone change")
        }
        ToolbarItemGroup(placement: .primaryAction) {
            Button {
                if model.dirty { confirmReload = true } else { model.reload() }
            } label: {
                Label("Reload", systemImage: "arrow.clockwise")
            }
            .help("Reload the current Dock, discarding unapplied changes")
            Button {
                confirmRestore = true
            } label: {
                Label("Restore Last Backup", systemImage: "clock.arrow.circlepath")
            }
            .disabled(!model.hasBackup)
            .help(model.hasBackup
                  ? "Restore the Dock as it was before the last apply"
                  : "No backup yet: one is saved each time you apply")
        }
        if #available(macOS 26.0, *) {
            // Keeps Apply out of the capsule shared by the two icons.
            ToolbarSpacer(.fixed, placement: .primaryAction)
        }
        ToolbarItem(placement: .primaryAction) {
            // No confirmation: the click is the decision, and the write is backed up and reversible.
            // `apply()` still stops and asks if the Dock was modified elsewhere.
            Button("Apply") { model.apply() }
            .buttonStyle(.borderedProminent)
            .disabled(!model.dirty)
            .help(model.dirty ? "Write these changes to the Dock and restart it" : "No changes to apply")
        }
    }
}

// MARK: - Preview

/// Drawing area: the Dock, the spacer tray, and the item being dragged.
/// Everything is positioned by hand (see `DockLayout`), so we always know what is under the pointer.
private struct DockCanvas: View {
    @ObservedObject var model: DockModel
    @StateObject private var interaction: DockInteraction
    @ObservedObject private var pointer = DemoTour.pointer

    init(model: DockModel) {
        self.model = model
        _interaction = StateObject(wrappedValue: DockInteraction(model: model))
    }

    var body: some View {
        GeometryReader { geo in
            let size = geo.size
            let layout = interaction.layout(in: size)
            ZStack {
                dock(layout)
                ForEach(model.apps + model.others) { tile in
                    tileView(tile, in: layout)
                }
                tray(TrayLayout(in: size))
                if let drag = interaction.drag, drag.tileID == nil {
                    // A spacer pulled from the tray: it follows the pointer until released.
                    SpacerBlock(width: DockLayout.units(of: drag.kind) * layout.tileSize, height: layout.tileSize)
                        .shadow(color: .black.opacity(0.35), radius: 8, y: 4)
                        .position(drag.center)
                        .zIndex(1)
                }
                if let location = pointer.location {
                    DemoCursor(pressed: pointer.pressed).position(location).zIndex(2)
                }
            }
            .frame(width: size.width, height: size.height)
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { interaction.pointerMoved(from: $0.startLocation, to: $0.location, in: size) }
                    .onEnded { interaction.pointerReleased(from: $0.startLocation, in: size) }
            )
            .onAppear { DemoTour.canvasFrame = geo.frame(in: .global) }
            .onChange(of: geo.frame(in: .global)) { DemoTour.canvasFrame = $0 }
        }
        .background(
            LinearGradient(
                colors: [Color(red: 0.16, green: 0.22, blue: 0.42), Color(red: 0.45, green: 0.25, blue: 0.5)],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
        )
    }

    private static let slide = Animation.easeInOut(duration: 0.18)

    @ViewBuilder
    private func dock(_ layout: DockLayout) -> some View {
        let radius = min(22, layout.bar.height * 0.28)
        RoundedRectangle(cornerRadius: radius)
            .fill(Color.white.opacity(0.18))
            .overlay(RoundedRectangle(cornerRadius: radius).strokeBorder(Color.white.opacity(0.3), lineWidth: 1))
            .frame(width: layout.bar.width, height: layout.bar.height)
            .position(x: layout.bar.midX, y: layout.bar.midY)
            .animation(Self.slide, value: layout.bar)
        if let separator = layout.separator {
            RoundedRectangle(cornerRadius: 1)
                .fill(Color.white.opacity(0.4))
                .frame(width: 1, height: separator.height - 14)
                .position(x: separator.midX, y: separator.midY)
                .animation(Self.slide, value: separator)
        }
    }

    private func tileView(_ tile: DockTile, in layout: DockLayout) -> some View {
        let drag = interaction.drag.flatMap { $0.tileID == tile.id ? $0 : nil }
        let frame = layout.frames[tile.id] ?? .zero
        let center = drag?.center ?? CGPoint(x: frame.midX, y: frame.midY)
        let leaving = drag != nil && drag?.target == nil
        return TileView(tile: tile, size: layout.tileSize, selected: model.selection == tile.id)
            .opacity(leaving ? 0.55 : 1)
            .overlay(alignment: .bottom) {
                if leaving {
                    Text("Remove")
                        .font(.caption2.weight(.semibold))
                        .foregroundColor(.white)
                        .padding(.horizontal, 7)
                        .padding(.vertical, 2)
                        .background(Capsule().fill(Color.black.opacity(0.65)))
                        .fixedSize()
                        .offset(y: 20)
                }
            }
            .scaleEffect(drag == nil ? 1 : 1.08)
            .shadow(color: .black.opacity(drag == nil ? 0 : 0.35), radius: 8, y: 4)
            .contextMenu { menu(for: tile) }
            .help(tile.label)
            .position(center)
            .zIndex(drag == nil ? 0 : 1)
            // The dragged item follows the pointer without delay; the others slide to their new place.
            .animation(drag == nil ? Self.slide : nil, value: center)
    }

    @ViewBuilder
    private func menu(for tile: DockTile) -> some View {
        // New spacers go right after the clicked item.
        Button("Add Spacer") { model.insertSpacer(.spacer, nextTo: tile.id, after: true) }
        Button("Add Small Spacer") { model.insertSpacer(.smallSpacer, nextTo: tile.id, after: true) }
        switch tile.kind {
        case .spacer:
            Divider()
            Button("Convert to Small Spacer") { model.toggleSpacerSize(tile.id) }
        case .smallSpacer:
            Divider()
            Button("Convert to Spacer") { model.toggleSpacerSize(tile.id) }
        case .item:
            EmptyView()
        }
    }

    @ViewBuilder
    private func tray(_ tray: TrayLayout) -> some View {
        RoundedRectangle(cornerRadius: 16)
            .fill(Color.black.opacity(0.2))
            .overlay(RoundedRectangle(cornerRadius: 16).strokeBorder(Color.white.opacity(0.15), lineWidth: 1))
            .frame(width: tray.frame.width, height: tray.frame.height)
            .position(x: tray.frame.midX, y: tray.frame.midY)
        ForEach(tray.cells) { cell in
            VStack(spacing: 6) {
                SpacerBlock(
                    width: DockLayout.units(of: cell.kind) * TrayLayout.blockSize,
                    height: TrayLayout.blockSize
                )
                Text(cell.kind == .spacer ? "Spacer" : "Small spacer")
                    .font(.caption)
                    .foregroundColor(.white.opacity(0.85))
            }
            .frame(width: cell.frame.width, height: cell.frame.height)
            .help("Drag into the Dock, or click to add it after the selection")
            .position(x: cell.frame.midX, y: cell.frame.midY)
        }
    }
}

// MARK: - Tiles

private struct TileView: View {
    let tile: DockTile
    let size: CGFloat
    let selected: Bool

    var body: some View {
        content
            .padding(DockLayout.cellPadding)
            .background(
                RoundedRectangle(cornerRadius: size * 0.21)
                    .fill(selected ? Color.accentColor.opacity(0.45) : Color.clear)
            )
    }

    @ViewBuilder
    private var content: some View {
        switch tile.kind {
        case .spacer, .smallSpacer:
            SpacerBlock(width: DockLayout.units(of: tile.kind) * size, height: size)
        case .item:
            if let icon = tile.icon {
                Image(nsImage: icon)
                    .resizable()
                    .interpolation(.high)
                    .frame(width: size, height: size)
            } else {
                RoundedRectangle(cornerRadius: size * 0.21)
                    .fill(Color.white.opacity(0.25))
                    .frame(width: size, height: size)
                    .overlay(Image(systemName: "questionmark").foregroundColor(.white))
            }
        }
    }
}

/// An empty space, drawn with a dashed outline: invisible in the Dock, but here it has to be grabbable.
private struct SpacerBlock: View {
    let width: CGFloat
    let height: CGFloat

    var body: some View {
        RoundedRectangle(cornerRadius: min(8, width * 0.3))
            .strokeBorder(style: StrokeStyle(lineWidth: 1, dash: [4, 3]))
            .foregroundColor(Color.white.opacity(0.6))
            .background(RoundedRectangle(cornerRadius: min(8, width * 0.3)).fill(Color.white.opacity(0.06)))
            .frame(width: width, height: height)
    }
}

/// Fake cursor of the guided tour: the tip of the arrow sits on the given position,
/// and a halo shows when the button is held down.
private struct DemoCursor: View {
    let pressed: Bool

    var body: some View {
        let cursor = NSCursor.arrow
        ZStack {
            Circle()
                .fill(Color.white.opacity(0.3))
                .frame(width: 34, height: 34)
                .scaleEffect(pressed ? 1 : 0.4)
                .opacity(pressed ? 1 : 0)
                .animation(.easeOut(duration: 0.15), value: pressed)
            Image(nsImage: cursor.image)
                .offset(x: cursor.image.size.width / 2 - cursor.hotSpot.x, y: cursor.image.size.height / 2 - cursor.hotSpot.y)
        }
        .allowsHitTesting(false)
    }
}
