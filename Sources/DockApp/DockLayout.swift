import CoreGraphics
import Foundation

/// Geometry of the preview: positions the Dock and its tiles in the drawing area.
struct DockLayout {
    /// A slot in the Dock: a tile, or the gap opened under the item being dragged (nil `id`).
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
    static let maxBarHeight = maxTileSize + 2 * (cellPadding + barPadding)

    let tileSize: CGFloat
    let bar: CGRect
    let separator: CGRect?
    let gap: CGRect?
    let frames: [UUID: CGRect]

    init(apps: [Slot], others: [Slot], in size: CGSize) {
        let slots = apps + others
        let units = slots.reduce(0) { $0 + Self.units(of: $1.kind) }
        let elements = slots.count + (others.isEmpty ? 0 : 1)
        let fixed = 2 * Self.barPadding
            + CGFloat(slots.count) * 2 * Self.cellPadding
            + (others.isEmpty ? 0 : Self.separatorWidth)
            + CGFloat(max(elements - 1, 0)) * Self.spacing

        // Like the real Dock, tiles shrink when they don't all fit in the width.
        let fitting = units > 0
            ? ((size.width - 2 * Self.margin - fixed) / units).rounded(.down)
            : Self.maxTileSize
        let tileSize = min(Self.maxTileSize, max(Self.minTileSize, fitting))
        let cellHeight = tileSize + 2 * Self.cellPadding
        let barWidth = units * tileSize + fixed
        let barHeight = cellHeight + 2 * Self.barPadding
        let bar = CGRect(
            x: (size.width - barWidth) / 2,
            y: Self.barCenterY(in: size) - barHeight / 2,
            width: barWidth, height: barHeight
        )

        var x = bar.minX + Self.barPadding
        let y = bar.minY + Self.barPadding
        var frames: [UUID: CGRect] = [:]
        var gap: CGRect?
        var separator: CGRect?
        func place(_ slot: Slot) {
            let width = Self.units(of: slot.kind) * tileSize + 2 * Self.cellPadding
            let frame = CGRect(x: x, y: y, width: width, height: cellHeight)
            if let id = slot.id {
                frames[id] = frame
            } else {
                gap = frame
            }
            x = frame.maxX + Self.spacing
        }
        apps.forEach(place)
        if !others.isEmpty {
            separator = CGRect(x: x, y: y, width: Self.separatorWidth, height: cellHeight)
            x += Self.separatorWidth + Self.spacing
        }
        others.forEach(place)

        self.tileSize = tileSize
        self.bar = bar
        self.separator = separator
        self.gap = gap
        self.frames = frames
    }

    /// Width of a tile, in full tiles.
    static func units(of kind: TileKind) -> CGFloat {
        kind == .smallSpacer ? 0.5 : 1
    }

    /// The Dock and the tray form a group centered vertically in the drawing area.
    static func barCenterY(in size: CGSize) -> CGFloat {
        let group = maxBarHeight + TrayLayout.gapBelowDock + TrayLayout.size.height
        return max(12, (size.height - group) / 2) + maxBarHeight / 2
    }

    /// Area where a dragged item is inserted into the Dock; beyond it, the item leaves the Dock.
    var dropZone: CGRect {
        bar.insetBy(dx: -tileSize, dy: -tileSize * 0.6)
    }

    /// Insertion position among `ids` (the section without the dragged item) for an item centered at `x`.
    func insertionIndex(at x: CGFloat, among ids: [UUID]) -> Int {
        ids.filter { (frames[$0]?.midX ?? .infinity) < x }.count
    }
}

/// Tray: the box below the Dock from which new spacers are pulled.
struct TrayLayout {
    struct Cell: Identifiable {
        let kind: TileKind
        let frame: CGRect
        var id: TileKind { kind }
    }

    static let size = CGSize(width: 232, height: 92)
    /// Larger than the overflow of `DockLayout.dropZone`, so the tray stays outside the Dock.
    static let gapBelowDock: CGFloat = 36
    static let blockSize: CGFloat = 40

    let frame: CGRect
    let cells: [Cell]

    init(in size: CGSize) {
        let top = DockLayout.barCenterY(in: size) + DockLayout.maxBarHeight / 2 + Self.gapBelowDock
        let frame = CGRect(x: (size.width - Self.size.width) / 2, y: top, width: Self.size.width, height: Self.size.height)
        let inset: CGFloat = 8
        let cellWidth = (frame.width - 2 * inset) / 2
        self.frame = frame
        cells = [TileKind.spacer, .smallSpacer].enumerated().map { index, kind in
            Cell(kind: kind, frame: CGRect(
                x: frame.minX + inset + CGFloat(index) * cellWidth, y: frame.minY + inset,
                width: cellWidth, height: frame.height - 2 * inset
            ))
        }
    }

    func kind(at point: CGPoint) -> TileKind? {
        cells.first { $0.frame.contains(point) }?.kind
    }
}
