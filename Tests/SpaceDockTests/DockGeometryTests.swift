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
        XCTAssertEqual(TrayLayout(in: CGSize(width: 900, height: 450)).frame, CGRect(x: 334, y: 236, width: 232, height: 92))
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
