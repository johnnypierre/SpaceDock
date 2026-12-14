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
            case tiles([UUID], grabbed: UUID)   // items already in the Dock, in display order
            case new(TileKind)                  // a spacer pulled from the tray
            case files([DockSection])           // files from the Finder: the section of each one not yet in the Dock
        }

        let payload: Payload
        /// Where the gesture started, to recognize a drag left hanging.
        let origin: CGPoint
        /// The dragged tiles, drawn side by side; empty for files, which the system draws.
        let kinds: [TileKind]
        /// Forced section: an app or a folder never changes section. Nil for spacers.
        let home: DockSection?
        /// Offset between the pointer and the center of the dragged row when it was grabbed.
        let grab: CGSize
        /// Center of the dragged row.
        var center: CGPoint
        /// Where the items would land if released; nil outside the Dock.
        var target: Target?

        var tileIDs: [UUID] {
            if case .tiles(let ids, _) = payload { return ids }
            return []
        }

        /// The tile under the pointer.
        var grabbedID: UUID? {
            if case .tiles(_, let grabbed) = payload { return grabbed }
            return nil
        }

        /// What the gap opened in `section` is made of.
        func gap(in section: DockSection) -> [TileKind] {
            if case .files(let sections) = payload {
                return sections.filter { $0 == section }.map { _ in .item }
            }
            return kinds
        }

        func center(of id: UUID, in layout: DockLayout) -> CGPoint? {
            guard let index = tileIDs.firstIndex(of: id) else { return nil }
            return layout.edge.moving(center, by: DockLayout.rowOffsets(of: kinds, tileSize: layout.tileSize)[index])
        }
    }

    /// Distance beyond which a press becomes a drag rather than a click.
    private static let dragThreshold: CGFloat = 4

    @Published private(set) var drag: Drag?
    /// The modifier keys of a click. Replaced in tests, which must not depend on the keys held while they run.
    var clickModifiers: () -> NSEvent.ModifierFlags = DockInteraction.currentClickModifiers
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
        let dragged = Set(drag?.tileIDs ?? [])
        func slots(_ section: DockSection) -> [DockLayout.Slot] {
            var slots = model.tiles(in: section)
                .filter { !dragged.contains($0.id) }
                .map { DockLayout.Slot(id: $0.id, kind: $0.kind) }
            if let drag, let target = drag.target, target.section == section {
                let gap = drag.gap(in: section).map { DockLayout.Slot(id: nil, kind: $0) }
                slots.insert(contentsOf: gap, at: min(target.index, slots.count))
            }
            return slots
        }
        // Open and recent apps take room, but never move: no gap opens among them.
        let transient = model.transientApps.map { DockLayout.Slot(id: $0.id, kind: .item) }
        return DockLayout(apps: slots(.apps), transient: transient, others: slots(.others), in: size, edge: model.edge)
    }

    /// The smallest drawing area, on the screen of the key window.
    var minimumSize: CGSize {
        func slots(_ tiles: [DockTile]) -> [DockLayout.Slot] {
            tiles.map { DockLayout.Slot(id: $0.id, kind: $0.kind) }
        }
        let room = DockLayout.minimumRoom(
            apps: slots(model.apps), transient: slots(model.transientApps.map(\.tile)), others: slots(model.others)
        )
        return Self.minimumSize(edge: model.edge, room: room, screenHeight: NSScreen.main?.visibleFrame.height)
    }

    /// Height of the title bar and toolbar above the drawing area: 66 points with the unified toolbar
    /// on macOS 27, less on earlier versions, rounded up.
    static let windowChrome: CGFloat = 72

    /// At the bottom, the size the window has always had. On the side, enough height for every tile
    /// at its smallest (`room`), as a Dock there runs down the height of the window, but no more than
    /// the screen can show: past that, the bottom of the window would run off the screen. The tiles that
    /// don't fit then overflow the drawing area, which beats a window that can't be seen whole.
    static func minimumSize(edge: DockEdge, room: CGFloat, screenHeight: CGFloat?) -> CGSize {
        guard edge.isVertical else { return CGSize(width: 900, height: 360) }
        let height = max(560, room)
        guard let screenHeight else { return CGSize(width: 640, height: height) }
        return CGSize(width: 640, height: min(height, screenHeight - windowChrome))
    }

    func tray(in size: CGSize) -> TrayLayout {
        TrayLayout(in: size, edge: model.edge)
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
        case (.tiles(let ids, _), let target?):
            model.move(ids, to: target.section, at: target.index)
        case (.tiles(let ids, _), nil):
            model.remove(Set(ids))
        case (.new(let kind), let target?):
            model.insertSpacer(kind, in: target.section, at: target.index)
        case (.new, nil), (.files, _):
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
            model.select(tile.id, selectionChange())
        } else if let kind = tray(in: size).kind(at: point) {
            model.addSpacer(kind)
        } else {
            model.deselectAll()
        }
    }

    /// ⌘-click toggles a tile, ⇧-click extends the selection.
    private func selectionChange() -> DockModel.SelectionChange {
        let flags = clickModifiers()
        if flags.contains(.command) { return .toggle }
        if flags.contains(.shift) { return .extend }
        return .replace
    }

    /// Read on the click itself rather than on the keyboard: the guided tour's fake events carry none,
    /// whatever keys are down.
    private static func currentClickModifiers() -> NSEvent.ModifierFlags {
        if let event = NSApp.currentEvent, event.type == .leftMouseUp || event.type == .leftMouseDown {
            return event.modifierFlags
        }
        return NSEvent.modifierFlags
    }

    private func beginDrag(at start: CGPoint, in size: CGSize) -> Drag? {
        let layout = layout(in: size, for: nil)
        if let tile = tile(at: start, in: layout), let frame = layout.frames[tile.id],
           let section = model.section(of: tile.id) {
            let tiles = draggedTiles(grabbing: tile, in: section)
            let ids = tiles.map(\.id)
            let kinds = tiles.map(\.kind)
            // The dragged tiles close up into a row, the grabbed one staying under the pointer.
            let offset = DockLayout.rowOffsets(of: kinds, tileSize: layout.tileSize)[ids.firstIndex(of: tile.id) ?? 0]
            var anchor = CGPoint(x: frame.midX, y: frame.midY)
            // A stretched flexible spacer is longer than the block that follows the pointer: that block
            // is centered under it, not left where the middle of the stretched one was.
            if (layout.edge.isVertical ? frame.height : frame.width) > DockLayout.displayCellLength(of: tile.kind, tileSize: layout.tileSize) {
                anchor = layout.edge.moving(anchor, by: layout.edge.along(start) - layout.edge.along(anchor))
            }
            let center = layout.edge.moving(anchor, by: -offset)
            return Drag(
                payload: .tiles(ids, grabbed: tile.id), origin: start, kinds: kinds,
                home: kinds.contains(.item) ? section : nil,
                grab: CGSize(width: start.x - center.x, height: start.y - center.y),
                center: center,
                // The gap first opens where the dragged tiles were.
                target: Target(section: section, index: model.tiles(in: section).prefix { !ids.contains($0.id) }.count)
            )
        }
        if let kind = tray(in: size).kind(at: start) {
            return Drag(payload: .new(kind), origin: start, kinds: [kind], home: nil, grab: .zero, center: start, target: nil)
        }
        return nil
    }

    /// The selected tiles move together when they are all in the section of the grabbed one;
    /// otherwise the grabbed tile moves alone and becomes the selection, as with a single tile.
    private func draggedTiles(grabbing tile: DockTile, in section: DockSection) -> [DockTile] {
        let selected = model.selectedTiles
        if model.selection.contains(tile.id), selected.allSatisfy({ model.section(of: $0.id) == section }) {
            return selected
        }
        model.select(tile.id)
        return [tile]
    }

    private func tile(at point: CGPoint, in layout: DockLayout) -> DockTile? {
        (model.apps + model.others).first { layout.frames[$0.id]?.contains(point) == true }
    }

    private func target(for drag: Drag, in layout: DockLayout) -> Target? {
        guard layout.dropZone.contains(drag.center) else { return nil }
        let section = drag.home ?? layout.section(at: drag.center)
        let rest = model.tiles(in: section).map(\.id).filter { !drag.tileIDs.contains($0) }
        return Target(section: section, index: layout.insertionIndex(at: drag.center, among: rest))
    }

    // MARK: - Files from the Finder

    /// Files dragged from the Finder over the preview: the Dock opens a gap where they would go, as for
    /// a spacer pulled from the tray. Returns false outside the Dock, where they can't be dropped.
    func filesHovered(at location: CGPoint, in size: CGSize) -> Bool {
        var drag: Drag
        if let current = self.drag, case .files = current.payload {
            drag = current
        } else {
            drag = fileDrag(Self.draggedFileURLs(), at: location)
        }
        drag.center = location
        drag.target = target(for: drag, in: layout(in: size, for: nil))
        self.drag = drag
        return drag.target != nil
    }

    func filesExited() {
        if let drag, case .files = drag.payload {
            self.drag = nil
        }
    }

    /// Adds the dropped files where the pointer is. When they belong to both sections, those of the
    /// section under the pointer go there, and the others at the end of their own section.
    func dropFiles(_ providers: [NSItemProvider], at location: CGPoint, in size: CGSize) -> Bool {
        guard !providers.isEmpty, layout(in: size, for: nil).dropZone.contains(location) else {
            filesExited()
            return false
        }
        Task { @MainActor in
            var urls: [URL] = []
            for provider in providers {
                if let url = await Self.fileURL(from: provider) { urls.append(url) }
            }
            filesExited()
            let drop = fileDrag(urls, at: location)
            guard !urls.isEmpty, let target = target(for: drop, in: layout(in: size, for: nil)) else { return }
            model.add(urls, in: target.section, at: target.index)
        }
        return true
    }

    /// A drag of files, bound to a section when the files not yet in the Dock all belong to the same one.
    /// Files already in the Dock open no gap: on drop, they are only selected.
    private func fileDrag(_ urls: [URL], at location: CGPoint) -> Drag {
        let sections = urls.filter { !model.contains($0) }.map(DockTile.section(for:))
        let home = sections.first.flatMap { first in sections.allSatisfy { $0 == first } ? first : nil }
        return Drag(payload: .files(sections), origin: location, kinds: [], home: home, grab: .zero, center: location, target: nil)
    }

    /// Files being dragged over the window, read from the drag pasteboard: their type decides the section,
    /// and so where the gap opens, before they are dropped.
    private static func draggedFileURLs() -> [URL] {
        let objects = NSPasteboard(name: .drag).readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true])
        return (objects as? [URL] ?? []).compactMap { ($0 as NSURL).filePathURL }
    }

    /// The Finder may hand over a file reference URL (file:///.file/id=…): it is turned into a path.
    private static func fileURL(from provider: NSItemProvider) async -> URL? {
        await withCheckedContinuation { continuation in
            _ = provider.loadObject(ofClass: URL.self) { url, _ in
                continuation.resume(returning: url.flatMap { ($0 as NSURL).filePathURL })
            }
        }
    }
}
