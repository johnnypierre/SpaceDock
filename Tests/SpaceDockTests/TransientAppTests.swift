import XCTest
@testable import SpaceDock

final class TransientAppTests: ModelTestCase {
    private func app(_ name: String) -> URL {
        URL(fileURLWithPath: "/Applications/\(name).app")
    }

    private func describe(_ entries: [TransientApp.Entry]) -> [String] {
        entries.map { "\($0.url.deletingPathExtension().lastPathComponent):\($0.reason == .open ? "open" : "recent")" }
    }

    func testOpenAppsThenRecentsWithoutDuplicates() {
        let pinnedAsPlainPath: [String: Any] = [
            "tile-type": "file-tile",
            "tile-data": ["file-data": ["_CFURLString": "/Applications/Mail.app", "_CFURLStringType": 0]],
        ]
        let webPage: [String: Any] = [
            "tile-type": "url-tile",
            "tile-data": ["label": "Example", "url": ["_CFURLString": "https://example.com"]],
        ]
        var appearance = DockAppearance()
        appearance.recentCount = 2

        let entries = TransientApp.entries(
            pinned: [DockTile(raw: pinnedAsPlainPath), DockTile(raw: Raw.spacer())],
            open: [
                app("Maps"),
                // Pinned, written in another form.
                URL(fileURLWithPath: "/Applications/Mail.app/"),
                URL(fileURLWithPath: "/System/Library/CoreServices/Finder.app"),
                app("Maps"),
                app("Calendar"),
            ],
            recents: [Raw.app("Maps"), webPage, Raw.app("Mail"), Raw.app("Notes"), Raw.app("Books"), Raw.app("Chess")],
            appearance: appearance
        )

        XCTAssertEqual(describe(entries), ["Maps:open", "Calendar:open", "Notes:recent", "Books:recent"])
    }

    func testRecentsTurnedOff() {
        var appearance = DockAppearance()
        appearance.showsRecents = false
        let entries = TransientApp.entries(pinned: [], open: [app("Maps")], recents: [Raw.app("Notes")], appearance: appearance)
        XCTAssertEqual(describe(entries), ["Maps:open"])

        appearance.showsRecents = true
        appearance.recentCount = 0
        XCTAssertEqual(
            describe(TransientApp.entries(pinned: [], open: [], recents: [Raw.app("Notes")], appearance: appearance)), []
        )
    }

    func testShownAfterLoading() {
        store.recents = [Raw.app("Books")]
        openApps = [app("Maps")]
        let model = makeModel()
        XCTAssertEqual(describe(model.transientApps.map(\.entry)), ["Maps:open", "Books:recent"])
        XCTAssertEqual(model.transientApps.map(\.tile.kind), [.item, .item])
    }

    func testFollowsTheEditor() {
        openApps = [app("Mail")]
        let model = makeModel()
        XCTAssertTrue(model.transientApps.isEmpty, "Mail is pinned")

        // Once applied, the Dock would show the open Mail after the pinned apps.
        model.remove([model.apps[1].id])
        XCTAssertEqual(describe(model.transientApps.map(\.entry)), ["Mail:open"])
        model.undo()
        XCTAssertTrue(model.transientApps.isEmpty)
    }

    func testRefreshKeepsEditsAndHistory() {
        openApps = [app("Maps")]
        let model = makeModel()
        model.insertSpacer(.spacer, in: .apps, at: 1)
        let maps = model.transientApps[0].id

        openApps = [app("Maps"), app("Calendar")]
        store.recents = [Raw.app("Books")]
        model.refreshTransientApps()

        XCTAssertEqual(describe(model.transientApps.map(\.entry)), ["Maps:open", "Calendar:open", "Books:recent"])
        XCTAssertEqual(model.transientApps[0].id, maps, "An app still listed keeps its tile")
        XCTAssertEqual(labels(model.apps), ["Safari", "Spacer", "Mail", "Notes"])
        XCTAssertTrue(model.dirty)
        XCTAssertTrue(model.canUndo)
        XCTAssertEqual(store.writeCount, 0)

        model.undo()
        XCTAssertEqual(labels(model.apps), ["Safari", "Mail", "Notes"])
        XCTAssertFalse(model.canUndo, "The refresh is not an edit")
    }

    func testKeepInDockIsOneUndoableEdit() throws {
        let maps = URL(fileURLWithPath: "/System/Applications/Maps.app")
        try XCTSkipUnless(FileManager.default.fileExists(atPath: maps.path), "Needs Maps, which ships with macOS")
        openApps = [maps]
        let model = makeModel()
        let app = try XCTUnwrap(model.transientApps.first)

        model.keep(app)

        XCTAssertEqual(model.apps.count, 4)
        XCTAssertEqual(DockTile.target(of: model.apps[3].raw), DockTile.target(ofFile: maps))
        XCTAssertEqual(model.selection, [model.apps[3].id])
        XCTAssertTrue(model.transientApps.isEmpty)
        XCTAssertTrue(model.dirty)

        model.undo()
        XCTAssertEqual(labels(model.apps), ["Safari", "Mail", "Notes"])
        XCTAssertEqual(model.transientApps.map(\.entry.url), [maps])
        XCTAssertFalse(model.canUndo)
    }

    func testNeverEditable() throws {
        openApps = [app("Maps")]
        let model = makeModel()
        let id = try XCTUnwrap(model.transientApps.first).id

        model.select(id)
        model.select(id, .toggle)
        XCTAssertTrue(model.selection.isEmpty)
        model.remove([id])
        model.move([id], to: .apps, at: 0)
        XCTAssertFalse(model.canUndo)
        XCTAssertEqual(model.transientApps.map(\.id), [id])
    }

    func testDemoShowsNone() {
        let model = DockModel(demo: true)
        XCTAssertTrue(model.transientApps.isEmpty)
        XCTAssertEqual(model.edge, .bottom)
    }

    func testEdgeIsReadOnReloadAndIsNoConflict() {
        let model = makeModel()
        XCTAssertEqual(model.edge, .bottom)
        store.settings.edge = .left
        XCTAssertFalse(model.dockChangedSinceLoad(), "Moving the Dock is not an edit made elsewhere")
        XCTAssertEqual(model.edge, .bottom)
        model.reload()
        XCTAssertEqual(model.edge, .left)
    }
}

final class DockAppearanceTests: XCTestCase {
    func testOrientation() {
        XCTAssertEqual(DockEdge(orientation: nil), .bottom, "The Dock writes nothing while at the bottom")
        XCTAssertEqual(DockEdge(orientation: "bottom"), .bottom)
        XCTAssertEqual(DockEdge(orientation: "left"), .left)
        XCTAssertEqual(DockEdge(orientation: "right"), .right)
        XCTAssertEqual(DockEdge(orientation: "top"), .bottom)
        XCTAssertEqual(DockEdge(orientation: 1), .bottom)
        XCTAssertTrue(DockEdge.left.isVertical)
        XCTAssertFalse(DockEdge.bottom.isVertical)
    }

    func testPreferences() {
        XCTAssertEqual(DockAppearance(preferences: [:]), DockAppearance())
        XCTAssertEqual(DockAppearance().edge, .bottom)
        XCTAssertTrue(DockAppearance().showsRecents)
        XCTAssertEqual(DockAppearance().recentCount, 3)

        // As CFPreferences hands them over.
        let read = DockAppearance(preferences: [
            "orientation": "right" as NSString,
            "show-recents": kCFBooleanFalse as Any,
            "show-recent-count": NSNumber(value: 5),
        ])
        XCTAssertEqual(read.edge, .right)
        XCTAssertFalse(read.showsRecents)
        XCTAssertEqual(read.recentCount, 5)

        let malformed = DockAppearance(preferences: ["show-recents": "no", "show-recent-count": -2])
        XCTAssertTrue(malformed.showsRecents)
        XCTAssertEqual(malformed.recentCount, 0)
    }
}
