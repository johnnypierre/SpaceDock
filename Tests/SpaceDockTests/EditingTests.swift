import XCTest
@testable import SpaceDock

final class EditingTests: ModelTestCase {
    func testLoadsTheDock() {
        let model = makeModel()
        XCTAssertEqual(labels(model.apps), ["Safari", "Mail", "Notes"])
        XCTAssertEqual(labels(model.others), ["Downloads"])
        XCTAssertFalse(model.dirty)
        XCTAssertFalse(model.canUndo)
        XCTAssertFalse(model.canRedo)
    }

    func testInsertSpacer() {
        let model = makeModel()
        model.insertSpacer(.spacer, in: .apps, at: 1)
        XCTAssertEqual(labels(model.apps), ["Safari", "Spacer", "Mail", "Notes"])
        // Out-of-range positions are clamped.
        model.insertSpacer(.smallSpacer, in: .others, at: 99)
        model.insertSpacer(.smallSpacer, in: .apps, at: -3)
        XCTAssertEqual(labels(model.apps), ["Small spacer", "Safari", "Spacer", "Mail", "Notes"])
        XCTAssertEqual(labels(model.others), ["Downloads", "Small spacer"])
    }

    func testInsertSpacerNextToAnItem() {
        let model = makeModel()
        let mail = model.apps[1].id
        model.insertSpacer(.spacer, nextTo: mail, after: true)
        model.insertSpacer(.smallSpacer, nextTo: mail, after: false)
        XCTAssertEqual(labels(model.apps), ["Safari", "Small spacer", "Mail", "Spacer", "Notes"])
    }

    func testMoveWithinASection() {
        let model = makeModel()
        model.move([model.apps[0].id], to: .apps, at: 2)
        XCTAssertEqual(labels(model.apps), ["Mail", "Notes", "Safari"])
    }

    func testAppsAndFoldersNeverChangeSection() {
        let model = makeModel()
        model.move([model.apps[0].id], to: .others, at: 0)
        model.move([model.others[0].id], to: .apps, at: 0)
        XCTAssertEqual(labels(model.apps), ["Safari", "Mail", "Notes"])
        XCTAssertEqual(labels(model.others), ["Downloads"])
        XCTAssertFalse(model.canUndo, "A refused move is not an edit")
    }

    func testSpacersChangeSection() {
        let model = makeModel()
        model.insertSpacer(.spacer, in: .apps, at: 0)
        model.move([model.apps[0].id], to: .others, at: 1)
        XCTAssertEqual(labels(model.apps), ["Safari", "Mail", "Notes"])
        XCTAssertEqual(labels(model.others), ["Downloads", "Spacer"])
    }

    func testRemove() {
        let model = makeModel()
        model.remove([model.apps[1].id])
        model.remove([model.others[0].id])
        XCTAssertEqual(labels(model.apps), ["Safari", "Notes"])
        XCTAssertEqual(labels(model.others), [])
    }

    func testToggleSpacerSize() {
        let model = makeModel()
        model.insertSpacer(.spacer, in: .apps, at: 1)
        let id = model.apps[1].id
        model.toggleSpacerSize(id)
        XCTAssertEqual(model.apps[1].kind, .smallSpacer)
        XCTAssertEqual(model.apps[1].id, id)
        model.toggleSpacerSize(id)
        XCTAssertEqual(model.apps[1].kind, .spacer)

        model.undo()
        XCTAssertEqual(model.apps[1].kind, .smallSpacer, "Each size change is an edit")
        model.redo()

        let undoable = model.canUndo
        model.toggleSpacerSize(model.apps[0].id)
        XCTAssertEqual(model.apps[0].kind, .item)
        XCTAssertEqual(model.canUndo, undoable)
    }

    func testUndoRedo() {
        let model = makeModel()
        model.insertSpacer(.spacer, in: .apps, at: 1)
        model.remove([model.apps[0].id])
        XCTAssertEqual(labels(model.apps), ["Spacer", "Mail", "Notes"])

        model.undo()
        XCTAssertEqual(labels(model.apps), ["Safari", "Spacer", "Mail", "Notes"])
        XCTAssertTrue(model.canRedo)
        model.undo()
        XCTAssertEqual(labels(model.apps), ["Safari", "Mail", "Notes"])
        XCTAssertFalse(model.canUndo)

        model.redo()
        model.redo()
        XCTAssertEqual(labels(model.apps), ["Spacer", "Mail", "Notes"])
        XCTAssertFalse(model.canRedo)

        // A new edit drops what could be redone.
        model.undo()
        model.move([model.apps[0].id], to: .apps, at: 3)
        XCTAssertFalse(model.canRedo)
        XCTAssertEqual(labels(model.apps), ["Spacer", "Mail", "Notes", "Safari"])
    }

    func testDirty() {
        let model = makeModel()
        model.insertSpacer(.spacer, in: .apps, at: 1)
        XCTAssertTrue(model.dirty)
        model.undo()
        XCTAssertFalse(model.dirty, "Back to the loaded state")
        model.redo()
        XCTAssertTrue(model.dirty)

        // Moving an item away and back leaves nothing to apply.
        model.undo()
        model.move([model.apps[0].id], to: .apps, at: 2)
        model.move([model.apps[2].id], to: .apps, at: 0)
        XCTAssertFalse(model.dirty)
        XCTAssertTrue(model.canUndo)
    }

    func testReloadDiscardsChanges() {
        let model = makeModel()
        model.insertSpacer(.spacer, in: .apps, at: 1)
        model.reload()
        XCTAssertEqual(labels(model.apps), ["Safari", "Mail", "Notes"])
        XCTAssertFalse(model.dirty)
        XCTAssertFalse(model.canUndo)
    }

    /// The menu commands that edit the Dock are off exactly while a dialog is up.
    func testAskingUserFollowsEveryDialog() {
        let model = makeModel()
        XCTAssertFalse(model.isAskingUser, "no dialog when the window opens")

        let dialogs: [WritableKeyPath<Dialogs, Bool>] = [
            \.confirmRestore, \.confirmReload, \.addingFiles, \.layout.naming, \.layout.confirmReplace, \.layout.confirmDelete,
        ]
        for dialog in dialogs {
            model.dialogs[keyPath: dialog] = true
            XCTAssertTrue(model.isAskingUser, "\(dialog)")
            // Dismissing a dialog clears the flag that presents it, and nothing else.
            model.dialogs[keyPath: dialog] = false
            XCTAssertFalse(model.isAskingUser, "\(dialog)")
        }

        model.errorMessage = "Something went wrong."
        XCTAssertTrue(model.isAskingUser)
        model.errorMessage = nil
        XCTAssertFalse(model.isAskingUser)
    }

    func testAConflictAsksTheUser() {
        let model = makeModel()
        model.insertSpacer(.spacer, in: .apps, at: 0)
        store.apps.removeLast()
        model.apply()
        XCTAssertTrue(model.conflict)
        XCTAssertTrue(model.isAskingUser)
        model.conflict = false
        XCTAssertFalse(model.isAskingUser)
        XCTAssertTrue(model.dirty, "the edit is still there, and the commands work on it again")
    }
}
