import XCTest
@testable import SpaceDock

/// The gesture on a Dock on the side: the same edits as at the bottom, read along the height.
final class SideDockInteractionTests: ModelTestCase {
    private let size = CGSize(width: 900, height: 640)

    private func makeInteraction(edge: DockEdge) -> (DockModel, DockInteraction) {
        store.settings.edge = edge
        let model = makeModel()
        let interaction = DockInteraction(model: model)
        // Plain clicks, whatever keys are held while the tests run.
        interaction.clickModifiers = { [] }
        return (model, interaction)
    }

    private func center(of id: UUID, in interaction: DockInteraction) throws -> CGPoint {
        let frame = try XCTUnwrap(interaction.layout(in: size).frames[id])
        return CGPoint(x: frame.midX, y: frame.midY)
    }

    private func drag(_ interaction: DockInteraction, from start: CGPoint, to end: CGPoint) {
        interaction.pointerMoved(from: start, to: end, in: size)
        interaction.pointerReleased(from: start, in: size)
    }

    func testMoveAlongTheHeight() throws {
        for edge in [DockEdge.left, .right] {
            let (model, interaction) = makeInteraction(edge: edge)
            let notes = try center(of: model.apps[2].id, in: interaction)
            drag(interaction, from: try center(of: model.apps[0].id, in: interaction), to: CGPoint(x: notes.x, y: notes.y + 12))
            XCTAssertEqual(labels(model.apps), ["Mail", "Notes", "Safari"], "\(edge)")
        }
    }

    func testMoveAGroup() throws {
        let (model, interaction) = makeInteraction(edge: .left)
        model.select(model.apps[0].id)
        model.select(model.apps[1].id, .toggle)
        let notes = try center(of: model.apps[2].id, in: interaction)
        // The group closes up around Safari, the grabbed tile, which ends past Notes.
        drag(interaction, from: try center(of: model.apps[0].id, in: interaction), to: CGPoint(x: notes.x, y: notes.y + 50))
        XCTAssertEqual(labels(model.apps), ["Notes", "Safari", "Mail"])
    }

    func testDragOutSidewaysRemoves() throws {
        let (model, interaction) = makeInteraction(edge: .left)
        let mail = try center(of: model.apps[1].id, in: interaction)
        drag(interaction, from: mail, to: CGPoint(x: mail.x + 200, y: mail.y))
        XCTAssertEqual(labels(model.apps), ["Safari", "Notes"])
    }

    func testSpacerFromTheTray() throws {
        let (model, interaction) = makeInteraction(edge: .right)
        let tray = interaction.tray(in: size)
        let cell = try XCTUnwrap(tray.cells.first { $0.kind == .spacer })
        let safari = try center(of: model.apps[0].id, in: interaction)
        let mail = try center(of: model.apps[1].id, in: interaction)
        drag(interaction, from: CGPoint(x: cell.frame.midX, y: cell.frame.midY), to: CGPoint(x: safari.x, y: (safari.y + mail.y) / 2))
        XCTAssertEqual(labels(model.apps), ["Safari", "Spacer", "Mail", "Notes"])

        // Past the separator, it joins the folders.
        let downloads = try center(of: model.others[0].id, in: interaction)
        drag(interaction, from: CGPoint(x: cell.frame.midX, y: cell.frame.midY), to: CGPoint(x: downloads.x, y: downloads.y + 20))
        XCTAssertEqual(labels(model.others), ["Downloads", "Spacer"])
    }

    func testEveryKindOfSpacerFromTheTray() throws {
        for edge in [DockEdge.left, .right] {
            for kind in TileKind.spacers {
                let (model, interaction) = makeInteraction(edge: edge)
                let cell = try XCTUnwrap(interaction.tray(in: size).cells.first { $0.kind == kind })
                let safari = try center(of: model.apps[0].id, in: interaction)
                let mail = try center(of: model.apps[1].id, in: interaction)
                drag(interaction, from: CGPoint(x: cell.frame.midX, y: cell.frame.midY), to: CGPoint(x: safari.x, y: (safari.y + mail.y) / 2))
                XCTAssertEqual(labels(model.apps), ["Safari", kind.name, "Mail", "Notes"], "\(edge) \(kind)")
            }
        }
    }

    /// The Dock stretches down the whole height: the gestures read along it as at the bottom.
    func testAStretchedSpacerOnTheSide() throws {
        for edge in [DockEdge.left, .right] {
            store.apps = [Raw.app("Safari"), Raw.flexSpacer(), Raw.app("Mail"), Raw.app("Notes")]
            let (model, interaction) = makeInteraction(edge: edge)
            let layout = interaction.layout(in: size)
            let flex = try XCTUnwrap(layout.frames[model.apps[1].id])
            XCTAssertEqual(layout.bar.minY, DockLayout.margin, "\(edge)")
            XCTAssertEqual(layout.bar.maxY, size.height - DockLayout.margin, "\(edge)")
            XCTAssertGreaterThan(flex.height, 300, "\(edge)")

            // A click at either end of it selects it.
            for y in [flex.minY + 2, flex.maxY - 2] {
                interaction.pointerReleased(from: CGPoint(x: flex.midX, y: y), in: size)
                XCTAssertEqual(model.selectedTiles.map(\.kind), [.flexSpacer], "\(edge)")
                model.deselectAll()
            }

            // An item dragged across it goes before or after it, according to the middle.
            let notes = try center(of: model.apps[3].id, in: interaction)
            drag(interaction, from: notes, to: CGPoint(x: flex.midX, y: flex.minY + 20))
            XCTAssertEqual(labels(model.apps), ["Safari", "Notes", "Flexible spacer", "Mail"], "\(edge)")
            let moved = try XCTUnwrap(interaction.layout(in: size).frames[model.apps[2].id])
            drag(interaction, from: try center(of: model.apps[1].id, in: interaction), to: CGPoint(x: moved.midX, y: moved.maxY - 20))
            XCTAssertEqual(labels(model.apps), ["Safari", "Flexible spacer", "Notes", "Mail"], "\(edge)")

            // Grabbed at its far end, the block of the spacer comes under the pointer; sideways, it leaves.
            let stretched = try XCTUnwrap(interaction.layout(in: size).frames[model.apps[1].id])
            let grab = CGPoint(x: stretched.midX, y: stretched.maxY - 10)
            interaction.pointerMoved(from: grab, to: CGPoint(x: grab.x + (edge == .left ? 20 : -20), y: grab.y), in: size)
            let current = try XCTUnwrap(interaction.drag)
            XCTAssertEqual(try XCTUnwrap(current.center(of: model.apps[1].id, in: interaction.layout(in: size))).y, grab.y, accuracy: 0.001, "\(edge)")
            interaction.pointerReleased(from: grab, in: size)
            drag(interaction, from: grab, to: CGPoint(x: edge == .left ? 600 : 100, y: grab.y))
            XCTAssertEqual(labels(model.apps), ["Safari", "Notes", "Mail"], "\(edge)")
        }
    }

    func testOpenAppsCannotBeGrabbed() throws {
        openApps = [URL(fileURLWithPath: "/Applications/Maps.app")]
        let (model, interaction) = makeInteraction(edge: .left)
        let maps = try center(of: try XCTUnwrap(model.transientApps.first).id, in: interaction)

        interaction.pointerMoved(from: maps, to: CGPoint(x: maps.x + 200, y: maps.y), in: size)
        XCTAssertNil(interaction.drag)
        interaction.pointerReleased(from: maps, in: size)
        XCTAssertTrue(model.selection.isEmpty)
        XCTAssertFalse(model.canUndo)
        XCTAssertEqual(model.transientApps.count, 1)
    }
}
