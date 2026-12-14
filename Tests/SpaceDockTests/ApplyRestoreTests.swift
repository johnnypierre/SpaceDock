import XCTest
@testable import SpaceDock

final class ApplyRestoreTests: ModelTestCase {
    func testApplyBacksUpThenWrites() throws {
        let model = makeModel()
        let before = store.apps
        model.insertSpacer(.spacer, in: .apps, at: 1)
        var backedUp: [[String: Any]]?
        store.onWrite = { [unowned self] in
            backedUp = archive.backups().first.flatMap { DockArchive.read($0.url) }?.apps
        }

        model.apply()

        XCTAssertNil(model.errorMessage)
        assertSame(try XCTUnwrap(backedUp, "No backup before the write"), before)
        XCTAssertEqual(storeLabels(), ["Safari", "Spacer", "Mail", "Notes", "Downloads"])
        XCTAssertFalse(model.dirty)
        XCTAssertFalse(model.dockChangedSinceLoad())
        XCTAssertEqual(model.backups.count, 1)
        XCTAssertTrue(model.hasBackup)
        XCTAssertNotNil(model.originalBackup)
    }

    func testFlexSpacerIsWrittenBackUnchanged() throws {
        let flex = Raw.flexSpacer()
        store.apps = [Raw.app("Safari"), flex, Raw.app("Mail")]
        let model = makeModel()
        XCTAssertEqual(labels(model.apps), ["Safari", "Flexible spacer", "Mail"])
        XCTAssertFalse(model.dirty)

        model.move([model.apps[0].id], to: .apps, at: 2)
        model.saveLayout(named: "Flex")
        model.apply()

        XCTAssertNil(model.errorMessage)
        assertSame(store.apps, [flex, Raw.app("Mail"), Raw.app("Safari")])
        let layout = try XCTUnwrap(DockArchive.read(try XCTUnwrap(model.layouts.first).url))
        assertSame(layout.apps, store.apps)
        let backup = try XCTUnwrap(DockArchive.read(try XCTUnwrap(model.backups.first).url))
        assertSame(backup.apps, [Raw.app("Safari"), flex, Raw.app("Mail")])
    }

    func testConflict() {
        let model = makeModel()
        model.insertSpacer(.spacer, in: .apps, at: 1)
        XCTAssertFalse(model.dockChangedSinceLoad())

        store.apps.append(Raw.app("Maps"))
        XCTAssertTrue(model.dockChangedSinceLoad())
        model.apply()
        XCTAssertTrue(model.conflict)
        XCTAssertEqual(store.writeCount, 0)
        XCTAssertTrue(model.backups.isEmpty)

        model.apply(force: true)
        XCTAssertEqual(store.writeCount, 1)
        XCTAssertEqual(storeLabels(), ["Safari", "Spacer", "Mail", "Notes", "Downloads"])
        XCTAssertFalse(model.dockChangedSinceLoad())
        // The backup holds the Dock that was overwritten, Maps included.
        XCTAssertEqual(model.backups.first.flatMap { DockArchive.read($0.url) }?.apps.count, 4)
    }

    func testChangesTheDockFillsInAreNotConflicts() {
        let model = makeModel()
        store.apps[0]["GUID"] = 42
        XCTAssertFalse(model.dockChangedSinceLoad())
    }

    func testFailedApplyChangesNothing() {
        let model = makeModel()
        let before = (store.apps, store.others)
        model.insertSpacer(.spacer, in: .apps, at: 1)
        store.failure = NSError(spaceDock: 5, "Couldn't restart the Dock. Nothing was changed.")

        model.apply()

        XCTAssertEqual(model.errorMessage, "Couldn't restart the Dock. Nothing was changed.")
        assertSame(store.apps, before.0)
        assertSame(store.others, before.1)
        XCTAssertTrue(model.dirty, "The changes are still there, to apply again")
        XCTAssertFalse(model.dockChangedSinceLoad())
    }

    func testDemoModeNeverWrites() {
        let model = DockModel(demo: true)
        XCTAssertTrue(model.demo)
        model.insertSpacer(.spacer, in: .apps, at: 0)
        model.apply()
        XCTAssertEqual(model.errorMessage, "Demo mode: the Dock is not modified.")
        XCTAssertTrue(model.dirty)
        XCTAssertFalse(model.hasBackup)
    }

    func testRestore() throws {
        let model = makeModel()
        let first = store.apps
        model.insertSpacer(.spacer, in: .apps, at: 1)
        model.apply()
        model.remove([model.apps[0].id])
        model.apply()
        XCTAssertEqual(model.backups.count, 2)

        // The oldest backup holds the first state.
        model.restore(try XCTUnwrap(model.backups.last))

        XCTAssertNil(model.errorMessage)
        assertSame(store.apps, first)
        XCTAssertEqual(labels(model.apps), ["Safari", "Mail", "Notes"])
        XCTAssertFalse(model.dirty)
        XCTAssertFalse(model.canUndo)
        // The state replaced by the restore is the newest backup: the restore can be undone.
        XCTAssertEqual(model.backups.count, 3)
        let replaced = try XCTUnwrap(DockArchive.read(model.backups[0].url))
        XCTAssertEqual(replaced.apps.map { DockTile(raw: $0).label }, ["Spacer", "Mail", "Notes"])
    }

    func testRestoreOriginal() throws {
        let model = makeModel()
        let first = store.apps
        for _ in 0..<3 {
            model.insertSpacer(.spacer, in: .apps, at: 0)
            model.apply()
        }
        model.restore(try XCTUnwrap(model.originalBackup))
        assertSame(store.apps, first)
        XCTAssertNotNil(model.originalBackup, "Restoring the original keeps it")
    }

    func testFailedRestoreChangesNothing() throws {
        let model = makeModel()
        model.insertSpacer(.spacer, in: .apps, at: 1)
        model.apply()
        let current = store.apps
        store.failure = NSError(spaceDock: 5, "Couldn't write the Dock preferences. Nothing was changed.")

        model.restore(try XCTUnwrap(model.backups.first))

        XCTAssertEqual(model.errorMessage, "Couldn't write the Dock preferences. Nothing was changed.")
        assertSame(store.apps, current)
        XCTAssertEqual(labels(model.apps), ["Safari", "Spacer", "Mail", "Notes"])
    }

    func testUnreadableBackup() throws {
        let model = makeModel()
        model.insertSpacer(.spacer, in: .apps, at: 1)
        model.apply()
        let backup = try XCTUnwrap(model.backups.first)
        try Data("not a plist".utf8).write(to: backup.url)

        model.restore(backup)

        XCTAssertEqual(model.errorMessage, "The backup can't be read.")
        XCTAssertEqual(store.writeCount, 1)
    }
}
