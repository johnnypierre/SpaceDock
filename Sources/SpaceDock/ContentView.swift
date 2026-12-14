import AppKit
import SwiftUI

/// The questions the window asks, and the open panel of Add Apps or Folders.
struct Dialogs {
    var confirmRestore = false
    var backupToRestore: DockBackup?
    var layout = LayoutPrompts()
    var confirmReload = false
    var addingFiles = false

    var isPresenting: Bool {
        confirmRestore || layout.isPresenting || confirmReload || addingFiles
    }
}

struct ContentView: View {
    @ObservedObject var model: DockModel

    var body: some View {
        DockCanvas(model: model)
            .toolbar { toolbar }
            .confirmationDialog(
                model.dialogs.backupToRestore?.confirmationTitle ?? "",
                isPresented: $model.dialogs.confirmRestore,
                presenting: model.dialogs.backupToRestore
            ) { backup in
                Button("Restore and Restart Dock") { model.restore(backup) }
                Button("Cancel", role: .cancel) {}
            } message: { backup in
                Text(backup.confirmationMessage(unappliedChanges: model.dirty))
            }
            .layoutDialogs(model: model, prompts: $model.dialogs.layout)
            .confirmationDialog("Discard changes?", isPresented: $model.dialogs.confirmReload) {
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

    /// History on the left; on the right, the occasional actions as icons (add, reload, restore, layouts),
    /// then Apply on its own as the one prominent button.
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
        ToolbarItem(placement: .primaryAction) {
            Button {
                AddFilesPanel.show(adding: model)
            } label: {
                Label("Add Apps or Folders", systemImage: "plus")
            }
            .help("Add apps, folders or files to the Dock")
        }
        ToolbarItemGroup(placement: .primaryAction) {
            Button {
                if model.dirty { model.dialogs.confirmReload = true } else { model.reload() }
            } label: {
                Label("Reload", systemImage: "arrow.clockwise")
            }
            .help("Reload the current Dock, discarding unapplied changes")
            RestoreMenu(model: model) {
                model.dialogs.backupToRestore = $0
                model.dialogs.confirmRestore = true
            }
            LayoutsMenu(model: model, prompts: $model.dialogs.layout)
        }
        if #available(macOS 26.0, *) {
            // Keeps Apply out of the capsule shared by the icons before it.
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
                ForEach(model.transientApps) { app in
                    transientView(app, in: layout)
                }
                ForEach(model.apps + model.others) { tile in
                    tileView(tile, in: layout, canvas: size)
                }
                tray(interaction.tray(in: size))
                if let drag = interaction.drag, case .new(let kind) = drag.payload {
                    // A spacer pulled from the tray: it follows the pointer until released.
                    SpacerBlock(kind: kind, tileSize: layout.tileSize, vertical: layout.edge.isVertical)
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
            .onDrop(of: FileDrop.types, delegate: FileDrop(interaction: interaction, size: size))
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { interaction.pointerMoved(from: $0.startLocation, to: $0.location, in: size) }
                    .onEnded { interaction.pointerReleased(from: $0.startLocation, in: size) }
            )
            .onAppear { DemoTour.canvasFrame = geo.frame(in: .global) }
            .onChange(of: geo.frame(in: .global)) { DemoTour.canvasFrame = $0 }
        }
        .frame(minWidth: interaction.minimumSize.width, minHeight: interaction.minimumSize.height)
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
        let radius = min(22, (layout.edge.isVertical ? layout.bar.width : layout.bar.height) * 0.28)
        RoundedRectangle(cornerRadius: radius)
            .fill(Color.white.opacity(0.18))
            .overlay(RoundedRectangle(cornerRadius: radius).strokeBorder(Color.white.opacity(0.3), lineWidth: 1))
            .frame(width: layout.bar.width, height: layout.bar.height)
            .position(x: layout.bar.midX, y: layout.bar.midY)
            .animation(Self.slide, value: layout.bar)
        if let separator = layout.transientSeparator {
            separatorLine(separator, vertical: layout.edge.isVertical)
        }
        if let separator = layout.separator {
            separatorLine(separator, vertical: layout.edge.isVertical)
        }
    }

    private func separatorLine(_ separator: CGRect, vertical: Bool) -> some View {
        RoundedRectangle(cornerRadius: 1)
            .fill(Color.white.opacity(0.4))
            .frame(width: vertical ? separator.width - 14 : 1, height: vertical ? 1 : separator.height - 14)
            .position(x: separator.midX, y: separator.midY)
            .animation(Self.slide, value: separator)
    }

    private func tileView(_ tile: DockTile, in layout: DockLayout, canvas: CGSize) -> some View {
        let drag = interaction.drag.flatMap { $0.tileIDs.contains(tile.id) ? $0 : nil }
        let frame = layout.frames[tile.id] ?? .zero
        let center = drag?.center(of: tile.id, in: layout) ?? CGPoint(x: frame.midX, y: frame.midY)
        let leaving = drag != nil && drag?.target == nil
        // Under the tile, unless that runs off the bottom of the drawing area: a tile pulled off the end
        // of a Dock on the side can come close to it.
        let labelBelow = center.y + layout.tileSize / 2 + DockLayout.cellPadding + 32 <= canvas.height
        // A flexible spacer in the Dock stretches with its frame; the one being dragged is back to its compact size.
        let stretched = tile.kind == .flexSpacer && drag == nil
            ? (layout.edge.isVertical ? frame.height : frame.width) - 2 * DockLayout.cellPadding : nil
        return TileView(
            tile: tile, size: layout.tileSize, selected: model.selection.contains(tile.id),
            vertical: layout.edge.isVertical, along: stretched
        )
            .opacity(leaving ? 0.55 : 1)
            .overlay(alignment: labelBelow ? .bottom : .top) {
                // A single label for a group, under the pointer.
                if leaving, drag?.grabbedID == tile.id {
                    Text("Remove")
                        .font(.caption2.weight(.semibold))
                        .foregroundColor(.white)
                        .padding(.horizontal, 7)
                        .padding(.vertical, 2)
                        .background(Capsule().fill(Color.black.opacity(0.65)))
                        .fixedSize()
                        .offset(y: labelBelow ? 20 : -20)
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

    /// An open or recent app: dimmed, out of reach of the gesture, and only offered to be kept.
    private func transientView(_ app: TransientApp, in layout: DockLayout) -> some View {
        let frame = layout.frames[app.id] ?? .zero
        let center = CGPoint(x: frame.midX, y: frame.midY)
        return TileView(tile: app.tile, size: layout.tileSize, selected: false, vertical: layout.edge.isVertical)
            .opacity(0.45)
            .contextMenu {
                Button("Keep in Dock") { model.keep(app) }
            }
            .help(Self.help(for: app))
            .position(center)
            .animation(Self.slide, value: center)
    }

    private static func help(for app: TransientApp) -> String {
        switch app.entry.reason {
        case .open:
            return String(localized: "\(app.tile.label) is open but not kept in the Dock. Right-click to keep it.")
        case .recent:
            return String(localized: "\(app.tile.label) was used recently and is not kept in the Dock. Right-click to keep it.")
        }
    }

    @ViewBuilder
    private func menu(for tile: DockTile) -> some View {
        // New spacers go right after the clicked item.
        ForEach(TileKind.spacers, id: \.self) { kind in
            Button(kind.addTitle) { model.insertSpacer(kind, nextTo: tile.id, after: true) }
        }
        if tile.kind != .item {
            Divider()
            ForEach(TileKind.spacers.filter { $0 != tile.kind }, id: \.self) { kind in
                Button(kind.convertTitle) { model.convertSpacer(tile.id, to: kind) }
            }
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
                SpacerBlock(kind: cell.kind, tileSize: TrayLayout.blockSize, vertical: false)
                Text(verbatim: cell.kind.name)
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
    let vertical: Bool
    /// Length of a stretched spacer along the Dock; nil for its natural length.
    var along: CGFloat?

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
        case .spacer, .smallSpacer, .flexSpacer:
            SpacerBlock(kind: tile.kind, tileSize: size, vertical: vertical, along: along)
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
/// A flexible one carries an arrow along the Dock, to tell it from the other spacers.
private struct SpacerBlock: View {
    let kind: TileKind
    let width: CGFloat
    let height: CGFloat
    let vertical: Bool

    /// A spacer: its length runs along the Dock, `along` if it is stretched, its display length otherwise.
    init(kind: TileKind, tileSize: CGFloat, vertical: Bool, along: CGFloat? = nil) {
        let length = along ?? DockLayout.displayUnits(of: kind) * tileSize
        self.kind = kind
        self.vertical = vertical
        width = vertical ? tileSize : length
        height = vertical ? length : tileSize
    }

    var body: some View {
        RoundedRectangle(cornerRadius: min(8, width * 0.3))
            .strokeBorder(style: StrokeStyle(lineWidth: 1, dash: [4, 3]))
            .foregroundColor(Color.white.opacity(0.6))
            .background(RoundedRectangle(cornerRadius: min(8, width * 0.3)).fill(Color.white.opacity(0.06)))
            .overlay {
                if kind == .flexSpacer {
                    Image(systemName: vertical ? "arrow.up.and.down" : "arrow.left.and.right")
                        .font(.system(size: min(width, height) * 0.36, weight: .medium))
                        .foregroundColor(Color.white.opacity(0.6))
                }
            }
            .frame(width: width, height: height)
    }
}

extension TileKind {
    /// Menu titles: written out as literals so that they stay in the strings files.
    var addTitle: LocalizedStringKey {
        switch self {
        case .spacer: return "Add Spacer"
        case .smallSpacer: return "Add Small Spacer"
        case .flexSpacer: return "Add Flexible Spacer"
        case .item: return ""
        }
    }

    var convertTitle: LocalizedStringKey {
        switch self {
        case .spacer: return "Convert to Spacer"
        case .smallSpacer: return "Convert to Small Spacer"
        case .flexSpacer: return "Convert to Flexible Spacer"
        case .item: return ""
        }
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
