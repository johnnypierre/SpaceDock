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

    func testFlexSpacerFromTheTray() throws {
        let (model, interaction) = makeInteraction()
        let cell = try XCTUnwrap(interaction.tray(in: size).cells.first { $0.kind == .flexSpacer })
        let mail = try center(of: model.apps[1].id, in: interaction)
        let notes = try center(of: model.apps[2].id, in: interaction)
        drag(interaction, from: CGPoint(x: cell.frame.midX, y: cell.frame.midY), to: CGPoint(x: (mail.x + notes.x) / 2, y: mail.y))
        XCTAssertEqual(labels(model.apps), ["Safari", "Mail", "Flexible spacer", "Notes"])
        XCTAssertEqual(model.selectedTiles.map(\.kind), [.flexSpacer])
        XCTAssertEqual(model.apps[2].raw["tile-type"] as? String, "flex-spacer-tile")
        model.undo()
        XCTAssertEqual(labels(model.apps), ["Safari", "Mail", "Notes"], "One drag, one edit")
    }

    // MARK: - A stretched flexible spacer

    /// Safari, a flexible spacer, Mail and Notes: the spacer takes most of the Dock's length.
    private func makeStretchedInteraction() -> (DockModel, DockInteraction, CGRect) {
        store.apps = [Raw.app("Safari"), Raw.flexSpacer(), Raw.app("Mail"), Raw.app("Notes")]
        let (model, interaction) = makeInteraction()
        return (model, interaction, interaction.layout(in: size).frames[model.apps[1].id] ?? .zero)
    }

    func testClickAnywhereOnAStretchedSpacerSelectsIt() throws {
        let (model, interaction, flex) = makeStretchedInteraction()
        XCTAssertGreaterThan(flex.width, 400)
        for x in [flex.minX + 2, flex.midX, flex.maxX - 2] {
            interaction.pointerReleased(from: CGPoint(x: x, y: flex.midY), in: size)
            XCTAssertEqual(model.selectedTiles.map(\.kind), [.flexSpacer], "x = \(x)")
            model.deselectAll()
        }
        // Beside the bar, nothing.
        interaction.pointerReleased(from: CGPoint(x: flex.midX, y: flex.minY - 40), in: size)
        XCTAssertTrue(model.selection.isEmpty)
    }

    func testInsertionIndexAcrossAStretchedSpacer() throws {
        let (model, interaction, flex) = makeStretchedInteraction()
        let layout = interaction.layout(in: size)
        let ids = model.apps.map(\.id)
        // Before the middle of the spacer, an item goes before it; past the middle, after it.
        XCTAssertEqual(layout.insertionIndex(at: CGPoint(x: flex.minX + 20, y: flex.midY), among: ids), 1)
        XCTAssertEqual(layout.insertionIndex(at: CGPoint(x: flex.midX - 1, y: flex.midY), among: ids), 1)
        XCTAssertEqual(layout.insertionIndex(at: CGPoint(x: flex.midX + 1, y: flex.midY), among: ids), 2)
        XCTAssertEqual(layout.insertionIndex(at: CGPoint(x: flex.maxX - 20, y: flex.midY), among: ids), 2)
    }

    func testDraggingAnItemAcrossAStretchedSpacer() throws {
        let (model, interaction, flex) = makeStretchedInteraction()
        let notes = try center(of: model.apps[3].id, in: interaction)
        let left = CGPoint(x: flex.minX + 20, y: flex.midY), right = CGPoint(x: flex.maxX - 20, y: flex.midY)

        // The gap opens on the side the pointer is on, the Dock keeping its length: the spacer gives way.
        let before = interaction.layout(in: size)
        interaction.pointerMoved(from: notes, to: right, in: size)
        XCTAssertEqual(interaction.drag?.target, DockInteraction.Target(section: .apps, index: 2))
        let during = interaction.layout(in: size)
        XCTAssertEqual(during.bar.minX, before.bar.minX)
        XCTAssertEqual(during.bar.maxX, before.bar.maxX)
        XCTAssertEqual(try XCTUnwrap(during.gap).minX, try XCTUnwrap(during.frames[model.apps[1].id]).maxX + DockLayout.spacing, accuracy: 0.001)

        interaction.pointerMoved(from: notes, to: left, in: size)
        XCTAssertEqual(interaction.drag?.target, DockInteraction.Target(section: .apps, index: 1))
        XCTAssertLessThan(try XCTUnwrap(interaction.layout(in: size).gap).maxX, try XCTUnwrap(interaction.layout(in: size).frames[model.apps[1].id]).minX)
        interaction.pointerReleased(from: notes, in: size)
        XCTAssertEqual(labels(model.apps), ["Safari", "Notes", "Flexible spacer", "Mail"])

        drag(interaction, from: try center(of: model.apps[1].id, in: interaction), to: CGPoint(x: size.width - 60, y: size.height / 2))
        XCTAssertEqual(labels(model.apps), ["Safari", "Flexible spacer", "Mail", "Notes"])
    }

    func testTheDropZoneFollowsTheStretchedBar() throws {
        let (model, interaction, flex) = makeStretchedInteraction()
        let layout = interaction.layout(in: size)
        XCTAssertEqual(layout.dropZone.minX, layout.bar.minX - layout.tileSize)
        // The far end of the bar is inside the drop zone; far above it, the item leaves the Dock.
        let mail = try center(of: model.apps[2].id, in: interaction)
        interaction.pointerMoved(from: mail, to: CGPoint(x: flex.maxX - 20, y: flex.midY), in: size)
        XCTAssertNotNil(interaction.drag?.target)
        interaction.pointerMoved(from: mail, to: CGPoint(x: flex.midX, y: flex.midY - 250), in: size)
        XCTAssertNil(interaction.drag?.target)
        interaction.pointerReleased(from: mail, in: size)
        XCTAssertEqual(labels(model.apps), ["Safari", "Flexible spacer", "Notes"])
    }

    func testGrabbingAStretchedSpacerCentersItsBlockUnderThePointer() throws {
        let (model, interaction, flex) = makeStretchedInteraction()
        let flexID = model.apps[1].id
        // Grabbed at its far end, with a group: the block of the spacer follows the pointer.
        model.select(model.apps[0].id)
        model.select(flexID, .toggle)
        let grab = CGPoint(x: flex.maxX - 10, y: flex.midY)
        interaction.pointerMoved(from: grab, to: CGPoint(x: grab.x, y: grab.y - 30), in: size)
        let dragged = try XCTUnwrap(interaction.drag)
        XCTAssertEqual(dragged.tileIDs, [model.apps[0].id, flexID])
        XCTAssertEqual(try XCTUnwrap(dragged.center(of: flexID, in: interaction.layout(in: size))).x, grab.x, accuracy: 0.001)
        // The group closes up with the spacer at its display length, a full spacer's: Safari sits one cell before it.
        let tile = interaction.layout(in: size).tileSize
        let safari = try XCTUnwrap(dragged.center(of: model.apps[0].id, in: interaction.layout(in: size)))
        XCTAssertEqual(grab.x - safari.x, DockLayout.cellLength(of: .item, tileSize: tile) / 2 + DockLayout.spacing + DockLayout.cellLength(of: .spacer, tileSize: tile) / 2, accuracy: 0.001)
        interaction.pointerReleased(from: grab, in: size)
    }

    func testDragOutAStretchedSpacerRemovesIt() throws {
        let (model, interaction, flex) = makeStretchedInteraction()
        let grab = CGPoint(x: flex.maxX - 10, y: flex.midY)
        drag(interaction, from: grab, to: CGPoint(x: grab.x, y: grab.y - 250))
        XCTAssertEqual(labels(model.apps), ["Safari", "Mail", "Notes"])
    }

    func testAFlexibleSpacerFromTheTrayIntoAStretchedDock() throws {
        let (model, interaction, flex) = makeStretchedInteraction()
        let cell = try XCTUnwrap(interaction.tray(in: size).cells.first { $0.kind == .flexSpacer })
        drag(interaction, from: CGPoint(x: cell.frame.midX, y: cell.frame.midY), to: CGPoint(x: flex.midX + 30, y: flex.midY))
        XCTAssertEqual(labels(model.apps), ["Safari", "Flexible spacer", "Flexible spacer", "Mail", "Notes"])
    }

    func testTheOpenAppsStayAfterAStretchedSpacer() throws {
        openApps = [URL(fileURLWithPath: "/Applications/Maps.app")]
        let (model, interaction, flex) = makeStretchedInteraction()
        let layout = interaction.layout(in: size)
        let maps = try XCTUnwrap(layout.frames[try XCTUnwrap(model.transientApps.first).id])
        let downloads = try XCTUnwrap(layout.frames[model.others[0].id])
        let notes = try XCTUnwrap(layout.frames[model.apps[3].id])
        XCTAssertGreaterThan(maps.minX, notes.maxX)
        XCTAssertGreaterThan(flex.maxX, flex.minX + 300)
        XCTAssertEqual(downloads.maxX, layout.bar.maxX - DockLayout.barPadding, accuracy: 0.001)
        // Still out of reach of the gesture.
        let start = CGPoint(x: maps.midX, y: maps.midY)
        interaction.pointerMoved(from: start, to: CGPoint(x: start.x - 100, y: start.y), in: size)
        XCTAssertNil(interaction.drag)
        // A spacer dropped past the separator joins the folders, the bar still spanning the whole length.
        let cell = try XCTUnwrap(interaction.tray(in: size).cells.first { $0.kind == .spacer })
        drag(interaction, from: CGPoint(x: cell.frame.midX, y: cell.frame.midY), to: CGPoint(x: downloads.midX + 10, y: downloads.midY))
        XCTAssertEqual(labels(model.others), ["Downloads", "Spacer"])
        XCTAssertEqual(interaction.layout(in: size).bar.maxX, size.width - DockLayout.margin)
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

    func testClickOnTheFlexibleCellOfTheTrayAddsAFlexSpacer() throws {
        let (model, interaction) = makeInteraction()
        model.select(model.apps[0].id)
        let cell = try XCTUnwrap(interaction.tray(in: size).cells.first { $0.kind == .flexSpacer })
        interaction.pointerReleased(from: CGPoint(x: cell.frame.midX, y: cell.frame.midY), in: size)
        XCTAssertEqual(labels(model.apps), ["Safari", "Flexible spacer", "Mail", "Notes"])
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
