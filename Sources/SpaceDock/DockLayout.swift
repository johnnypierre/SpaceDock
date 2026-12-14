import CoreGraphics
import Foundation

/// Geometry of the preview: positions the Dock and its tiles in the drawing area, along the edge
/// the Dock sits on. "Along" is left to right at the bottom, top to bottom on the left or right.
struct DockLayout {
    /// A slot in the Dock: a tile, or part of the gap opened under the items being dragged (nil `id`).
    struct Slot {
        let id: UUID?
        let kind: TileKind
    }

    static let maxTileSize: CGFloat = 56
    static let minTileSize: CGFloat = 16
    static let cellPadding: CGFloat = 3
    static let spacing: CGFloat = 2
    static let barPadding: CGFloat = 8
    static let separatorWidth: CGFloat = 13
    static let margin: CGFloat = 24
    /// Thickness of the bar with tiles at their largest.
    static let maxBarHeight = maxTileSize + 2 * (cellPadding + barPadding)

    let edge: DockEdge
    let tileSize: CGFloat
    let bar: CGRect
    /// Between the apps and the folders.
    let separator: CGRect?
    /// Before the open and recent apps, which sit between the pinned apps and the folders.
    let transientSeparator: CGRect?
    let gap: CGRect?
    let frames: [UUID: CGRect]

    init(apps: [Slot], transient: [Slot] = [], others: [Slot], in size: CGSize, edge: DockEdge = .bottom) {
        let (units, fixed, flexible) = Self.measure(apps: apps, transient: transient, others: others)

        // Like the real Dock, tiles shrink when they don't all fit along the edge.
        let room = edge.isVertical ? size.height : size.width
        let fitting = units > 0
            ? ((room - 2 * Self.margin - fixed) / units).rounded(.down)
            : Self.maxTileSize
        let tileSize = min(Self.maxTileSize, max(Self.minTileSize, fitting))
        let cellThickness = tileSize + 2 * Self.cellPadding
        let natural = units * tileSize + fixed
        // With a flexible spacer, the bar takes the whole length and the flexible spacers share what is left.
        let length = flexible > 0 ? max(natural, room - 2 * Self.margin) : natural
        let stretch = flexible > 0 ? (length - natural) / CGFloat(flexible) : 0
        let thickness = cellThickness + 2 * Self.barPadding
        let across: CGFloat
        switch edge {
        case .bottom: across = Self.barCenterY(in: size) - thickness / 2
        case .left: across = Self.margin
        case .right: across = size.width - Self.margin - thickness
        }
        func rect(along: CGFloat, across: CGFloat, length: CGFloat, thickness: CGFloat) -> CGRect {
            edge.isVertical
                ? CGRect(x: across, y: along, width: thickness, height: length)
                : CGRect(x: along, y: across, width: length, height: thickness)
        }
        let start = (room - length) / 2
        let bar = rect(along: start, across: across, length: length, thickness: thickness)

        var position = start + Self.barPadding
        let cellAcross = across + Self.barPadding
        var frames: [UUID: CGRect] = [:]
        var gap: CGRect?
        func place(_ slot: Slot) {
            let cellLength = Self.cellLength(of: slot.kind, tileSize: tileSize) + (slot.kind == .flexSpacer ? stretch : 0)
            let frame = rect(along: position, across: cellAcross, length: cellLength, thickness: cellThickness)
            if let id = slot.id {
                frames[id] = frame
            } else {
                gap = gap.map { $0.union(frame) } ?? frame
            }
            position += cellLength + Self.spacing
        }
        func separate() -> CGRect {
            defer { position += Self.separatorWidth + Self.spacing }
            return rect(along: position, across: cellAcross, length: Self.separatorWidth, thickness: cellThickness)
        }
        apps.forEach(place)
        let transientSeparator = transient.isEmpty ? nil : separate()
        transient.forEach(place)
        let separator = others.isEmpty ? nil : separate()
        others.forEach(place)

        self.edge = edge
        self.tileSize = tileSize
        self.bar = bar
        self.separator = separator
        self.transientSeparator = transientSeparator
        self.gap = gap
        self.frames = frames
    }

    /// The length of the bar along the Dock when no spacer stretches: `units` tile sizes, plus `fixed`;
    /// and how many of the slots are flexible spacers, counted at their minimum in `units`.
    private static func measure(
        apps: [Slot], transient: [Slot], others: [Slot]
    ) -> (units: CGFloat, fixed: CGFloat, flexible: Int) {
        let slots = apps + transient + others
        let units = slots.reduce(0) { $0 + Self.units(of: $1.kind) }
        let separators = (transient.isEmpty ? 0 : 1) + (others.isEmpty ? 0 : 1)
        let elements = slots.count + separators
        let fixed = 2 * barPadding
            + CGFloat(slots.count) * 2 * cellPadding
            + CGFloat(separators) * separatorWidth
            + CGFloat(max(elements - 1, 0)) * spacing
        return (units, fixed, slots.filter { $0.kind == .flexSpacer }.count)
    }

    /// Room along the edge that the Dock needs with its tiles at their smallest, margins included.
    static func minimumRoom(apps: [Slot], transient: [Slot], others: [Slot]) -> CGFloat {
        let (units, fixed, _) = measure(apps: apps, transient: transient, others: others)
        return units * minTileSize + fixed + 2 * margin
    }

    /// Length of a tile along the Dock, in full tiles; for a flexible spacer, the least it takes.
    static func units(of kind: TileKind) -> CGFloat {
        switch kind {
        case .smallSpacer: return 0.5
        case .item, .spacer: return 1
        // Observed on the real Dock (macOS 27.3, at the bottom): with one flexible spacer among 10 apps and
        // 4 spacers, the Dock stretched to the full width of the screen and the spacer took all the room
        // left over, the icons keeping their size; with two, reported the same way. Assumed, not tested:
        // the room is split exactly equally between several; a Dock on the side stretches along its
        // height likewise; one among the folders does the same; and a Dock that is already full keeps
        // a minimum, taken to be the width of a small spacer.
        case .flexSpacer: return 0.5
        }
    }

    static func cellLength(of kind: TileKind, tileSize: CGFloat) -> CGFloat {
        units(of: kind) * tileSize + 2 * cellPadding
    }

    /// Length of a block drawn outside the Dock's layout (tray, tile following the pointer), in full tiles.
    /// A flexible spacer is shown as long as a full spacer, not at its minimum, which would hardly tell it
    /// from a small spacer; inside the Dock, `units(of:)` and the stretch decide.
    static func displayUnits(of kind: TileKind) -> CGFloat {
        kind == .flexSpacer ? 1 : units(of: kind)
    }

    static func displayCellLength(of kind: TileKind, tileSize: CGFloat) -> CGFloat {
        displayUnits(of: kind) * tileSize + 2 * cellPadding
    }

    /// Offsets along the Dock of tiles placed one after the other, from the center of the row they form:
    /// several dragged tiles follow the pointer as one row, each at its display length.
    static func rowOffsets(of kinds: [TileKind], tileSize: CGFloat) -> [CGFloat] {
        let lengths = kinds.map { displayCellLength(of: $0, tileSize: tileSize) }
        let total = lengths.reduce(0, +) + CGFloat(max(lengths.count - 1, 0)) * spacing
        var position = -total / 2
        return lengths.map { length in
            defer { position += length + spacing }
            return position + length / 2
        }
    }

    /// At the bottom, the Dock and the tray form a group centered vertically in the drawing area.
    static func barCenterY(in size: CGSize) -> CGFloat {
        let group = maxBarHeight + TrayLayout.gapBelowDock + TrayLayout.size.height
        return max(12, (size.height - group) / 2) + maxBarHeight / 2
    }

    /// Area where a dragged item is inserted into the Dock; beyond it, the item leaves the Dock.
    var dropZone: CGRect {
        edge.isVertical
            ? bar.insetBy(dx: -tileSize * 0.6, dy: -tileSize)
            : bar.insetBy(dx: -tileSize, dy: -tileSize * 0.6)
    }

    /// Insertion position among `ids` (the section without the dragged item) for an item centered at `point`.
    func insertionIndex(at point: CGPoint, among ids: [UUID]) -> Int {
        let position = edge.along(point)
        return ids.filter { id in frames[id].map { edge.along(CGPoint(x: $0.midX, y: $0.midY)) < position } ?? false }.count
    }

    /// The section a spacer dropped at `point` joins: the folders past the separator, or, when open
    /// and recent apps sit between the two sections, past their middle.
    func section(at point: CGPoint) -> DockSection {
        guard let separator else { return .apps }
        var boundary = edge.along(CGPoint(x: separator.midX, y: separator.midY))
        if let transientSeparator {
            boundary = (boundary + edge.along(CGPoint(x: transientSeparator.midX, y: transientSeparator.midY))) / 2
        }
        return edge.along(point) > boundary ? .others : .apps
    }
}

/// Tray: the box beside the Dock from which new spacers are pulled, one cell per kind of spacer.
struct TrayLayout {
    struct Cell: Identifiable {
        let kind: TileKind
        let frame: CGRect
        var id: TileKind { kind }
    }

    static let inset: CGFloat = 8
    static let cellWidth: CGFloat = 104
    static let size = CGSize(width: CGFloat(TileKind.spacers.count) * cellWidth + 2 * inset, height: 92)
    /// Larger than the overflow of `DockLayout.dropZone`, so the tray stays outside the Dock.
    static let gapBelowDock: CGFloat = 36
    static let blockSize: CGFloat = 40

    let frame: CGRect
    let cells: [Cell]

    /// Below a Dock at the bottom; beside a Dock on the left or right, centered in the room it leaves.
    init(in size: CGSize, edge: DockEdge = .bottom) {
        let origin: CGPoint
        switch edge {
        case .bottom:
            let top = DockLayout.barCenterY(in: size) + DockLayout.maxBarHeight / 2 + Self.gapBelowDock
            origin = CGPoint(x: (size.width - Self.size.width) / 2, y: top)
        case .left, .right:
            let dock = DockLayout.margin + DockLayout.maxBarHeight + Self.gapBelowDock
            let minX = edge == .left ? dock : 0
            origin = CGPoint(
                x: minX + (size.width - dock - Self.size.width) / 2,
                y: (size.height - Self.size.height) / 2
            )
        }
        let frame = CGRect(origin: origin, size: Self.size)
        self.frame = frame
        cells = TileKind.spacers.enumerated().map { index, kind in
            Cell(kind: kind, frame: CGRect(
                x: frame.minX + Self.inset + CGFloat(index) * Self.cellWidth, y: frame.minY + Self.inset,
                width: Self.cellWidth, height: frame.height - 2 * Self.inset
            ))
        }
    }

    func kind(at point: CGPoint) -> TileKind? {
        cells.first { $0.frame.contains(point) }?.kind
    }
}
