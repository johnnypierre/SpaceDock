import XCTest
@testable import SpaceDock

final class DockGeometryTests: XCTestCase {
    private typealias Slot = DockLayout.Slot

    private func items(_ count: Int) -> [Slot] {
        (0..<count).map { _ in Slot(id: UUID(), kind: .item) }
    }

    private func center(_ rect: CGRect) -> CGPoint {
        CGPoint(x: rect.midX, y: rect.midY)
    }

    /// The demo and its recording rely on this geometry: it must not move.
    func testBottomGeometryIsUnchanged() throws {
        let apps = items(3), others = items(1)
        let layout = DockLayout(apps: apps, others: others, in: CGSize(width: 900, height: 450))
        XCTAssertEqual(layout.tileSize, 56)
        XCTAssertEqual(layout.bar, CGRect(x: 307.5, y: 122, width: 285, height: 78))
        XCTAssertEqual(layout.frames[try XCTUnwrap(apps[0].id)], CGRect(x: 315.5, y: 130, width: 62, height: 62))
        XCTAssertEqual(layout.separator, CGRect(x: 507.5, y: 130, width: 13, height: 62))
        XCTAssertEqual(layout.frames[try XCTUnwrap(others[0].id)]?.minX, 522.5)
        XCTAssertNil(layout.transientSeparator)
        XCTAssertEqual(layout.dropZone, layout.bar.insetBy(dx: -56, dy: -56 * 0.6))
        // Three cells now: wider than the two it had (232), at the same height and distance from the bar.
        XCTAssertEqual(TrayLayout(in: CGSize(width: 900, height: 450)).frame, CGRect(x: 286, y: 236, width: 328, height: 92))
    }

    /// Frames and bars measured on the layout as it was before flexible spacers existed: no flexible
    /// spacer, no change, whatever the other kinds of tile.
    func testGeometryWithoutAFlexibleSpacerIsUnchanged() throws {
        func slot(_ kind: TileKind) -> Slot { Slot(id: UUID(), kind: kind) }
        let apps = [slot(.item), slot(.spacer), slot(.item), slot(.smallSpacer), slot(.item)]
        let transient = items(2), others = [slot(.item), slot(.spacer)]

        let bottom = DockLayout(apps: apps, transient: transient, others: others, in: CGSize(width: 900, height: 450))
        XCTAssertEqual(bottom.tileSize, 56)
        XCTAssertEqual(bottom.bar, CGRect(x: 154, y: 122, width: 592, height: 78))
        XCTAssertEqual(bottom.transientSeparator, CGRect(x: 454, y: 130, width: 13, height: 62))
        XCTAssertEqual(bottom.separator, CGRect(x: 597, y: 130, width: 13, height: 62))
        XCTAssertEqual(bottom.frames[try XCTUnwrap(apps[1].id)], CGRect(x: 226, y: 130, width: 62, height: 62))
        XCTAssertEqual(bottom.frames[try XCTUnwrap(apps[3].id)], CGRect(x: 354, y: 130, width: 34, height: 62))
        XCTAssertEqual(bottom.frames[try XCTUnwrap(transient[0].id)], CGRect(x: 469, y: 130, width: 62, height: 62))
        XCTAssertEqual(bottom.frames[try XCTUnwrap(others[1].id)], CGRect(x: 676, y: 130, width: 62, height: 62))
        XCTAssertEqual(bottom.dropZone, bottom.bar.insetBy(dx: -56, dy: -56 * 0.6))

        let left = DockLayout(apps: apps, transient: transient, others: others, in: CGSize(width: 640, height: 560), edge: .left)
        XCTAssertEqual(left.tileSize, 46)
        XCTAssertEqual(left.bar, CGRect(x: 24, y: 26.5, width: 68, height: 507))
        XCTAssertEqual(left.frames[try XCTUnwrap(apps[3].id)], CGRect(x: 32, y: 196.5, width: 52, height: 29))
        XCTAssertEqual(left.frames[try XCTUnwrap(others[1].id)], CGRect(x: 32, y: 473.5, width: 52, height: 52))
        let right = DockLayout(apps: apps, transient: transient, others: others, in: CGSize(width: 640, height: 560), edge: .right)
        XCTAssertEqual(right.bar, CGRect(x: 548, y: 26.5, width: 68, height: 507))
        XCTAssertEqual(right.frames[try XCTUnwrap(apps[3].id)], CGRect(x: 556, y: 196.5, width: 52, height: 29))

        // Tiles shrunk to fit.
        let crowd = items(30) + [slot(.spacer), slot(.smallSpacer)], last = items(1)
        let shrunk = DockLayout(apps: crowd, others: last, in: CGSize(width: 900, height: 450))
        XCTAssertEqual(shrunk.tileSize, 17)
        XCTAssertEqual(shrunk.bar, CGRect(x: 27.25, y: 141.5, width: 845.5, height: 39))
        XCTAssertEqual(shrunk.frames[try XCTUnwrap(crowd[31].id)], CGRect(x: 810.25, y: 149.5, width: 14.5, height: 23))
        XCTAssertEqual(shrunk.frames[try XCTUnwrap(last[0].id)], CGRect(x: 841.75, y: 149.5, width: 23, height: 23))
    }

    private func length(_ rect: CGRect, _ edge: DockEdge) -> CGFloat {
        edge.isVertical ? rect.height : rect.width
    }

    private func end(_ rect: CGRect, _ edge: DockEdge) -> CGFloat {
        edge.isVertical ? rect.maxY : rect.maxX
    }

    private func start(_ rect: CGRect, _ edge: DockEdge) -> CGFloat {
        edge.isVertical ? rect.minY : rect.minX
    }

    /// The Dock stretches along its axis to the whole length of the preview, margins apart; the tiles
    /// keep their size and the flexible spacer takes what they leave, with the bar's padding and the
    /// spacing between cells as everywhere else.
    func testAFlexibleSpacerStretchesTheDockAndTakesTheLeftover() throws {
        let leading = items(3), flex = Slot(id: UUID(), kind: .flexSpacer), trailing = items(2)
        let apps = leading + [flex] + trailing
        for (edge, size) in [(DockEdge.bottom, CGSize(width: 900, height: 450)), (.bottom, CGSize(width: 1600, height: 450)),
                             (.left, CGSize(width: 900, height: 640)), (.right, CGSize(width: 640, height: 900))] {
            let layout = DockLayout(apps: apps, others: [], in: size, edge: edge)
            let room = edge.isVertical ? size.height : size.width
            XCTAssertEqual(layout.tileSize, DockLayout.maxTileSize, "\(edge) \(size)")
            XCTAssertEqual(start(layout.bar, edge), DockLayout.margin, "\(edge) \(size)")
            XCTAssertEqual(end(layout.bar, edge), room - DockLayout.margin, "\(edge) \(size)")
            // Same thickness, and the same place across the Dock, as without the flexible spacer.
            let plain = DockLayout(apps: leading + trailing, others: [], in: size, edge: edge)
            XCTAssertEqual(edge.isVertical ? layout.bar.width : layout.bar.height, edge.isVertical ? plain.bar.width : plain.bar.height)
            XCTAssertEqual(edge.isVertical ? layout.bar.minX : layout.bar.minY, edge.isVertical ? plain.bar.minX : plain.bar.minY)

            // Pushed to the two ends, at their own size, with the flexible spacer between them.
            let first = try XCTUnwrap(layout.frames[leading[0].id!]), last = try XCTUnwrap(layout.frames[trailing[1].id!])
            let stretched = try XCTUnwrap(layout.frames[flex.id!]), before = try XCTUnwrap(layout.frames[leading[2].id!])
            let after = try XCTUnwrap(layout.frames[trailing[0].id!])
            XCTAssertEqual(start(first, edge), DockLayout.margin + DockLayout.barPadding, "\(edge) \(size)")
            XCTAssertEqual(end(last, edge), room - DockLayout.margin - DockLayout.barPadding, "\(edge) \(size)")
            XCTAssertEqual(length(first, edge), DockLayout.cellLength(of: .item, tileSize: layout.tileSize))
            XCTAssertEqual(start(stretched, edge), end(before, edge) + DockLayout.spacing, "\(edge) \(size)")
            XCTAssertEqual(end(stretched, edge) + DockLayout.spacing, start(after, edge), "\(edge) \(size)")
            XCTAssertEqual(
                length(stretched, edge),
                length(layout.bar, edge) - 2 * DockLayout.barPadding - 5 * DockLayout.cellLength(of: .item, tileSize: layout.tileSize) - 5 * DockLayout.spacing,
                accuracy: 0.001, "\(edge) \(size)"
            )
            XCTAssertGreaterThan(length(stretched, edge), DockLayout.cellLength(of: .flexSpacer, tileSize: layout.tileSize))
            // Across the Dock, a flexible spacer is as thick as any tile.
            XCTAssertEqual(edge.isVertical ? stretched.width : stretched.height, edge.isVertical ? first.width : first.height)
        }
    }

    func testFlexibleSpacersShareTheLeftoverEqually() throws {
        let apps = items(2) + [Slot(id: UUID(), kind: .flexSpacer)] + items(1) + [Slot(id: UUID(), kind: .flexSpacer)]
        let others = [Slot(id: UUID(), kind: .flexSpacer)] + items(1)
        for edge in [DockEdge.bottom, .left, .right] {
            let size = CGSize(width: 1200, height: 700)
            let layout = DockLayout(apps: apps, others: others, in: size, edge: edge)
            let room = edge.isVertical ? size.height : size.width
            let flexes = try (apps + others).filter { $0.kind == .flexSpacer }.map { try XCTUnwrap(layout.frames[$0.id!]) }
            XCTAssertEqual(flexes.count, 3)
            XCTAssertEqual(Set(flexes.map { length($0, edge) }).count, 1, "\(edge): equal shares")
            XCTAssertEqual(start(layout.bar, edge), DockLayout.margin, "\(edge)")
            XCTAssertEqual(end(layout.bar, edge), room - DockLayout.margin, "\(edge)")
            let last = try XCTUnwrap(layout.frames[others[1].id!])
            XCTAssertEqual(end(last, edge), room - DockLayout.margin - DockLayout.barPadding, accuracy: 0.001, "\(edge)")
            XCTAssertEqual(layout.tileSize, DockLayout.maxTileSize, "\(edge)")
        }
    }

    /// A flexible spacer in the folders section stretches the Dock like any other.
    func testAFlexibleSpacerAmongTheFoldersStretchesTheDock() throws {
        let apps = items(2), others = items(1) + [Slot(id: UUID(), kind: .flexSpacer)]
        let layout = DockLayout(apps: apps, others: others, in: CGSize(width: 900, height: 450))
        XCTAssertEqual(layout.bar.minX, DockLayout.margin)
        XCTAssertEqual(layout.bar.maxX, 900 - DockLayout.margin)
        let stretched = try XCTUnwrap(layout.frames[others[1].id!])
        XCTAssertEqual(stretched.maxX, layout.bar.maxX - DockLayout.barPadding)
        XCTAssertGreaterThan(stretched.width, 300)
        XCTAssertLessThan(try XCTUnwrap(layout.separator).midX, stretched.minX)
    }

    /// Tiles shrink as before, counting a flexible spacer at its minimum (the width of a small spacer);
    /// what rounding leaves goes to the flexible spacer, and a Dock too full to stretch overflows as it did.
    func testAFullDockLeavesTheFlexibleSpacerItsMinimum() throws {
        XCTAssertEqual(DockLayout.units(of: .flexSpacer), DockLayout.units(of: .smallSpacer))

        let small = Slot(id: UUID(), kind: .smallSpacer), flex = Slot(id: UUID(), kind: .flexSpacer)
        let crowd = items(30)
        let size = CGSize(width: 900, height: 450)
        for edge in [DockEdge.bottom, .left] {
            let size = edge.isVertical ? CGSize(width: size.height, height: size.width) : size
            // Same tile size as with a small spacer in its place.
            let counted = DockLayout(apps: crowd + [flex], others: [], in: size, edge: edge)
            let reference = DockLayout(apps: crowd + [small], others: [], in: size, edge: edge)
            XCTAssertEqual(counted.tileSize, reference.tileSize, "\(edge)")
            XCTAssertLessThan(counted.tileSize, DockLayout.maxTileSize, "\(edge)")
            let room = edge.isVertical ? size.height : size.width
            XCTAssertEqual(end(counted.bar, edge), room - DockLayout.margin, accuracy: 0.001, "\(edge)")
            let frame = try XCTUnwrap(counted.frames[flex.id!])
            let minimum = DockLayout.cellLength(of: .flexSpacer, tileSize: counted.tileSize)
            XCTAssertGreaterThanOrEqual(length(frame, edge), minimum, "\(edge)")
            // Only what rounding the tile size down left: less than one tile.
            XCTAssertLessThan(length(frame, edge) - minimum, counted.tileSize, "\(edge)")
        }

        // Too many tiles even at their smallest: the spacer stays at its minimum, nothing is squeezed,
        // and the bar is as long as without a flexible spacer.
        let packed = items(60)
        for edge in [DockEdge.bottom, .right] {
            let counted = DockLayout(apps: packed + [flex], others: [], in: size, edge: edge)
            let reference = DockLayout(apps: packed + [small], others: [], in: size, edge: edge)
            XCTAssertEqual(counted.tileSize, DockLayout.minTileSize, "\(edge)")
            XCTAssertEqual(counted.bar, reference.bar, "\(edge)")
            XCTAssertEqual(try XCTUnwrap(counted.frames[flex.id!]), try XCTUnwrap(reference.frames[small.id!]), "\(edge)")
            XCTAssertGreaterThan(length(counted.bar, edge), (edge.isVertical ? size.height : size.width) - 2 * DockLayout.margin)
        }
    }

    /// Outside the Dock (tray, tile following the pointer), a flexible spacer is as long as a full spacer:
    /// at its minimum it would hardly tell from a small spacer. Inside the Dock, the minimum is what counts.
    func testABlockOutsideTheDockShowsAFlexibleSpacerAsLongAsAFullSpacer() {
        XCTAssertEqual(DockLayout.displayUnits(of: .flexSpacer), DockLayout.units(of: .spacer))
        XCTAssertEqual(DockLayout.units(of: .flexSpacer), DockLayout.units(of: .smallSpacer))
        for kind in [TileKind.item, .spacer, .smallSpacer] {
            XCTAssertEqual(DockLayout.displayUnits(of: kind), DockLayout.units(of: kind), "\(kind)")
        }
        XCTAssertEqual(
            DockLayout.rowOffsets(of: [.flexSpacer, .item, .flexSpacer], tileSize: 40),
            DockLayout.rowOffsets(of: [.spacer, .item, .spacer], tileSize: 40)
        )
    }

    /// The smallest window counts a flexible spacer at its minimum, like the tile size does.
    func testMinimumRoomCountsAFlexibleSpacerAtItsMinimum() {
        let flex = Slot(id: UUID(), kind: .flexSpacer), small = Slot(id: UUID(), kind: .smallSpacer)
        let crowd = items(40)
        let room = DockLayout.minimumRoom(apps: crowd + [flex], transient: [], others: [])
        XCTAssertEqual(room, DockLayout.minimumRoom(apps: crowd + [small], transient: [], others: []))
        let layout = DockLayout(apps: crowd + [flex], others: [], in: CGSize(width: 640, height: room), edge: .left)
        XCTAssertEqual(layout.tileSize, DockLayout.minTileSize)
        XCTAssertEqual(layout.bar.minY, DockLayout.margin, accuracy: 0.001)
        XCTAssertEqual(layout.bar.maxY, room - DockLayout.margin, accuracy: 0.001)
    }

    /// The gap opened under a dragged flexible spacer is a stretched slot like any other: the bar spans
    /// the length, and the spacer already in the Dock shares the leftover with it.
    func testTheGapOfAFlexibleSpacerStretches() throws {
        let flex = Slot(id: UUID(), kind: .flexSpacer), apps = items(3)
        for edge in [DockEdge.bottom, .left, .right] {
            let size = CGSize(width: 900, height: 640)
            let room = edge.isVertical ? size.height : size.width
            let alone = DockLayout(apps: [apps[0], Slot(id: nil, kind: .flexSpacer)] + Array(apps[1...]), others: [], in: size, edge: edge)
            let gap = try XCTUnwrap(alone.gap, "\(edge)")
            XCTAssertEqual(end(alone.bar, edge), room - DockLayout.margin, "\(edge)")
            XCTAssertGreaterThan(length(gap, edge), DockLayout.cellLength(of: .flexSpacer, tileSize: alone.tileSize), "\(edge)")
            XCTAssertEqual(end(try XCTUnwrap(alone.frames[apps[2].id!]), edge), end(alone.bar, edge) - DockLayout.barPadding, "\(edge)")

            let shared = DockLayout(apps: [apps[0], flex, Slot(id: nil, kind: .flexSpacer)] + Array(apps[1...]), others: [], in: size, edge: edge)
            let existing = try XCTUnwrap(shared.frames[flex.id!]), opened = try XCTUnwrap(shared.gap)
            XCTAssertEqual(length(existing, edge), length(opened, edge), accuracy: 0.001, "\(edge)")
        }
    }

    func testTrayHasOneCellPerSpacerKind() throws {
        let sizes = [CGSize(width: 900, height: 450), CGSize(width: 900, height: 360), CGSize(width: 640, height: 560)]
        for size in sizes {
            for edge in [DockEdge.bottom, .left, .right] {
                let tray = TrayLayout(in: size, edge: edge)
                XCTAssertEqual(tray.cells.map(\.kind), TileKind.spacers, "\(size) \(edge)")
                // Side by side, same width, inside the box and centered in it, none touching the next.
                XCTAssertEqual(Set(tray.cells.map(\.frame.width)), [TrayLayout.cellWidth])
                XCTAssertEqual(Set(tray.cells.map(\.frame.minY)).count, 1)
                for (before, after) in zip(tray.cells, tray.cells.dropFirst()) {
                    XCTAssertEqual(before.frame.maxX, after.frame.minX, "\(size) \(edge)")
                }
                let cells = try XCTUnwrap(tray.cells.first).frame.union(try XCTUnwrap(tray.cells.last).frame)
                XCTAssertTrue(tray.frame.contains(cells), "\(size) \(edge)")
                XCTAssertEqual(cells.midX, tray.frame.midX, accuracy: 0.001, "\(size) \(edge)")
                XCTAssertEqual(cells.midY, tray.frame.midY, accuracy: 0.001, "\(size) \(edge)")
                // Inside the drawing area, and each kind found under its own cell.
                XCTAssertTrue(CGRect(origin: .zero, size: size).contains(tray.frame), "\(size) \(edge)")
                for cell in tray.cells {
                    XCTAssertEqual(tray.kind(at: CGPoint(x: cell.frame.midX, y: cell.frame.midY)), cell.kind)
                }
                XCTAssertNil(tray.kind(at: CGPoint(x: tray.frame.minX - 1, y: tray.frame.midY)))
            }
        }
    }

    /// At the smallest window, the tray and the Dock don't touch, on any edge.
    func testTrayStaysClearOfTheDockAtTheSmallestWindow() {
        let slots = items(6) + [Slot(id: UUID(), kind: .spacer), Slot(id: UUID(), kind: .flexSpacer)]
        for (edge, size) in [(DockEdge.bottom, CGSize(width: 900, height: 360)),
                             (.left, CGSize(width: 640, height: 560)),
                             (.right, CGSize(width: 640, height: 560))] {
            let layout = DockLayout(apps: slots, others: items(1), in: size, edge: edge)
            let tray = TrayLayout(in: size, edge: edge).frame
            XCTAssertFalse(tray.intersects(layout.dropZone), "\(edge)")
            XCTAssertTrue(CGRect(origin: .zero, size: size).contains(tray), "\(edge)")
        }
    }

    func testEveryEdge() throws {
        let size = CGSize(width: 900, height: 640)
        for edge in [DockEdge.bottom, .left, .right] {
            let apps = items(4) + [Slot(id: UUID(), kind: .spacer), Slot(id: UUID(), kind: .smallSpacer)]
            let transient = items(2), others = items(2)
            let layout = DockLayout(apps: apps, transient: transient, others: others, in: size, edge: edge)
            let ordered = (apps + transient + others).compactMap { layout.frames[$0.id!] }
            XCTAssertEqual(ordered.count, 10, "\(edge)")

            // Inside the bar, in order along the Dock, without overlapping, on one line across it.
            for frame in ordered {
                XCTAssertTrue(layout.bar.contains(frame), "\(edge)")
            }
            for (before, after) in zip(ordered, ordered.dropFirst()) {
                XCTAssertLessThan(edge.along(center(before)), edge.along(center(after)), "\(edge)")
                XCTAssertFalse(before.intersects(after) && !before.intersection(after).isEmpty, "\(edge)")
            }
            let acrossCenters = Set(ordered.map { edge.isVertical ? $0.midX : $0.midY })
            XCTAssertEqual(acrossCenters.count, 1, "\(edge)")

            // Separators: after the pinned apps, then before the folders.
            let transientSeparator = try XCTUnwrap(layout.transientSeparator)
            let separator = try XCTUnwrap(layout.separator)
            XCTAssertLessThan(edge.along(center(ordered[5])), edge.along(center(transientSeparator)))
            XCTAssertLessThan(edge.along(center(transientSeparator)), edge.along(center(ordered[6])))
            XCTAssertLessThan(edge.along(center(ordered[7])), edge.along(center(separator)))
            XCTAssertLessThan(edge.along(center(separator)), edge.along(center(ordered[8])))

            // A small spacer takes half a tile along the Dock, a full tile across it.
            let small = ordered[5]
            let length = edge.isVertical ? small.height : small.width
            let thickness = edge.isVertical ? small.width : small.height
            XCTAssertEqual(length, layout.tileSize / 2 + 2 * DockLayout.cellPadding, "\(edge)")
            XCTAssertEqual(thickness, layout.tileSize + 2 * DockLayout.cellPadding, "\(edge)")

            // The tray stays clear of the Dock and inside the drawing area.
            let tray = TrayLayout(in: size, edge: edge).frame
            XCTAssertFalse(tray.intersects(layout.dropZone), "\(edge)")
            XCTAssertTrue(CGRect(origin: .zero, size: size).contains(tray), "\(edge)")
        }
    }

    func testSidesHugTheirEdge() {
        let size = CGSize(width: 900, height: 640)
        let left = DockLayout(apps: items(5), others: items(1), in: size, edge: .left)
        let right = DockLayout(apps: items(5), others: items(1), in: size, edge: .right)
        XCTAssertEqual(left.bar.minX, DockLayout.margin)
        XCTAssertEqual(right.bar.maxX, size.width - DockLayout.margin)
        XCTAssertEqual(left.bar.midY, size.height / 2)
        XCTAssertGreaterThan(left.bar.height, left.bar.width)
        XCTAssertGreaterThan(TrayLayout(in: size, edge: .left).frame.minX, left.dropZone.maxX)
        XCTAssertLessThan(TrayLayout(in: size, edge: .right).frame.maxX, right.dropZone.minX)
        // A Dock on the side lets a dragged tile go further along it than across it before it leaves.
        XCTAssertGreaterThan(left.bar.minY - left.dropZone.minY, left.bar.minX - left.dropZone.minX)
    }

    func testTilesShrinkAlongTheEdgeOnly() {
        let few = DockLayout(apps: items(4), others: [], in: CGSize(width: 900, height: 640), edge: .left)
        XCTAssertEqual(few.tileSize, DockLayout.maxTileSize)

        let many = items(30)
        let tall = DockLayout(apps: many, others: [], in: CGSize(width: 900, height: 900), edge: .left)
        let wide = DockLayout(apps: many, others: [], in: CGSize(width: 2000, height: 900), edge: .left)
        XCTAssertLessThan(tall.tileSize, DockLayout.maxTileSize)
        XCTAssertGreaterThanOrEqual(tall.tileSize, DockLayout.minTileSize)
        XCTAssertEqual(wide.tileSize, tall.tileSize, "On the side, the width does not matter")
        XCTAssertLessThanOrEqual(tall.bar.height, 900 - 2 * DockLayout.margin)

        let bottom = DockLayout(apps: many, others: [], in: CGSize(width: 900, height: 900))
        let bottomWide = DockLayout(apps: many, others: [], in: CGSize(width: 2000, height: 900))
        XCTAssertLessThan(bottom.tileSize, bottomWide.tileSize)

        // Open and recent apps take room too.
        let pinned = DockLayout(apps: items(20), others: [], in: CGSize(width: 900, height: 640), edge: .right)
        let withTransient = DockLayout(apps: items(20), transient: items(3), others: [], in: CGSize(width: 900, height: 640), edge: .right)
        XCTAssertLessThan(withTransient.tileSize, pinned.tileSize)
    }

    func testMinimumRoomFitsEveryTileAtItsSmallest() {
        let apps = items(30) + [Slot(id: UUID(), kind: .smallSpacer)], transient = items(3), others = items(4)
        let room = DockLayout.minimumRoom(apps: apps, transient: transient, others: others)
        let layout = DockLayout(apps: apps, transient: transient, others: others, in: CGSize(width: 640, height: room), edge: .left)
        XCTAssertEqual(layout.tileSize, DockLayout.minTileSize)
        XCTAssertEqual(layout.bar.minY, DockLayout.margin, accuracy: 0.001)
        XCTAssertEqual(layout.bar.maxY, room - DockLayout.margin, accuracy: 0.001)
    }

    func testMinimumSizeNeverExceedsTheScreen() {
        let screen: CGFloat = 900
        let available = screen - DockInteraction.windowChrome
        let many = DockLayout.minimumRoom(apps: items(40), transient: [], others: items(3))
        XCTAssertGreaterThan(many, available)

        XCTAssertEqual(DockInteraction.minimumSize(edge: .left, room: many, screenHeight: screen), CGSize(width: 640, height: available))
        XCTAssertEqual(DockInteraction.minimumSize(edge: .right, room: many, screenHeight: screen).height, available)
        // Below the cap, unchanged: the room the tiles need, never less than 560.
        XCTAssertEqual(DockInteraction.minimumSize(edge: .left, room: 700, screenHeight: screen).height, 700)
        XCTAssertEqual(DockInteraction.minimumSize(edge: .left, room: 300, screenHeight: screen).height, 560)
        XCTAssertEqual(DockInteraction.minimumSize(edge: .left, room: many, screenHeight: nil).height, many)
        XCTAssertEqual(DockInteraction.minimumSize(edge: .bottom, room: many, screenHeight: screen), CGSize(width: 900, height: 360))
    }

    func testInsertionIndexAlongTheEdge() {
        for edge in [DockEdge.bottom, .left, .right] {
            let apps = items(4)
            let layout = DockLayout(apps: apps, others: [], in: CGSize(width: 900, height: 640), edge: edge)
            let ids = apps.map { $0.id! }
            let centers = ids.map { center(layout.frames[$0]!) }
            let before = edge.moving(centers[0], by: -40)
            let between = edge.moving(centers[1], by: 5)
            let after = edge.moving(centers[3], by: 40)
            XCTAssertEqual(layout.insertionIndex(at: before, among: ids), 0, "\(edge)")
            XCTAssertEqual(layout.insertionIndex(at: between, among: ids), 2, "\(edge)")
            XCTAssertEqual(layout.insertionIndex(at: after, among: ids), 4, "\(edge)")
            // Only the position along the Dock counts.
            let across = edge.isVertical ? CGPoint(x: between.x + 30, y: between.y) : CGPoint(x: between.x, y: between.y + 30)
            XCTAssertEqual(layout.insertionIndex(at: across, among: ids), 2, "\(edge)")
        }
    }

    func testGapForAGroup() throws {
        for edge in [DockEdge.bottom, .left, .right] {
            let apps = items(3)
            let gap = [Slot(id: nil, kind: .item), Slot(id: nil, kind: .smallSpacer)]
            let layout = DockLayout(apps: [apps[0]] + gap + Array(apps[1...]), others: [], in: CGSize(width: 900, height: 640), edge: edge)
            let rect = try XCTUnwrap(layout.gap, "\(edge)")
            let length = edge.isVertical ? rect.height : rect.width
            let tile = layout.tileSize
            XCTAssertEqual(length, (tile + 6) + DockLayout.spacing + (tile / 2 + 6), "\(edge)")
            let first = try XCTUnwrap(layout.frames[apps[0].id!]), second = try XCTUnwrap(layout.frames[apps[1].id!])
            XCTAssertLessThan(edge.along(center(first)), edge.along(center(rect)), "\(edge)")
            XCTAssertLessThan(edge.along(center(rect)), edge.along(center(second)), "\(edge)")
            XCTAssertFalse(rect.intersects(first) || rect.intersects(second), "\(edge)")
        }
    }

    func testSectionFromTheSideOfTheSeparator() throws {
        let size = CGSize(width: 900, height: 640)
        for edge in [DockEdge.bottom, .left, .right] {
            let plain = DockLayout(apps: items(3), others: items(2), in: size, edge: edge)
            let separator = center(try XCTUnwrap(plain.separator))
            XCTAssertEqual(plain.section(at: edge.moving(separator, by: -3)), .apps, "\(edge)")
            XCTAssertEqual(plain.section(at: edge.moving(separator, by: 3)), .others, "\(edge)")
            XCTAssertEqual(DockLayout(apps: items(3), others: [], in: size, edge: edge).section(at: separator), .apps)

            // Between the sections, the open and recent apps are split down the middle.
            let transient = items(2)
            let layout = DockLayout(apps: items(3), transient: transient, others: items(2), in: size, edge: edge)
            let firstTransient = center(try XCTUnwrap(layout.frames[transient[0].id!]))
            let lastTransient = center(try XCTUnwrap(layout.frames[transient[1].id!]))
            XCTAssertEqual(layout.section(at: firstTransient), .apps, "\(edge)")
            XCTAssertEqual(layout.section(at: lastTransient), .others, "\(edge)")
        }
    }
}
