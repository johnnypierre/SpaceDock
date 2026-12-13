import XCTest
@testable import SpaceDock

/// Tiles made from files, and adding them to the Dock.
final class AddFilesTests: ModelTestCase {
    private func makeDirectory(_ name: String) throws -> URL {
        let url = directory.appendingPathComponent(name, isDirectory: true)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    private func makeFile(_ name: String) throws -> URL {
        let url = directory.appendingPathComponent(name)
        try Data("x".utf8).write(to: url)
        return url
    }

    /// An empty directory named `.app`, if the system takes it for an application.
    private func makeApp(_ name: String) throws -> URL {
        let app = try makeDirectory(name)
        let values = try app.resourceValues(forKeys: [.isApplicationKey])
        try XCTSkipUnless(values.isApplication == true, "an empty .app directory is not seen as an app here")
        return app
    }

    /// The temporary directory is itself reached through a symbolic link (/var -> /private/var).
    private func resolvedPath(_ url: URL) -> String {
        url.resolvingSymlinksInPath().path
    }

    private func fileString(_ tile: DockTile) -> String? {
        let data = tile.raw["tile-data"] as? [String: Any]
        return (data?["file-data"] as? [String: Any])?["_CFURLString"] as? String
    }

    private func rawTile(_ type: String, _ string: String) -> [String: Any] {
        ["tile-type": type, "tile-data": ["file-data": ["_CFURLString": string, "_CFURLStringType": 15]]]
    }

    // MARK: DockTile(fileURL:)

    func testTileForAFolder() throws {
        let folder = try makeDirectory("Projects")
        XCTAssertEqual(DockTile.section(for: folder), .others)
        let tile = DockTile(fileURL: folder)
        XCTAssertEqual(tile.kind, .item)
        XCTAssertEqual(tile.raw["tile-type"] as? String, "directory-tile")
        XCTAssertEqual(tile.label, "Projects")
        XCTAssertEqual(fileString(tile)?.hasSuffix("/Projects/"), true, "a folder ends with a slash")
        XCTAssertEqual(fileString(tile)?.hasPrefix("file://"), true)
    }

    func testTileForAPlainFile() throws {
        let file = try makeFile("notes.txt")
        XCTAssertEqual(DockTile.section(for: file), .others)
        let tile = DockTile(fileURL: file)
        XCTAssertEqual(tile.raw["tile-type"] as? String, "file-tile")
        XCTAssertEqual(tile.label, "notes.txt")
        XCTAssertEqual(fileString(tile)?.hasSuffix("/notes.txt"), true, "no trailing slash")
    }

    func testTileForAnApp() throws {
        let app = try makeApp("Fake.app")
        XCTAssertEqual(DockTile.section(for: app), .apps)
        let tile = DockTile(fileURL: app)
        XCTAssertEqual(tile.raw["tile-type"] as? String, "file-tile")
        XCTAssertEqual(tile.label, "Fake", "the .app extension is not shown")
        XCTAssertEqual(fileString(tile)?.hasSuffix("/Fake.app/"), true)
    }

    func testSymbolicLinkIsResolvedOneLevel() throws {
        let folder = try makeDirectory("Real")
        let link = directory.appendingPathComponent("Link")
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: folder)
        let tile = DockTile(fileURL: link)
        XCTAssertEqual(tile.label, "Real")
        XCTAssertEqual(tile.raw["tile-type"] as? String, "directory-tile")
        XCTAssertEqual(fileString(tile)?.hasSuffix("/Real/"), true)
    }

    func testChainOfSymbolicLinksToAnApp() throws {
        let app = try makeApp("Real.app")
        let first = directory.appendingPathComponent("l1.app"), second = directory.appendingPathComponent("l2.app")
        try FileManager.default.createSymbolicLink(at: first, withDestinationURL: app)
        try FileManager.default.createSymbolicLink(at: second, withDestinationURL: first)

        XCTAssertEqual(DockTile.section(for: second), .apps)
        let tile = DockTile(fileURL: second)
        XCTAssertEqual(tile.raw["tile-type"] as? String, "file-tile")
        XCTAssertEqual(tile.label, "Real")
        XCTAssertEqual(fileString(tile)?.hasSuffix("/l1.app/"), true, "resolved one level, written as a bundle")
        XCTAssertEqual(DockTile.target(of: tile.raw), resolvedPath(app))
    }

    func testChainOfSymbolicLinksToAFolder() throws {
        let folder = try makeDirectory("Real")
        let first = directory.appendingPathComponent("l1"), second = directory.appendingPathComponent("l2")
        try FileManager.default.createSymbolicLink(at: first, withDestinationURL: folder)
        try FileManager.default.createSymbolicLink(at: second, withDestinationURL: first)

        XCTAssertEqual(DockTile.section(for: second), .others)
        let tile = DockTile(fileURL: second)
        XCTAssertEqual(tile.raw["tile-type"] as? String, "directory-tile")
        XCTAssertEqual(tile.label, "Real")
        XCTAssertEqual(fileString(tile)?.hasSuffix("/l1/"), true, "resolved one level, written as a folder")
    }

    // MARK: identity / target

    func testTargetIgnoresTheFormOfThePath() {
        let forms = [
            "/Applications/Mail.app",
            "/Applications/Mail.app/",
            "file:///Applications/Mail.app",
            "file:///Applications/Mail.app/",
        ]
        let targets = Set(forms.map { DockTile.target(of: rawTile("file-tile", $0)) })
        XCTAssertEqual(targets, ["/Applications/Mail.app"])
    }

    func testTargetDecodesPercentEncoding() {
        let encoded = DockTile.target(of: rawTile("file-tile", "file:///Applications/Some%20App.app/"))
        let plain = DockTile.target(of: rawTile("file-tile", "/Applications/Some App.app"))
        XCTAssertEqual(encoded, "/Applications/Some App.app")
        XCTAssertEqual(encoded, plain)
    }

    func testTargetResolvesSymbolicLinks() throws {
        let folder = try makeDirectory("Real")
        let link = directory.appendingPathComponent("Link")
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: folder)
        let viaLink = DockTile.target(of: rawTile("directory-tile", link.path))
        XCTAssertEqual(viaLink, DockTile.target(of: rawTile("directory-tile", folder.path)))
        XCTAssertEqual(viaLink, resolvedPath(folder))
        XCTAssertEqual(
            DockTile.identity(of: rawTile("directory-tile", link.path)),
            DockTile.identity(of: rawTile("directory-tile", folder.path))
        )
    }

    func testTargetOfFileMatchesTargetOfItsTile() throws {
        let folder = try makeDirectory("Docs")
        XCTAssertEqual(DockTile.target(ofFile: folder), DockTile.target(of: DockTile(fileURL: folder).raw))
        XCTAssertEqual(DockTile.target(ofFile: folder), resolvedPath(folder))
    }

    func testTargetIsReadOnceWhenTheTileIsMade() throws {
        let first = try makeDirectory("First"), second = try makeDirectory("Second")
        let link = directory.appendingPathComponent("Link")
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: first)
        let tile = DockTile(raw: rawTile("directory-tile", link.path))
        XCTAssertEqual(tile.target, resolvedPath(first))

        // Pointed elsewhere afterwards: the tile keeps what it read, the disk is not asked again.
        try FileManager.default.removeItem(at: link)
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: second)
        XCTAssertEqual(DockTile.target(of: tile.raw), resolvedPath(second))
        XCTAssertEqual(tile.target, resolvedPath(first))
    }

    func testIdentityTellsTypeAndPathApart() {
        let mail = DockTile.identity(of: rawTile("file-tile", "/Applications/Mail.app"))
        XCTAssertNotEqual(mail, DockTile.identity(of: rawTile("directory-tile", "/Applications/Mail.app")))
        XCTAssertNotEqual(mail, DockTile.identity(of: rawTile("file-tile", "/Applications/Notes.app")))
    }

    // MARK: add

    func testAddPutsTheTileInItsSectionAndSelectsIt() throws {
        let model = makeModel()
        let folder = try makeDirectory("Projects")
        model.select(model.apps[0].id)
        model.add([folder])
        // No selected tile among the folders: at the end of that section.
        XCTAssertEqual(labels(model.others), ["Downloads", "Projects"])
        XCTAssertEqual(labels(model.apps), ["Safari", "Mail", "Notes"])
        XCTAssertEqual(labels(model.selectedTiles), ["Projects"])
        XCTAssertTrue(model.dirty)
    }

    func testAddGoesAfterTheLastSelectedTileOfItsSection() throws {
        store.others = [Raw.folder("A"), Raw.folder("B"), Raw.folder("C")]
        let model = makeModel()
        let new = try makeDirectory("New")
        model.select(model.others[0].id)
        model.add([new])
        XCTAssertEqual(labels(model.others), ["A", "New", "B", "C"])
    }

    func testAddInSectionAtIndex() throws {
        store.others = [Raw.folder("A"), Raw.folder("B")]
        let model = makeModel()
        let first = try makeDirectory("One"), second = try makeDirectory("Two")
        model.add([first, second], in: .others, at: 1)
        XCTAssertEqual(labels(model.others), ["A", "One", "Two", "B"])
        XCTAssertEqual(labels(model.selectedTiles), ["One", "Two"])
    }

    func testAddIndexIsClamped() throws {
        let model = makeModel()
        let one = try makeDirectory("One"), two = try makeDirectory("Two")
        model.add([one], in: .others, at: 99)
        model.add([two], in: .others, at: -5)
        XCTAssertEqual(labels(model.others), ["Two", "Downloads", "One"])
    }

    func testAddFilesOfAnotherSectionGoToTheEndOfTheirOwn() throws {
        let model = makeModel()
        let app = try makeApp("Fake.app")
        let folder = try makeDirectory("Projects")
        model.add([app, folder], in: .others, at: 0)
        XCTAssertEqual(labels(model.others), ["Projects", "Downloads"])
        XCTAssertEqual(labels(model.apps), ["Safari", "Mail", "Notes", "Fake"])
    }

    func testAddIsOneUndoStep() throws {
        let model = makeModel()
        let one = try makeDirectory("One"), two = try makeFile("two.txt")
        model.add([one, two], in: .others, at: 0)
        XCTAssertEqual(labels(model.others), ["One", "two.txt", "Downloads"])
        model.undo()
        XCTAssertEqual(labels(model.others), ["Downloads"])
        XCTAssertFalse(model.canUndo)
        XCTAssertFalse(model.dirty)
    }

    func testAddingAFileAlreadyThereSelectsItInstead() throws {
        let model = makeModel()
        let folder = try makeDirectory("Projects")
        model.add([folder])
        model.select(model.apps[0].id)
        model.add([folder])
        XCTAssertEqual(labels(model.others), ["Downloads", "Projects"], "not added twice")
        XCTAssertEqual(labels(model.selectedTiles), ["Projects"])
        model.undo()
        XCTAssertEqual(labels(model.others), ["Downloads"], "the second add was not an edit")
        XCTAssertFalse(model.canUndo)
    }

    func testAddingTheSameFileTwiceInOneCall() throws {
        let model = makeModel()
        let folder = try makeDirectory("Projects")
        model.add([folder, folder])
        XCTAssertEqual(labels(model.others), ["Downloads", "Projects"])
    }

    func testAddRecognizesAFileWrittenAnotherWayInTheDock() throws {
        let folder = try makeDirectory("Projects")
        store.others = [rawTile("directory-tile", folder.path)]   // plain path, no slash
        let model = makeModel()
        model.add([folder])
        XCTAssertEqual(model.others.count, 1)
        XCTAssertEqual(model.selection, [model.others[0].id])
        XCTAssertFalse(model.canUndo)
    }

    // MARK: contains

    func testContains() throws {
        let model = makeModel()
        let folder = try makeDirectory("Projects")
        XCTAssertFalse(model.contains(folder))
        model.add([folder])
        XCTAssertTrue(model.contains(folder))
        XCTAssertTrue(model.contains(URL(fileURLWithPath: folder.path + "/")))
        model.undo()
        XCTAssertFalse(model.contains(folder))
    }

    func testContainsFindsAnExistingDockTile() {
        let model = makeModel()
        XCTAssertTrue(model.contains(URL(fileURLWithPath: "/Applications/Safari.app")))
        XCTAssertFalse(model.contains(URL(fileURLWithPath: "/Applications/Other.app")))
    }
}
