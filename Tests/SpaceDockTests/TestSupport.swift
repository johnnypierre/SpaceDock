import Foundation
import XCTest
@testable import SpaceDock

/// A Dock held in memory: the tests never read or write the real one.
final class FakeDockStore: DockStore {
    var apps: [[String: Any]]
    var others: [[String: Any]]
    var recents: [[String: Any]] = []
    var settings = DockAppearance()
    /// Thrown by `write`, which then changes nothing, like the real store.
    var failure: Error?
    private(set) var writeCount = 0
    /// Called at the start of each write, to look at the state just before it.
    var onWrite: (() -> Void)?

    init(apps: [[String: Any]], others: [[String: Any]]) {
        self.apps = apps
        self.others = others
    }

    func tiles(in section: DockSection) -> [[String: Any]] {
        section == .apps ? apps : others
    }

    func recentApps() -> [[String: Any]] {
        recents
    }

    func appearance() -> DockAppearance {
        settings
    }

    func write(apps: [[String: Any]], others: [[String: Any]]) throws {
        onWrite?()
        if let failure { throw failure }
        self.apps = apps
        self.others = others
        writeCount += 1
    }
}

/// Preferences held in memory: the tests never read or write the real ones.
final class MemoryPreferenceStore: PreferenceStore {
    var values: [String: Any] = [:]

    func value(forKey key: String) -> Any? {
        values[key]
    }

    func set(_ value: Any?, forKey key: String) {
        values[key] = value
    }
}

enum Raw {
    static func app(_ name: String) -> [String: Any] {
        [
            "tile-type": "file-tile",
            "tile-data": [
                "file-label": name,
                "file-data": ["_CFURLString": "file:///Applications/\(name).app/", "_CFURLStringType": 15],
            ],
        ]
    }

    static func folder(_ name: String) -> [String: Any] {
        [
            "tile-type": "directory-tile",
            "tile-data": [
                "file-label": name,
                "file-data": ["_CFURLString": "file:///Users/test/\(name)/", "_CFURLStringType": 15],
            ],
        ]
    }

    static func spacer(small: Bool = false) -> [String: Any] {
        ["tile-type": small ? "small-spacer-tile" : "spacer-tile", "tile-data": [String: Any]()]
    }

    /// As the Dock may write it: no `tile-data`, plus a key SpaceDock knows nothing about.
    static func flexSpacer() -> [String: Any] {
        ["tile-type": "flex-spacer-tile", "GUID": 4242]
    }
}

/// A model on a fake Dock, with its files in a temporary directory deleted after each test.
class ModelTestCase: XCTestCase {
    var directory: URL!
    var store: FakeDockStore!
    /// Date given to the next backup; each one is a minute after the previous one.
    var clock = Date(timeIntervalSince1970: 1_800_000_000)
    /// The apps the model sees open.
    var openApps: [URL] = []

    var archive: DockArchive { DockArchive(directory: directory) }

    override func setUpWithError() throws {
        directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("SpaceDockTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        store = FakeDockStore(
            apps: [Raw.app("Safari"), Raw.app("Mail"), Raw.app("Notes")],
            others: [Raw.folder("Downloads")]
        )
    }

    override func tearDownWithError() throws {
        try FileManager.default.removeItem(at: directory)
    }

    func makeModel() -> DockModel {
        let model = DockModel(store: store, supportDirectory: directory) { [unowned self] in openApps }
        model.now = { [unowned self] in
            clock += 60
            return clock
        }
        model.moveToTrash = { try FileManager.default.removeItem(at: $0) }
        return model
    }

    func labels(_ tiles: [DockTile]) -> [String] {
        tiles.map(\.label)
    }

    func storeLabels() -> [String] {
        (store.apps + store.others).map { DockTile(raw: $0).label }
    }

    func assertSame(_ a: [[String: Any]], _ b: [[String: Any]], file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertTrue((a as NSArray).isEqual(b), "\(a) is not \(b)", file: file, line: line)
    }
}
