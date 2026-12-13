import AppKit
import Combine

/// Clicks and drag and drop in the preview. The model does not change during a drag:
/// only the display parts under the pointer, and the edit is made once, on release.
final class DockInteraction: ObservableObject {
    struct Target: Equatable {
        let section: DockSection
        /// Position in the section, counted without the dragged item.
        let index: Int
    }

    struct Drag {
        enum Payload {
            case tile(UUID)      // an item already in the Dock
            case new(TileKind)   // a spacer pulled from the tray
        }

        let payload: Payload
        /// Where the gesture started, to recognize a drag left hanging.
        let origin: CGPoint
        let kind: TileKind
        /// Forced section: an app or a folder never changes section. Nil for a spacer.
        let home: DockSection?
        /// Offset between the pointer and the center of the item when it was grabbed.
        let grab: CGSize
        var center: CGPoint
        /// Where the item would land if released; nil outside the Dock.
        var target: Target?

        var tileID: UUID? {
            if case .tile(let id) = payload { return id }
            return nil
        }
    }

    /// Distance beyond which a press becomes a drag rather than a click.
    private static let dragThreshold: CGFloat = 4

    @Published private(set) var drag: Drag?
    private let model: DockModel
    private var resignObserver: NSObjectProtocol?

    init(model: DockModel) {
        self.model = model
        // An interrupted gesture (switching apps, for instance) ends without notice: drop the drag.
        resignObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.didResignActiveNotification, object: nil, queue: .main
        ) { [weak self] _ in
            self?.drag = nil
        }
    }

    deinit {
        if let resignObserver { NotificationCenter.default.removeObserver(resignObserver) }
    }

    /// The Dock as it should be displayed: without the dragged item, with a gap at its destination.
    func layout(in size: CGSize) -> DockLayout {
        layout(in: size, for: drag)
    }

    private func layout(in size: CGSize, for drag: Drag?) -> DockLayout {
        func slots(_ section: DockSection) -> [DockLayout.Slot] {
            var slots = model.tiles(in: section)
                .filter { $0.id != drag?.tileID }
                .map { DockLayout.Slot(id: $0.id, kind: $0.kind) }
            if let drag, let target = drag.target, target.section == section {
                slots.insert(DockLayout.Slot(id: nil, kind: drag.kind), at: min(target.index, slots.count))
            }
            return slots
        }
        return DockLayout(apps: slots(.apps), others: slots(.others), in: size)
    }

    // MARK: - Pointer

    func pointerMoved(from start: CGPoint, to location: CGPoint, in size: CGSize) {
        discardStaleDrag(for: start)
        if drag == nil {
            guard hypot(location.x - start.x, location.y - start.y) >= Self.dragThreshold else { return }
            drag = beginDrag(at: start, in: size)
        }
        guard var drag else { return }
        drag.center = CGPoint(x: location.x - drag.grab.width, y: location.y - drag.grab.height)
        // The destination is read on the Dock without the gap: it then depends on the pointer alone,
        // and the gap opens centered under the dragged item, without flickering.
        var closed = drag
        closed.target = nil
        drag.target = target(for: drag, in: layout(in: size, for: closed))
        self.drag = drag
    }

    func pointerReleased(from start: CGPoint, in size: CGSize) {
        discardStaleDrag(for: start)
        guard let drag else {
            click(at: start, in: size)
            return
        }
        self.drag = nil
        switch (drag.payload, drag.target) {
        case (.tile(let id), let target?):
            model.move(id, to: target.section, at: target.index)
        case (.tile(let id), nil):
            model.remove(id)
        case (.new(let kind), let target?):
            model.insertSpacer(kind, in: target.section, at: target.index)
        case (.new, nil):
            break
        }
    }

    /// Drops a drag whose gesture was interrupted without ending: it belongs to an earlier press.
    private func discardStaleDrag(for start: CGPoint) {
        if let drag, drag.origin != start {
            self.drag = nil
        }
    }

    private func click(at point: CGPoint, in size: CGSize) {
        if let tile = tile(at: point, in: layout(in: size, for: nil)) {
            model.selection = tile.id
        } else if let kind = TrayLayout(in: size).kind(at: point) {
            model.addSpacer(kind)
        } else {
            model.selection = nil
        }
    }

    private func beginDrag(at start: CGPoint, in size: CGSize) -> Drag? {
        let layout = layout(in: size, for: nil)
        if let tile = tile(at: start, in: layout), let frame = layout.frames[tile.id],
           let section = model.section(of: tile.id),
           let index = model.tiles(in: section).firstIndex(where: { $0.id == tile.id }) {
            model.selection = tile.id
            return Drag(
                payload: .tile(tile.id), origin: start, kind: tile.kind,
                home: tile.kind == .item ? section : nil,
                grab: CGSize(width: start.x - frame.midX, height: start.y - frame.midY),
                center: CGPoint(x: frame.midX, y: frame.midY),
                // The gap first opens exactly where the item was.
                target: Target(section: section, index: index)
            )
        }
        if let kind = TrayLayout(in: size).kind(at: start) {
            return Drag(payload: .new(kind), origin: start, kind: kind, home: nil, grab: .zero, center: start, target: nil)
        }
        return nil
    }

    private func tile(at point: CGPoint, in layout: DockLayout) -> DockTile? {
        (model.apps + model.others).first { layout.frames[$0.id]?.contains(point) == true }
    }

    private func target(for drag: Drag, in layout: DockLayout) -> Target? {
        guard layout.dropZone.contains(drag.center) else { return nil }
        let section: DockSection
        if let home = drag.home {
            section = home
        } else if let separator = layout.separator, drag.center.x > separator.midX {
            section = .others
        } else {
            section = .apps
        }
        let rest = model.tiles(in: section).map(\.id).filter { $0 != drag.tileID }
        return Target(section: section, index: layout.insertionIndex(at: drag.center.x, among: rest))
    }
}
