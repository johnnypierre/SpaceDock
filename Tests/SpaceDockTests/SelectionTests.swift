import XCTest
@testable import SpaceDock

/// Selection, and the edits that act on it.
final class SelectionTests: ModelTestCase {
    private func selectedLabels(_ model: DockModel) -> [String] {
        labels(model.selectedTiles)
    }

    // MARK: select

    func testReplaceKeepsOnlyTheLastTile() {
        let model = makeModel()
        model.select(model.apps[0].id)
        model.select(model.apps[2].id)
        XCTAssertEqual(selectedLabels(model), ["Notes"])
    }

    func testToggleAddsThenRemoves() {
        let model = makeModel()
        model.select(model.apps[0].id)
        model.select(model.apps[2].id, .toggle)
        XCTAssertEqual(selectedLabels(model), ["Safari", "Notes"])
        model.select(model.apps[0].id, .toggle)
        XCTAssertEqual(selectedLabels(model), ["Notes"])
    }

    func testSelectingAnUnknownTileChangesNothing() {
        let model = makeModel()
        model.select(model.apps[0].id)
        model.select(UUID())
        model.select(UUID(), .toggle)
        model.select(UUID(), .extend)
        XCTAssertEqual(selectedLabels(model), ["Safari"])
    }

    func testExtendSelectsTheRangeFromTheAnchor() {
        let model = makeModel()
        model.select(model.apps[0].id)
        model.select(model.apps[2].id, .extend)
        XCTAssertEqual(selectedLabels(model), ["Safari", "Mail", "Notes"])
    }

    func testExtendBackwards() {
        let model = makeModel()
        model.select(model.apps[2].id)
        model.select(model.apps[0].id, .extend)
        XCTAssertEqual(selectedLabels(model), ["Safari", "Mail", "Notes"])
    }

    func testExtendCrossesTheBoundaryBetweenAppsAndOthers() {
        let model = makeModel()
        model.select(model.apps[1].id)
        model.select(model.others[0].id, .extend)
        XCTAssertEqual(selectedLabels(model), ["Mail", "Notes", "Downloads"])
    }

    func testExtendWithoutAnchorSelectsTheTileAlone() {
        let model = makeModel()
        model.select(model.apps[2].id, .extend)
        XCTAssertEqual(selectedLabels(model), ["Notes"])
    }

    func testExtendAnchorIsTheLastClickedTile() {
        let model = makeModel()
        model.select(model.apps[0].id)
        model.select(model.apps[1].id, .toggle)   // the anchor is now Mail
        model.select(model.others[0].id, .extend)
        XCTAssertEqual(selectedLabels(model), ["Safari", "Mail", "Notes", "Downloads"])
    }

    func testDeselectAllAlsoForgetsTheAnchor() {
        let model = makeModel()
        model.select(model.apps[0].id)
        model.deselectAll()
        XCTAssertTrue(model.selection.isEmpty)
        model.select(model.apps[2].id, .extend)
        XCTAssertEqual(selectedLabels(model), ["Notes"])
    }

    func testSelectedTilesFollowDisplayOrder() {
        let model = makeModel()
        model.select(model.others[0].id)
        model.select(model.apps[2].id, .toggle)
        model.select(model.apps[0].id, .toggle)
        XCTAssertEqual(selectedLabels(model), ["Safari", "Notes", "Downloads"])
    }

    // MARK: selection cleanup

    func testRemoveDropsTheTileFromTheSelection() {
        let model = makeModel()
        model.select(model.apps[0].id)
        model.select(model.apps[1].id, .toggle)
        model.remove([model.apps[0].id])
        XCTAssertEqual(selectedLabels(model), ["Mail"])
        XCTAssertEqual(model.selection.count, 1)
    }

    func testUndoOfAnAddDropsTheNewTileFromTheSelection() throws {
        let model = makeModel()
        let url = try makeFile("Doc.txt")
        model.add([url])
        XCTAssertEqual(selectedLabels(model), ["Doc.txt"])
        model.undo()
        XCTAssertTrue(model.selection.isEmpty)
    }

    func testReloadClearsTheSelection() {
        let model = makeModel()
        model.select(model.apps[0].id)
        model.reload()
        XCTAssertTrue(model.selection.isEmpty)
    }

    func testLoadingALayoutDropsTilesThatNoLongerExist() throws {
        let model = makeModel()
        store.apps = [Raw.app("Terminal")]
        store.others = []
        model.reload()
        model.saveLayout(named: "Small")
        store.apps = [Raw.app("Safari"), Raw.app("Mail"), Raw.app("Notes")]
        store.others = [Raw.folder("Downloads")]
        model.reload()
        model.select(model.apps[0].id)
        model.select(model.apps[1].id, .toggle)
        model.loadLayout(try XCTUnwrap(model.layouts.first))
        XCTAssertEqual(labels(model.apps), ["Terminal"])
        XCTAssertTrue(model.selection.isEmpty)
    }

    // MARK: addSpacer

    func testAddSpacerAfterTheLastSelectedTile() {
        let model = makeModel()
        model.select(model.apps[0].id)
        model.select(model.apps[1].id, .toggle)
        model.addSpacer(.spacer)
        XCTAssertEqual(labels(model.apps), ["Safari", "Mail", "Spacer", "Notes"])
        XCTAssertEqual(selectedLabels(model), ["Spacer"])
    }

    func testAddSpacerAfterASelectedFolderGoesToTheOthers() {
        let model = makeModel()
        model.select(model.others[0].id)
        model.addSpacer(.smallSpacer)
        XCTAssertEqual(labels(model.others), ["Downloads", "Small spacer"])
        XCTAssertEqual(labels(model.apps), ["Safari", "Mail", "Notes"])
    }

    func testAddSpacerWithoutSelectionGoesAtTheEndOfTheApps() {
        let model = makeModel()
        model.addSpacer(.spacer)
        XCTAssertEqual(labels(model.apps), ["Safari", "Mail", "Notes", "Spacer"])
        XCTAssertEqual(labels(model.others), ["Downloads"])
    }

    // MARK: removeSelection

    func testRemoveSelectionIsOneUndoStep() {
        let model = makeModel()
        model.select(model.apps[0].id)
        model.select(model.apps[2].id, .toggle)
        model.select(model.others[0].id, .toggle)
        model.removeSelection()
        XCTAssertEqual(labels(model.apps), ["Mail"])
        XCTAssertTrue(model.others.isEmpty)
        model.undo()
        XCTAssertEqual(labels(model.apps), ["Safari", "Mail", "Notes"])
        XCTAssertEqual(labels(model.others), ["Downloads"])
        XCTAssertFalse(model.canUndo)
    }

    func testRemoveSelectionWithoutSelectionIsNotAnEdit() {
        let model = makeModel()
        model.removeSelection()
        XCTAssertFalse(model.canUndo)
        XCTAssertFalse(model.dirty)
    }

    // MARK: moveSelection

    func testMoveSelectionMovesTheBlockTogether() {
        let model = makeModel()
        store.apps = [Raw.app("A"), Raw.app("B"), Raw.app("C"), Raw.app("D")]
        model.reload()
        model.select(model.apps[1].id)
        model.select(model.apps[2].id, .toggle)
        model.moveSelection(by: 1)
        XCTAssertEqual(labels(model.apps), ["A", "D", "B", "C"])
        model.moveSelection(by: -2)
        XCTAssertEqual(labels(model.apps), ["B", "C", "A", "D"])
    }

    func testMoveSelectionStopsAtTheEdgeWithoutBreakingTheBlock() {
        let model = makeModel()
        model.select(model.apps[0].id)
        model.select(model.apps[1].id, .toggle)
        model.moveSelection(by: -1)
        XCTAssertEqual(labels(model.apps), ["Safari", "Mail", "Notes"])
        XCTAssertFalse(model.canUndo)
        // A move of several steps goes as far as the edge, no further.
        model.moveSelection(by: 5)
        XCTAssertEqual(labels(model.apps), ["Notes", "Safari", "Mail"])
    }

    func testMoveSelectionNonContiguousKeepsOrder() {
        let model = makeModel()
        store.apps = [Raw.app("A"), Raw.app("B"), Raw.app("C"), Raw.app("D"), Raw.app("E")]
        model.reload()
        model.select(model.apps[0].id)
        model.select(model.apps[2].id, .toggle)
        model.moveSelection(by: 1)
        XCTAssertEqual(labels(model.apps), ["B", "A", "D", "C", "E"])
    }

    func testMoveSelectionPerSectionStopsIndependently() {
        let model = makeModel()
        store.others = [Raw.folder("Downloads"), Raw.folder("Docs")]
        model.reload()
        model.select(model.apps[2].id)                // last of the apps: at the edge going down
        model.select(model.others[0].id, .toggle)
        model.moveSelection(by: 1)
        XCTAssertEqual(labels(model.apps), ["Safari", "Mail", "Notes"])
        XCTAssertEqual(labels(model.others), ["Docs", "Downloads"])
        // One step is one undo step.
        model.undo()
        XCTAssertEqual(labels(model.others), ["Downloads", "Docs"])
    }

    func testMoveSelectionWithoutSelectionDoesNothing() {
        let model = makeModel()
        model.moveSelection(by: 1)
        XCTAssertEqual(labels(model.apps), ["Safari", "Mail", "Notes"])
        XCTAssertFalse(model.canUndo)
    }

    // MARK: spacers

    func testHasSpacersAndRemoveAllSpacers() {
        let model = makeModel()
        XCTAssertFalse(model.hasSpacers)
        model.insertSpacer(.spacer, in: .apps, at: 1)
        model.insertSpacer(.smallSpacer, in: .others, at: 0)
        XCTAssertTrue(model.hasSpacers)
        model.removeAllSpacers()
        XCTAssertFalse(model.hasSpacers)
        XCTAssertEqual(labels(model.apps), ["Safari", "Mail", "Notes"])
        XCTAssertEqual(labels(model.others), ["Downloads"])
        // Both spacers came out in a single step.
        model.undo()
        XCTAssertTrue(model.hasSpacers)
        XCTAssertEqual(labels(model.apps), ["Safari", "Spacer", "Mail", "Notes"])
        XCTAssertEqual(labels(model.others), ["Small spacer", "Downloads"])
    }

    func testAFlexSpacerCountsAsASpacer() {
        store.apps = [Raw.app("Safari"), Raw.flexSpacer(), Raw.app("Mail")]
        store.others = [Raw.flexSpacer()]
        let model = makeModel()
        XCTAssertTrue(model.hasSpacers)

        // It selects, moves and goes away like the other spacers.
        model.select(model.apps[1].id)
        model.moveSelection(by: 1)
        XCTAssertEqual(labels(model.apps), ["Safari", "Mail", "Flexible spacer"])
        model.move(Array(model.selection), to: .others, at: 0)
        XCTAssertEqual(labels(model.others), ["Flexible spacer", "Flexible spacer"])

        model.removeAllSpacers()
        XCTAssertFalse(model.hasSpacers)
        XCTAssertEqual(labels(model.apps), ["Safari", "Mail"])
        XCTAssertEqual(model.others.count, 0)
        model.undo()
        XCTAssertEqual(model.others.count, 2, "Both came out in a single step")
    }

    func testRemoveAllSpacersWithNoneIsNotAnEdit() {
        let model = makeModel()
        model.removeAllSpacers()
        XCTAssertFalse(model.canUndo)
    }

    // MARK: helper

    private func makeFile(_ name: String) throws -> URL {
        let url = directory.appendingPathComponent(name)
        try Data("x".utf8).write(to: url)
        return url
    }
}
