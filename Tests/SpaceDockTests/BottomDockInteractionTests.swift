import XCTest
@testable import SpaceDock

/// The gesture on a Dock at the bottom, read along the width: the counterpart of `SideDockInteractionTests`.
final class BottomDockInteractionTests: ModelTestCase {
    private let size = CGSize(width: 900, height: 640)
    /// The modifier keys of the clicks, whatever keys are held while the tests run.
    private var modifiers: NSEvent.ModifierFlags = []

    private func makeInteraction() -> (DockModel, DockInteraction) {
        store.settings.edge = .bottom
        let model = makeModel()
        let interaction = DockInteraction(model: model)
        interaction.clickModifiers = { [unowned self] in modifiers }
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

    func testMoveOneTile() throws {
        let (model, interaction) = makeInteraction()
        let notes = try center(of: model.apps[2].id, in: interaction)
        drag(interaction, from: try center(of: model.apps[0].id, in: interaction), to: CGPoint(x: notes.x + 12, y: notes.y))
        XCTAssertEqual(labels(model.apps), ["Mail", "Notes", "Safari"])
        XCTAssertNil(interaction.drag)
        // One edit: a single undo puts it back.
        model.undo()
        XCTAssertEqual(labels(model.apps), ["Safari", "Mail", "Notes"])
        XCTAssertFalse(model.canUndo)
    }

    func testMoveBackwards() throws {
        let (model, interaction) = makeInteraction()
        let safari = try center(of: model.apps[0].id, in: interaction)
        drag(interaction, from: try center(of: model.apps[2].id, in: interaction), to: CGPoint(x: safari.x - 12, y: safari.y))
        XCTAssertEqual(labels(model.apps), ["Notes", "Safari", "Mail"])
    }

    func testMoveAGroup() throws {
        let (model, interaction) = makeInteraction()
        model.select(model.apps[0].id)
        model.select(model.apps[1].id, .toggle)
        let notes = try center(of: model.apps[2].id, in: interaction)
        // The group closes up around Safari, the grabbed tile, which ends past Notes.
        drag(interaction, from: try center(of: model.apps[0].id, in: interaction), to: CGPoint(x: notes.x + 50, y: notes.y))
        XCTAssertEqual(labels(model.apps), ["Notes", "Safari", "Mail"])
    }

    func testGrabbingAnUnselectedTileMovesItAloneAndSelectsIt() throws {
        let (model, interaction) = makeInteraction()
        model.select(model.apps[0].id)
        let notes = try center(of: model.apps[2].id, in: interaction)
        let mail = try center(of: model.apps[1].id, in: interaction)
        drag(interaction, from: mail, to: CGPoint(x: notes.x + 12, y: notes.y))
        XCTAssertEqual(labels(model.apps), ["Safari", "Notes", "Mail"])
        XCTAssertEqual(labels(model.selectedTiles), ["Mail"])
    }

    func testDragOutRemoves() throws {
        let (model, interaction) = makeInteraction()
        let mail = try center(of: model.apps[1].id, in: interaction)
        drag(interaction, from: mail, to: CGPoint(x: mail.x, y: mail.y - 250))
        XCTAssertEqual(labels(model.apps), ["Safari", "Notes"])
        model.undo()
        XCTAssertEqual(labels(model.apps), ["Safari", "Mail", "Notes"])
    }

    func testDragOutAGroupRemovesAllOfIt() throws {
        let (model, interaction) = makeInteraction()
        model.select(model.apps[0].id)
        model.select(model.apps[2].id, .toggle)
        let safari = try center(of: model.apps[0].id, in: interaction)
        drag(interaction, from: safari, to: CGPoint(x: safari.x, y: safari.y - 250))
        XCTAssertEqual(labels(model.apps), ["Mail"])
        XCTAssertEqual(labels(model.others), ["Downloads"])
    }

    func testSpacerFromTheTray() throws {
        let (model, interaction) = makeInteraction()
        let tray = interaction.tray(in: size)
        let cell = try XCTUnwrap(tray.cells.first { $0.kind == .spacer })
        let start = CGPoint(x: cell.frame.midX, y: cell.frame.midY)
        let safari = try center(of: model.apps[0].id, in: interaction)
        let mail = try center(of: model.apps[1].id, in: interaction)
        drag(interaction, from: start, to: CGPoint(x: (safari.x + mail.x) / 2, y: safari.y))
        XCTAssertEqual(labels(model.apps), ["Safari", "Spacer", "Mail", "Notes"])
        XCTAssertEqual(labels(model.selectedTiles), ["Spacer"])

        // Past the separator, it joins the folders.
        let downloads = try center(of: model.others[0].id, in: interaction)
        drag(interaction, from: start, to: CGPoint(x: downloads.x + 20, y: downloads.y))
        XCTAssertEqual(labels(model.others), ["Downloads", "Spacer"])
    }

    func testSmallSpacerFromTheTray() throws {
        let (model, interaction) = makeInteraction()
        let cell = try XCTUnwrap(interaction.tray(in: size).cells.first { $0.kind == .smallSpacer })
        let safari = try center(of: model.apps[0].id, in: interaction)
        drag(interaction, from: CGPoint(x: cell.frame.midX, y: cell.frame.midY), to: CGPoint(x: safari.x - 20, y: safari.y))
        XCTAssertEqual(labels(model.apps), ["Small spacer", "Safari", "Mail", "Notes"])
    }

    func testSpacerReleasedOutsideTheDockIsNotAdded() throws {
        let (model, interaction) = makeInteraction()
        let cell = try XCTUnwrap(interaction.tray(in: size).cells.first)
        let start = CGPoint(x: cell.frame.midX, y: cell.frame.midY)
        drag(interaction, from: start, to: CGPoint(x: start.x, y: start.y + 150))
        XCTAssertEqual(labels(model.apps), ["Safari", "Mail", "Notes"])
        XCTAssertFalse(model.canUndo)
    }

    func testAnAppNeverChangesSection() throws {
        let (model, interaction) = makeInteraction()
        let downloads = try center(of: model.others[0].id, in: interaction)
        drag(interaction, from: try center(of: model.apps[0].id, in: interaction), to: CGPoint(x: downloads.x + 20, y: downloads.y))
        XCTAssertEqual(labels(model.apps), ["Mail", "Notes", "Safari"], "stays among the apps, at the end")
        XCTAssertEqual(labels(model.others), ["Downloads"])
    }

    func testAFolderNeverChangesSection() throws {
        let (model, interaction) = makeInteraction()
        let safari = try center(of: model.apps[0].id, in: interaction)
        drag(interaction, from: try center(of: model.others[0].id, in: interaction), to: CGPoint(x: safari.x - 20, y: safari.y))
        XCTAssertEqual(labels(model.others), ["Downloads"])
        XCTAssertEqual(labels(model.apps), ["Safari", "Mail", "Notes"])
    }

    func testDragStartedOnABackgroundDoesNothing() {
        let (model, interaction) = makeInteraction()
        let start = CGPoint(x: 5, y: 5)
        interaction.pointerMoved(from: start, to: CGPoint(x: 300, y: 5), in: size)
        XCTAssertNil(interaction.drag)
        interaction.pointerReleased(from: start, in: size)
        XCTAssertFalse(model.canUndo)
        XCTAssertEqual(labels(model.apps), ["Safari", "Mail", "Notes"])
    }

    func testSmallMovementIsAClickNotADrag() throws {
        let (model, interaction) = makeInteraction()
        let safari = try center(of: model.apps[0].id, in: interaction)
        interaction.pointerMoved(from: safari, to: CGPoint(x: safari.x + 2, y: safari.y), in: size)
        XCTAssertNil(interaction.drag)
        interaction.pointerReleased(from: safari, in: size)
        XCTAssertEqual(labels(model.selectedTiles), ["Safari"])
        XCTAssertFalse(model.canUndo)
    }

    func testClickOnATileSelectsIt() throws {
        let (model, interaction) = makeInteraction()
        let mail = try center(of: model.apps[1].id, in: interaction)
        interaction.pointerReleased(from: mail, in: size)
        XCTAssertEqual(labels(model.selectedTiles), ["Mail"])
        let downloads = try center(of: model.others[0].id, in: interaction)
        interaction.pointerReleased(from: downloads, in: size)
        XCTAssertEqual(labels(model.selectedTiles), ["Downloads"])
    }

    func testCommandClickTogglesATile() throws {
        let (model, interaction) = makeInteraction()
        interaction.pointerReleased(from: try center(of: model.apps[0].id, in: interaction), in: size)
        modifiers = .command
        interaction.pointerReleased(from: try center(of: model.apps[2].id, in: interaction), in: size)
        XCTAssertEqual(labels(model.selectedTiles), ["Safari", "Notes"])
        interaction.pointerReleased(from: try center(of: model.apps[0].id, in: interaction), in: size)
        XCTAssertEqual(labels(model.selectedTiles), ["Notes"])
    }

    func testShiftClickExtendsTheSelection() throws {
        let (model, interaction) = makeInteraction()
        interaction.pointerReleased(from: try center(of: model.apps[0].id, in: interaction), in: size)
        modifiers = .shift
        interaction.pointerReleased(from: try center(of: model.others[0].id, in: interaction), in: size)
        XCTAssertEqual(labels(model.selectedTiles), ["Safari", "Mail", "Notes", "Downloads"])
    }

    func testClickOnTheBackgroundClearsTheSelection() throws {
        let (model, interaction) = makeInteraction()
        model.select(model.apps[0].id)
        model.select(model.apps[1].id, .toggle)
        interaction.pointerReleased(from: CGPoint(x: 5, y: 5), in: size)
        XCTAssertTrue(model.selection.isEmpty)
        XCTAssertFalse(model.canUndo)
    }

    func testClickOnTheTrayAddsASpacerAfterTheSelection() throws {
        let (model, interaction) = makeInteraction()
        model.select(model.apps[0].id)
        let cell = try XCTUnwrap(interaction.tray(in: size).cells.first { $0.kind == .smallSpacer })
        interaction.pointerReleased(from: CGPoint(x: cell.frame.midX, y: cell.frame.midY), in: size)
        XCTAssertEqual(labels(model.apps), ["Safari", "Small spacer", "Mail", "Notes"])
    }

    func testAStaleDragIsDroppedWhenANewPressStarts() throws {
        let (model, interaction) = makeInteraction()
        let safari = try center(of: model.apps[0].id, in: interaction)
        let notes = try center(of: model.apps[2].id, in: interaction)
        interaction.pointerMoved(from: safari, to: CGPoint(x: safari.x + 100, y: safari.y), in: size)
        XCTAssertNotNil(interaction.drag)
        // The release of that gesture never came: the next press starts from elsewhere.
        interaction.pointerReleased(from: notes, in: size)
        XCTAssertNil(interaction.drag)
        XCTAssertEqual(labels(model.apps), ["Safari", "Mail", "Notes"], "the interrupted drag moved nothing")
        XCTAssertEqual(labels(model.selectedTiles), ["Notes"], "the new press is a click")
    }

    func testTheModelStaysUntouchedDuringADrag() throws {
        let (model, interaction) = makeInteraction()
        let notes = try center(of: model.apps[2].id, in: interaction)
        interaction.pointerMoved(from: try center(of: model.apps[0].id, in: interaction), to: CGPoint(x: notes.x + 12, y: notes.y), in: size)
        XCTAssertNotNil(interaction.drag)
        XCTAssertEqual(labels(model.apps), ["Safari", "Mail", "Notes"])
        XCTAssertFalse(model.canUndo)
    }
}
