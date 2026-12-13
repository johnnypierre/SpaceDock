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
