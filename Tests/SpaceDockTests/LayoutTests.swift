import XCTest
@testable import SpaceDock

final class LayoutTests: ModelTestCase {
    func testNameSanitizing() {
        XCTAssertEqual(DockArchive.layoutName(from: "Work"), "Work")
        XCTAssertEqual(DockArchive.layoutName(from: "  Home/Office: big  \n"), "Home-Office- big")
        XCTAssertEqual(DockArchive.layoutName(from: "..hidden"), "hidden")
        XCTAssertEqual(DockArchive.layoutName(from: " . spaced"), "spaced")
        XCTAssertNil(DockArchive.layoutName(from: ""))
        XCTAssertNil(DockArchive.layoutName(from: "   "))
        XCTAssertNil(DockArchive.layoutName(from: "..."))
    }

    func testSaveIncludesUnappliedChanges() throws {
        let model = makeModel()
        model.insertSpacer(.spacer, in: .apps, at: 1)
        model.saveLayout(named: " Work/Home ")

        XCTAssertNil(model.errorMessage)
        XCTAssertEqual(model.layouts.map(\.name), ["Work-Home"])
        let layout = try XCTUnwrap(model.layouts.first)
        XCTAssertEqual(layout.url.resolvingSymlinksInPath(), directory.appendingPathComponent("Layouts/Work-Home.plist").resolvingSymlinksInPath())
        // The format of `defaults import com.apple.dock`.
        let plist = try PropertyListSerialization.propertyList(from: Data(contentsOf: layout.url), format: nil)
        let dict = try XCTUnwrap(plist as? [String: Any])
        XCTAssertEqual(Set(dict.keys), ["persistent-apps", "persistent-others"])
        let saved = try XCTUnwrap(DockArchive.read(layout.url))
        XCTAssertEqual(saved.apps.map { DockTile(raw: $0).label }, ["Safari", "Spacer", "Mail", "Notes"])
        XCTAssertEqual(store.writeCount, 0, "Saving a layout doesn't touch the Dock")
        XCTAssertTrue(model.dirty)
    }

    func testListSortedByName() {
        let model = makeModel()
        for name in ["layout 10", "Layout 2", "alpha", "Beta"] {
            model.saveLayout(named: name)
        }
        XCTAssertEqual(model.layouts.map(\.name), ["alpha", "Beta", "Layout 2", "layout 10"])
    }

    func testOverwrite() throws {
        let model = makeModel()
        model.saveLayout(named: "Work")
        XCTAssertTrue(model.layoutExists(named: " Work "))
        XCTAssertFalse(model.layoutExists(named: "Home"))
        XCTAssertFalse(model.layoutExists(named: "  "))

        model.insertSpacer(.smallSpacer, in: .apps, at: 0)
        model.saveLayout(named: "Work")

        XCTAssertEqual(model.layouts.count, 1)
        let saved = try XCTUnwrap(DockArchive.read(try XCTUnwrap(model.layouts.first).url))
        XCTAssertEqual(saved.apps.count, 4)
    }

    func testLoadIsOneUndoableEdit() throws {
        let model = makeModel()
        model.insertSpacer(.spacer, in: .apps, at: 1)
        model.remove([model.others[0].id])
        model.saveLayout(named: "Spaced")
        model.reload()
        model.remove([model.apps[2].id])
        let beforeLoad = labels(model.apps)

        model.loadLayout(try XCTUnwrap(model.layouts.first))

        XCTAssertEqual(labels(model.apps), ["Safari", "Spacer", "Mail", "Notes"])
        XCTAssertEqual(labels(model.others), [])
        XCTAssertTrue(model.dirty)
        XCTAssertEqual(store.writeCount, 0, "Loaded, not applied")

        model.undo()
        XCTAssertEqual(labels(model.apps), beforeLoad)
        XCTAssertEqual(labels(model.others), ["Downloads"])
        model.redo()
        XCTAssertEqual(labels(model.apps), ["Safari", "Spacer", "Mail", "Notes"])

        model.apply()
        XCTAssertEqual(storeLabels(), ["Safari", "Spacer", "Mail", "Notes"])
    }

    func testDelete() throws {
        let model = makeModel()
        model.saveLayout(named: "Work")
        model.saveLayout(named: "Home")
        let work = try XCTUnwrap(model.layouts.first { $0.name == "Work" })
        var trashed: [URL] = []
        model.moveToTrash = { trashed.append($0); try FileManager.default.removeItem(at: $0) }

        model.deleteLayout(work)

        XCTAssertEqual(trashed, [work.url])
        XCTAssertEqual(model.layouts.map(\.name), ["Home"])
    }

    func testDemoRemovesALayoutWithoutTheTrash() throws {
        let model = DockModel(store: store, supportDirectory: directory, demo: true)
        model.moveToTrash = { _ in XCTFail("A layout of the demo went to the user's Trash") }
        model.saveLayout(named: "Work")
        let work = try XCTUnwrap(model.layouts.first)

        model.deleteLayout(work)

        XCTAssertNil(model.errorMessage)
        XCTAssertTrue(model.layouts.isEmpty)
        XCTAssertFalse(FileManager.default.fileExists(atPath: work.url.path))
    }

    func testErrors() throws {
        let model = makeModel()
        model.saveLayout(named: "   ")
        XCTAssertEqual(model.errorMessage, "A layout needs a name.")
        XCTAssertTrue(model.layouts.isEmpty)

        model.errorMessage = nil
        model.saveLayout(named: "Broken")
        let broken = try XCTUnwrap(model.layouts.first)
        try Data("not a plist".utf8).write(to: broken.url)
        model.loadLayout(broken)
        XCTAssertEqual(model.errorMessage, "The layout “Broken” can't be read.")
        XCTAssertFalse(model.canUndo)
    }
}
