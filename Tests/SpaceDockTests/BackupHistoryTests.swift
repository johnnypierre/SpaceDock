import XCTest
@testable import SpaceDock

final class BackupHistoryTests: ModelTestCase {
    private func applySpacer(_ model: DockModel) {
        model.insertSpacer(.spacer, in: .apps, at: 0)
        model.apply()
        XCTAssertNil(model.errorMessage)
    }

    private func spacerCount(_ backup: DockBackup) -> Int? {
        DockArchive.read(backup.url)?.apps.filter { DockTile(raw: $0).kind == .spacer }.count
    }

    func testNoBackupAtFirst() {
        let model = makeModel()
        XCTAssertTrue(model.backups.isEmpty)
        XCTAssertNil(model.originalBackup)
        XCTAssertFalse(model.hasBackup)
    }

    func testKeepsTheTenMostRecent() throws {
        let model = makeModel()
        for _ in 0..<12 {
            applySpacer(model)
        }
        XCTAssertEqual(model.backups.count, BackupRetention.defaultLimit)
        let files = try FileManager.default.contentsOfDirectory(atPath: archive.backupsDirectory.path)
        XCTAssertEqual(files.count, 10)
        // Most recent first: the newest holds the state before the 12th apply, with 11 spacers.
        XCTAssertEqual(model.backups.map(spacerCount), (2...11).reversed().map { Optional($0) })
        XCTAssertEqual(model.backups.map(\.date), model.backups.map(\.date).sorted(by: >))
    }

    func testPruningKeepsTheBackupJustWrittenWhenTheClockWentBack() throws {
        let model = makeModel()
        for _ in 0..<10 {
            applySpacer(model)
        }
        clock -= 24 * 60 * 60
        applySpacer(model)

        XCTAssertEqual(model.backups.count, BackupRetention.defaultLimit)
        // Dated before the others, it sorts last, and is still there.
        let written = try XCTUnwrap(model.backups.last)
        XCTAssertEqual(written.date, clock)
        XCTAssertEqual(spacerCount(written), 10, "the state the 11th apply replaced")
        // The oldest of the others made room for it.
        XCTAssertEqual(model.backups.dropLast().map(spacerCount), (1...9).reversed().map { Optional($0) })
    }

    // MARK: - Retention

    func testKeepsAsManyBackupsAsTheLimit() {
        let model = makeModel()
        model.historyLimit = { 5 }
        for _ in 0..<8 {
            applySpacer(model)
        }
        XCTAssertEqual(model.backups.count, 5)
        XCTAssertEqual(model.backups.map(spacerCount), (3...7).reversed().map { Optional($0) })
    }

    func testLoweringTheLimitAppliesAtTheNextWrite() {
        let model = makeModel()
        for _ in 0..<10 {
            applySpacer(model)
        }
        model.historyLimit = { 5 }
        XCTAssertEqual(model.backups.count, 10, "nothing is deleted until a backup is made")
        applySpacer(model)
        XCTAssertEqual(model.backups.count, 5)
        XCTAssertEqual(model.backups.map(spacerCount), (6...10).reversed().map { Optional($0) })
    }

    func testRaisingTheLimitKeepsMore() {
        let model = makeModel()
        model.historyLimit = { 5 }
        for _ in 0..<7 {
            applySpacer(model)
        }
        model.historyLimit = { 8 }
        for _ in 0..<5 {
            applySpacer(model)
        }
        XCTAssertEqual(model.backups.count, 8)
    }

    func testRestoreAlsoFollowsTheLimit() throws {
        let model = makeModel()
        model.historyLimit = { 5 }
        for _ in 0..<5 {
            applySpacer(model)
        }
        model.restore(try XCTUnwrap(model.backups.last))
        XCTAssertNil(model.errorMessage)
        XCTAssertEqual(model.backups.count, 5)
    }

    func testPruningKeepsTheBackupJustWrittenAtTheSmallestLimit() throws {
        let model = makeModel()
        model.historyLimit = { BackupRetention.range.lowerBound }
        for _ in 0..<5 {
            applySpacer(model)
        }
        clock -= 24 * 60 * 60
        applySpacer(model)

        let written = try XCTUnwrap(model.backups.last)
        XCTAssertEqual(written.date, clock, "dated before the others, it sorts last, and is still there")
        XCTAssertEqual(spacerCount(written), 5)
        XCTAssertEqual(model.backups.count, 5)
    }

    func testPruningNeverDeletesTheBackupJustWrittenWhateverTheLimit() throws {
        for limit in [1, 0, -3] {
            let directory = directory.appendingPathComponent("limit\(limit)", isDirectory: true)
            let archive = DockArchive(directory: directory)
            let sections = (store.apps, store.others)
            let recent = try archive.saveBackup(sections, at: clock)
            _ = try archive.saveBackup(sections, at: clock + 60)
            let written = try archive.saveBackup(sections, at: clock - 3600)

            archive.pruneBackups(keeping: written, limit: limit)

            XCTAssertEqual(archive.backups().map(\.url.lastPathComponent), [written.lastPathComponent], "limit \(limit)")
            XCTAssertFalse(FileManager.default.fileExists(atPath: recent.path))
        }
    }

    func testPruningLeavesTheOriginalAlone() throws {
        let model = makeModel()
        model.historyLimit = { 5 }
        for _ in 0..<8 {
            applySpacer(model)
        }
        XCTAssertNotNil(model.originalBackup)
        XCTAssertTrue(FileManager.default.fileExists(atPath: archive.originalURL.path))
    }

    func testOriginalIsNeverOverwrittenNorPruned() throws {
        let model = makeModel()
        let first = store.apps
        for _ in 0..<12 {
            applySpacer(model)
        }
        let original = try XCTUnwrap(model.originalBackup)
        XCTAssertTrue(original.isOriginal)
        XCTAssertEqual(original.url, directory.appendingPathComponent("backup-original.plist"))
        assertSame(try XCTUnwrap(DockArchive.read(original.url)).apps, first)
        XCTAssertFalse(model.backups.contains(original))
    }

    func testTwoBackupsInTheSameSecond() throws {
        let model = makeModel()
        let instant = Date(timeIntervalSince1970: 1_800_000_000.25)
        model.now = { instant }
        applySpacer(model)
        applySpacer(model)
        applySpacer(model)

        XCTAssertEqual(model.backups.map { $0.url.lastPathComponent }, [
            "2027-01-15T08-00-00Z-3.plist", "2027-01-15T08-00-00Z-2.plist", "2027-01-15T08-00-00Z.plist",
        ])
        XCTAssertEqual(model.backups.map(spacerCount), [2, 1, 0])
    }

    func testFailedWriteDoesNotPrune() {
        let model = makeModel()
        for _ in 0..<10 {
            applySpacer(model)
        }
        let kept = model.backups
        store.failure = NSError(spaceDock: 5, "Nothing was changed.")
        model.insertSpacer(.spacer, in: .apps, at: 0)
        model.apply()

        XCTAssertNotNil(model.errorMessage)
        XCTAssertEqual(model.backups.count, 11, "The backup made before the failed write is kept")
        XCTAssertEqual(Array(model.backups.dropFirst()), kept)
    }

    func testForeignFilesAreIgnored() throws {
        try FileManager.default.createDirectory(at: archive.backupsDirectory, withIntermediateDirectories: true)
        let foreign = archive.backupsDirectory.appendingPathComponent("my copy.plist")
        try DockArchive.data((store.apps, store.others)).write(to: foreign)
        let model = makeModel()
        for _ in 0..<11 {
            applySpacer(model)
        }
        XCTAssertEqual(model.backups.count, 10)
        XCTAssertFalse(model.backups.contains { $0.url.lastPathComponent == "my copy.plist" })
        XCTAssertTrue(FileManager.default.fileExists(atPath: foreign.path))
    }

    func testLegacyBackupJoinsTheHistory() throws {
        let legacy = directory.appendingPathComponent("backup-last.plist")
        try DockArchive.data((store.apps, store.others)).write(to: legacy)
        let date = Date(timeIntervalSince1970: 1_767_323_045) // 2026-01-02 03:04:05 UTC
        try FileManager.default.setAttributes([.modificationDate: date], ofItemAtPath: legacy.path)

        let model = makeModel()

        XCTAssertFalse(FileManager.default.fileExists(atPath: legacy.path))
        XCTAssertEqual(model.backups.map { $0.url.lastPathComponent }, ["2026-01-02T03-04-05Z.plist"])
        XCTAssertEqual(model.backups.first?.date, date)
        XCTAssertTrue(model.hasBackup)
        XCTAssertNil(model.errorMessage)

        // Only once: a second launch finds nothing to move.
        let again = makeModel()
        XCTAssertEqual(again.backups.count, 1)
    }

    func testFailedMigrationIsHarmless() throws {
        let legacy = directory.appendingPathComponent("backup-last.plist")
        try DockArchive.data((store.apps, store.others)).write(to: legacy)
        // A file where the Backups folder should be: the folder can't be created.
        try Data().write(to: archive.backupsDirectory)

        let model = makeModel()

        XCTAssertNil(model.errorMessage)
        XCTAssertTrue(FileManager.default.fileExists(atPath: legacy.path))
        XCTAssertTrue(model.backups.isEmpty)
        XCTAssertEqual(labels(model.apps), ["Safari", "Mail", "Notes"])
    }
}
