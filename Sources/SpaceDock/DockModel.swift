import AppKit
import Foundation

enum TileKind {
    case item          // app, folder, file, URL
    case spacer        // full-size empty space
    case smallSpacer   // half-size empty space

    var tileType: String? {
        switch self {
        case .spacer: return "spacer-tile"
        case .smallSpacer: return "small-spacer-tile"
        case .item: return nil
        }
    }
}

struct DockTile: Identifiable {
    let id: UUID
    /// Original dictionary, written back unchanged to the Dock preferences.
    let raw: [String: Any]
    let kind: TileKind
    let label: String
    let icon: NSImage?

    init(raw: [String: Any], id: UUID = UUID()) {
        self.id = id
        self.raw = raw
        let type = raw["tile-type"] as? String ?? ""
        switch type {
        case "spacer-tile":
            kind = .spacer
            label = "Spacer"
            icon = nil
        case "small-spacer-tile":
            kind = .smallSpacer
            label = "Small spacer"
            icon = nil
        default:
            kind = .item
            let data = raw["tile-data"] as? [String: Any] ?? [:]
            let path = DockTile.path(from: data)
            label = (data["file-label"] as? String)
                ?? (data["label"] as? String)
                ?? path.map { URL(fileURLWithPath: $0).deletingPathExtension().lastPathComponent }
                ?? "Item"
            icon = path.map { NSWorkspace.shared.icon(forFile: $0) }
        }
    }

    static func spacer(_ kind: TileKind) -> DockTile {
        DockTile(raw: ["tile-data": [String: Any](), "tile-type": kind.tileType ?? "spacer-tile"])
    }

    /// The same spacer in the other size (spacer ↔ small spacer); nil for any other item.
    func resized() -> DockTile? {
        let other: TileKind
        switch kind {
        case .spacer: other = .smallSpacer
        case .smallSpacer: other = .spacer
        case .item: return nil
        }
        var raw = raw
        raw["tile-type"] = other.tileType
        return DockTile(raw: raw, id: id)
    }

    /// Type and target of a tile, used to compare two states of the Dock.
    static func identity(of raw: [String: Any]) -> String {
        let type = raw["tile-type"] as? String ?? ""
        let data = raw["tile-data"] as? [String: Any] ?? [:]
        let target = ["file-data", "url"].lazy
            .compactMap { (data[$0] as? [String: Any])?["_CFURLString"] as? String }
            .first ?? ""
        return "\(type)|\(target)"
    }

    private static func path(from tileData: [String: Any]) -> String? {
        guard let fileData = tileData["file-data"] as? [String: Any],
              let string = fileData["_CFURLString"] as? String, !string.isEmpty else { return nil }
        if string.hasPrefix("file://") {
            return URL(string: string)?.path
        }
        return string
    }
}

enum DockSection {
    case apps, others

    var key: String {
        switch self {
        case .apps: return "persistent-apps"
        case .others: return "persistent-others"
        }
    }
}

final class DockModel: ObservableObject {
    @Published var apps: [DockTile] = []
    @Published var others: [DockTile] = []
    @Published var selection: UUID?
    @Published var dirty = false
    @Published var errorMessage: String?
    @Published var hasBackup = false
    /// True when the Dock was modified elsewhere since it was loaded: the user decides what to do.
    @Published var conflict = false
    @Published private(set) var canUndo = false
    @Published private(set) var canRedo = false

    /// Demo mode (`--demo`): a sample Dock replaces the real one, and nothing is ever written.
    let demo: Bool

    private let domain = "com.apple.dock" as CFString
    /// Fingerprint of the Dock as it was last read or written.
    private var loadedFingerprint: [[String]] = []

    /// What tells two editing states apart: the order of the tiles and the size of the spacers.
    private struct Mark: Equatable {
        let id: UUID
        let kind: TileKind
    }
    private typealias Snapshot = (apps: [DockTile], others: [DockTile])

    /// State last loaded or applied, to know whether there are unapplied changes.
    private var loadedMarks: [[Mark]] = []
    private var undoStack: [Snapshot] = []
    private var redoStack: [Snapshot] = []

    init(demo: Bool = false) {
        self.demo = demo
        reload()
    }

    // MARK: - Reading / writing

    func reload() {
        CFPreferencesAppSynchronize(domain)
        let rawApps = readRaw(.apps)
        let rawOthers = readRaw(.others)
        apps = rawApps.map { DockTile(raw: $0) }
        others = rawOthers.map { DockTile(raw: $0) }
        loadedFingerprint = Self.fingerprint(apps: rawApps, others: rawOthers)
        loadedMarks = marks
        undoStack.removeAll()
        redoStack.removeAll()
        selection = nil
        conflict = false
        didChange()
        hasBackup = !demo && FileManager.default.fileExists(atPath: backupURL(named: "backup-last").path)
    }

    private func readRaw(_ section: DockSection) -> [[String: Any]] {
        if demo { return Self.demoDock(section) }
        return CFPreferencesCopyAppValue(section.key as CFString, domain) as? [[String: Any]] ?? []
    }

    /// Sample Dock of the demo mode: a few apps that ship with macOS.
    private static func demoDock(_ section: DockSection) -> [[String: Any]] {
        let paths: [String]
        switch section {
        case .apps:
            paths = ["/Applications/Safari.app"]
                + ["Messages", "Mail", "Maps", "Photos", "FaceTime", "Music", "System Settings"]
                    .map { "/System/Applications/\($0).app" }
        case .others:
            paths = ["/Applications"]
        }
        // Safari is a symbolic link in /Applications: unresolved, its icon carries an alias badge.
        return paths.map { URL(fileURLWithPath: $0).resolvingSymlinksInPath().path }
            .filter { FileManager.default.fileExists(atPath: $0) }.map {
            [
                "tile-type": section == .apps ? "file-tile" : "directory-tile",
                "tile-data": ["file-data": ["_CFURLString": $0, "_CFURLStringType": 0]],
            ]
        }
    }

    /// Order, type and target of the tiles. Whole dictionaries are not compared:
    /// the Dock may fill them in after it restarts, which would report false conflicts.
    private static func fingerprint(apps: [[String: Any]], others: [[String: Any]]) -> [[String]] {
        [apps, others].map { $0.map(DockTile.identity(of:)) }
    }

    /// True if the Dock was modified elsewhere since it was last loaded.
    func dockChangedSinceLoad() -> Bool {
        CFPreferencesAppSynchronize(domain)
        return Self.fingerprint(apps: readRaw(.apps), others: readRaw(.others)) != loadedFingerprint
    }

    private static func failure(_ code: Int, _ message: String) -> NSError {
        NSError(domain: "SpaceDock", code: code, userInfo: [NSLocalizedDescriptionKey: message])
    }

    private func setPreferences(apps: CFPropertyList?, others: CFPropertyList?) throws {
        CFPreferencesSetAppValue(DockSection.apps.key as CFString, apps, domain)
        CFPreferencesSetAppValue(DockSection.others.key as CFString, others, domain)
        guard CFPreferencesAppSynchronize(domain) else {
            throw Self.failure(1, "Couldn't write the Dock preferences.")
        }
    }

    private func restartDock() throws {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/killall")
        process.arguments = ["Dock"]
        do {
            try process.run()
        } catch {
            throw Self.failure(3, "Couldn't restart the Dock: \(error.localizedDescription)")
        }
        process.waitUntilExit()
        guard process.terminationStatus == 0 else {
            throw Self.failure(3, "Couldn't restart the Dock (killall exited with code \(process.terminationStatus)).")
        }
    }

    /// Writes the preferences, then restarts the Dock. On failure, the preferences are put back
    /// as they were, so they still match the Dock that is running.
    private func write(apps: [[String: Any]], others: [[String: Any]]) throws {
        let previousApps = CFPreferencesCopyAppValue(DockSection.apps.key as CFString, domain)
        let previousOthers = CFPreferencesCopyAppValue(DockSection.others.key as CFString, domain)
        do {
            try setPreferences(apps: apps as CFArray, others: others as CFArray)
            try restartDock()
        } catch let cause {
            do {
                try setPreferences(apps: previousApps, others: previousOthers)
            } catch {
                throw Self.failure(4, "\(cause.localizedDescription) The preferences couldn't be put back as they were: use Restore Last Backup.")
            }
            throw Self.failure(5, "\(cause.localizedDescription) Nothing was changed.")
        }
    }

    /// Writes the layout to the Dock preferences, then restarts the Dock.
    /// Without `force`, refuses to overwrite a Dock modified elsewhere since it was loaded.
    func apply(force: Bool = false) {
        guard !demo else {
            errorMessage = "Demo mode: the Dock is not modified."
            return
        }
        if !force, dockChangedSinceLoad() {
            conflict = true
            return
        }
        do {
            try saveBackup()
            let rawApps = apps.map(\.raw)
            let rawOthers = others.map(\.raw)
            try write(apps: rawApps, others: rawOthers)
            loadedFingerprint = Self.fingerprint(apps: rawApps, others: rawOthers)
            loadedMarks = marks
            didChange()
            hasBackup = true
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    /// Puts the Dock back as it was before the last apply.
    /// The current state takes the place of the backup: restoring a second time brings it back.
    func restoreLastBackup() {
        guard !demo else { return }
        do {
            let url = backupURL(named: "backup-last")
            let data = try Data(contentsOf: url)
            let plist = try PropertyListSerialization.propertyList(from: data, format: nil)
            guard let dict = plist as? [String: Any],
                  let apps = dict[DockSection.apps.key] as? [[String: Any]],
                  let others = dict[DockSection.others.key] as? [[String: Any]] else {
                throw Self.failure(2, "The backup can't be read.")
            }
            try saveBackup()
            do {
                try write(apps: apps, others: others)
            } catch {
                // Restore failed: put back the backup that was just replaced.
                try? data.write(to: url, options: .atomic)
                throw error
            }
            reload()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    // MARK: - Backup

    private var backupDirectory: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("SpaceDock", isDirectory: true)
    }

    private func backupURL(named name: String) -> URL {
        backupDirectory.appendingPathComponent("\(name).plist")
    }

    private func saveBackup() throws {
        CFPreferencesAppSynchronize(domain)
        let current: [String: Any] = [
            DockSection.apps.key: readRaw(.apps),
            DockSection.others.key: readRaw(.others),
        ]
        let data = try PropertyListSerialization.data(fromPropertyList: current, format: .xml, options: 0)
        try FileManager.default.createDirectory(at: backupDirectory, withIntermediateDirectories: true)
        try data.write(to: backupURL(named: "backup-last"), options: .atomic)
        // The very first backup is kept aside and never overwritten.
        let original = backupURL(named: "backup-original")
        if !FileManager.default.fileExists(atPath: original.path) {
            try data.write(to: original, options: .atomic)
        }
    }

    // MARK: - Editing

    func section(of id: UUID) -> DockSection? {
        if apps.contains(where: { $0.id == id }) { return .apps }
        if others.contains(where: { $0.id == id }) { return .others }
        return nil
    }

    func tiles(in section: DockSection) -> [DockTile] {
        switch section {
        case .apps: return apps
        case .others: return others
        }
    }

    private func mutate(_ section: DockSection, _ body: (inout [DockTile]) -> Void) {
        switch section {
        case .apps: body(&apps)
        case .others: body(&others)
        }
    }

    private var marks: [[Mark]] {
        [apps, others].map { $0.map { Mark(id: $0.id, kind: $0.kind) } }
    }

    /// Performs an edit and records it for Undo. Does nothing if the edit changes nothing.
    private func edit(_ body: () -> Void) {
        let before: Snapshot = (apps, others)
        let marksBefore = marks
        body()
        guard marks != marksBefore else { return }
        undoStack.append(before)
        redoStack.removeAll()
        didChange()
    }

    private func didChange() {
        dirty = marks != loadedMarks
        canUndo = !undoStack.isEmpty
        canRedo = !redoStack.isEmpty
        if let selection, section(of: selection) == nil {
            self.selection = nil
        }
    }

    func undo() {
        guard let previous = undoStack.popLast() else { return }
        redoStack.append((apps, others))
        apps = previous.apps
        others = previous.others
        didChange()
    }

    func redo() {
        guard let next = redoStack.popLast() else { return }
        undoStack.append((apps, others))
        apps = next.apps
        others = next.others
        didChange()
    }

    /// Inserts a spacer in `section`, at position `index`.
    func insertSpacer(_ kind: TileKind, in section: DockSection, at index: Int) {
        let tile = DockTile.spacer(kind)
        edit {
            mutate(section) { $0.insert(tile, at: min(max(index, 0), $0.count)) }
        }
        selection = tile.id
    }

    /// Inserts a spacer right before or right after an item.
    func insertSpacer(_ kind: TileKind, nextTo id: UUID, after: Bool) {
        guard let section = section(of: id),
              let index = tiles(in: section).firstIndex(where: { $0.id == id }) else { return }
        insertSpacer(kind, in: section, at: after ? index + 1 : index)
    }

    /// Adds a spacer after the selected item, or at the end of the apps if nothing is selected.
    func addSpacer(_ kind: TileKind) {
        if let selection, section(of: selection) != nil {
            insertSpacer(kind, nextTo: selection, after: true)
        } else {
            insertSpacer(kind, in: .apps, at: apps.count)
        }
    }

    /// Turns a spacer into a small spacer, or the other way round.
    func toggleSpacerSize(_ id: UUID) {
        guard let section = section(of: id) else { return }
        edit {
            mutate(section) { tiles in
                guard let index = tiles.firstIndex(where: { $0.id == id }),
                      let resized = tiles[index].resized() else { return }
                tiles[index] = resized
            }
        }
    }

    /// Moves an item to `section`, at position `index` counted without the item itself.
    /// Only spacers can change section.
    func move(_ id: UUID, to section: DockSection, at index: Int) {
        guard let from = self.section(of: id),
              let tile = tiles(in: from).first(where: { $0.id == id }),
              from == section || tile.kind != .item else { return }
        edit {
            mutate(from) { $0.removeAll { $0.id == id } }
            mutate(section) { $0.insert(tile, at: min(max(index, 0), $0.count)) }
        }
    }

    func remove(_ id: UUID) {
        guard let section = section(of: id) else { return }
        edit {
            mutate(section) { $0.removeAll { $0.id == id } }
        }
    }

    func removeSelection() {
        if let selection { remove(selection) }
    }

    func moveSelection(by offset: Int) {
        guard let selection, let section = section(of: selection),
              let from = tiles(in: section).firstIndex(where: { $0.id == selection }) else { return }
        let to = from + offset
        guard tiles(in: section).indices.contains(to) else { return }
        move(selection, to: section, at: to)
    }
}
