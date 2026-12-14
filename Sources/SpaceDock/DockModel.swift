import AppKit
import Foundation

enum TileKind {
    case item          // app, folder, file, URL
    case spacer        // full-size empty space
    case smallSpacer   // half-size empty space
    case flexSpacer    // empty space whose size the Dock decides

    /// The empty spaces, in the order the tray and the menus list them.
    static let spacers: [TileKind] = [.spacer, .smallSpacer, .flexSpacer]

    var tileType: String? {
        switch self {
        case .spacer: return "spacer-tile"
        case .smallSpacer: return "small-spacer-tile"
        case .flexSpacer: return "flex-spacer-tile"
        case .item: return nil
        }
    }

    /// The kind of tile the Dock stores under this `tile-type`; any other type is an item.
    init(tileType: String) {
        self = Self.spacers.first { $0.tileType == tileType } ?? .item
    }

    /// What the preview calls a tile that has no name of its own.
    var name: String {
        switch self {
        case .spacer: return String(localized: "Spacer")
        case .smallSpacer: return String(localized: "Small spacer")
        case .flexSpacer: return String(localized: "Flexible spacer")
        case .item: return String(localized: "Item")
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
    /// `target(of: raw)`, read once: resolving the path goes to the disk, which a tile on an unreachable
    /// volume could hold up, and the targets are compared at every edit.
    let target: String

    init(raw: [String: Any], id: UUID = UUID()) {
        self.id = id
        self.raw = raw
        target = Self.target(of: raw)
        kind = TileKind(tileType: raw["tile-type"] as? String ?? "")
        switch kind {
        case .spacer, .smallSpacer, .flexSpacer:
            label = kind.name
            icon = nil
        case .item:
            let data = raw["tile-data"] as? [String: Any] ?? [:]
            let path = DockTile.path(from: data)
            label = (data["file-label"] as? String)
                ?? (data["label"] as? String)
                ?? path.map { URL(fileURLWithPath: $0).deletingPathExtension().lastPathComponent }
                ?? TileKind.item.name
            icon = path.map { NSWorkspace.shared.icon(forFile: $0) }
        }
    }

    static func spacer(_ kind: TileKind) -> DockTile {
        DockTile(raw: ["tile-data": [String: Any](), "tile-type": kind.tileType ?? "spacer-tile"])
    }

    /// The same spacer as another kind of spacer; nil if this tile or `other` is not a spacer.
    func converted(to other: TileKind) -> DockTile? {
        guard kind != .item, let tileType = other.tileType else { return nil }
        var raw = raw
        raw["tile-type"] = tileType
        return DockTile(raw: raw, id: id)
    }

    /// Type and target of a tile, used to compare two states of the Dock.
    static func identity(of raw: [String: Any]) -> String {
        let type = raw["tile-type"] as? String ?? ""
        return "\(type)|\(target(of: raw))"
    }

    /// What a tile points to. A file comes down to its resolved path, because the Dock rewrites
    /// the paths it is given (plain path or `file://` URL, trailing slash, percent-encoding, symbolic link):
    /// written in one form and read back in another, it must still be the same tile.
    static func target(of raw: [String: Any]) -> String {
        let data = raw["tile-data"] as? [String: Any] ?? [:]
        if let path = path(from: data) {
            return URL(fileURLWithPath: path).resolvingSymlinksInPath().path
        }
        return (data["url"] as? [String: Any])?["_CFURLString"] as? String ?? ""
    }

    /// What a tile for this file would point to, in the form of `target(of:)`.
    static func target(ofFile url: URL) -> String {
        URL(fileURLWithPath: url.path).resolvingSymlinksInPath().path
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
    @Published private(set) var selection: Set<UUID> = []
    @Published var dirty = false
    @Published var errorMessage: String?
    @Published var hasBackup = false
    /// True when the Dock was modified elsewhere since it was loaded: the user decides what to do.
    @Published var conflict = false
    @Published private(set) var canUndo = false
    @Published private(set) var canRedo = false
    /// Open and recent apps shown after the pinned ones, given what the editor would pin.
    @Published private(set) var transientApps: [TransientApp] = []
    @Published private(set) var edge = DockEdge.bottom

    /// Demo mode (`--demo`): a sample Dock replaces the real one, and nothing is ever written.
    let demo: Bool

    /// The backup history, most recent first.
    @Published private(set) var backups: [DockBackup] = []
    /// The Dock as it was before SpaceDock first wrote to it, if it ever did.
    @Published private(set) var originalBackup: DockBackup?
    /// The layouts saved by the user, sorted by name.
    @Published private(set) var layouts: [SavedLayout] = []

    /// The window's dialogs besides `conflict` and `errorMessage`, and the open panel. Held here rather than
    /// in the view so that the menu commands can see them: see `isAskingUser`.
    @Published var dialogs = Dialogs()

    /// True while a dialog, sheet or panel of the app is up. The menu commands that edit the Dock are then
    /// off and drop their keys: AppKit offers a key to the main menu before the text field or panel that has
    /// focus, and a disabled item still swallows its key. Derived from the very state that presents the
    /// dialogs, it can't be left on once they are gone.
    var isAskingUser: Bool {
        dialogs.isPresenting || conflict || errorMessage != nil
    }

    /// Date of the backups. Replaced in tests, to make several backups in the same second or far apart.
    var now: () -> Date = { Date() }
    /// How many backups the history keeps, read at each write: the user can change it while the app runs.
    /// Tests keep the default, so that they don't depend on the stored preferences.
    var historyLimit: () -> Int = { BackupRetention.defaultLimit }
    /// Replaced in tests, which must not fill the user's Trash.
    var moveToTrash: (URL) throws -> Void = { try FileManager.default.trashItem(at: $0, resultingItemURL: nil) }

    private let store: any DockStore
    private let archive: DockArchive
    /// Fingerprint of the Dock as it was last read or written.
    private var loadedFingerprint: [[String]] = []

    private let openApps: () -> [URL]
    private var openAppURLs: [URL] = []
    private var recentApps: [[String: Any]] = []
    private var appearance = DockAppearance()
    private var workspaceObservers: [NSObjectProtocol] = []

    /// What tells two editing states apart: the order of the tiles and the kind of the spacers.
    private struct Mark: Equatable {
        let id: UUID
        let kind: TileKind
    }
    private typealias Snapshot = (apps: [DockTile], others: [DockTile])

    /// State last loaded or applied, to know whether there are unapplied changes.
    private var loadedMarks: [[Mark]] = []
    private var undoStack: [Snapshot] = []
    private var redoStack: [Snapshot] = []

    /// `supportDirectory` holds the backups and the saved layouts. `openApps` lists the open apps;
    /// none by default, so that the tests do not depend on what is running.
    init(store: any DockStore, supportDirectory: URL, demo: Bool = false, openApps: @escaping () -> [URL] = { [] }) {
        self.store = store
        archive = DockArchive(directory: supportDirectory)
        self.demo = demo
        self.openApps = openApps
        archive.migrateLegacyBackup()
        reload()
        let center = NSWorkspace.shared.notificationCenter
        workspaceObservers = [NSWorkspace.didLaunchApplicationNotification, NSWorkspace.didTerminateApplicationNotification]
            .map { name in
                center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                    self?.refreshTransientApps()
                }
            }
    }

    deinit {
        workspaceObservers.forEach(NSWorkspace.shared.notificationCenter.removeObserver)
    }

    /// The real Dock, or in demo mode a sample one with its files in a temporary directory,
    /// away from the real backups.
    convenience init(demo: Bool = false) {
        if demo {
            let directory = FileManager.default.temporaryDirectory
                .appendingPathComponent("SpaceDock-demo-\(UUID().uuidString)", isDirectory: true)
            self.init(store: DemoDockStore(), supportDirectory: directory, demo: true)
        } else {
            let directory = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
                .appendingPathComponent("SpaceDock", isDirectory: true)
            self.init(store: SystemDockStore(), supportDirectory: directory, openApps: TransientApp.openAppURLs)
            historyLimit = { BackupRetention.limit(in: UserDefaultsStore()) }
        }
    }

    // MARK: - Reading / writing

    func reload() {
        appearance = store.appearance()
        edge = appearance.edge
        recentApps = store.recentApps()
        openAppURLs = openApps()
        let rawApps = store.tiles(in: .apps)
        let rawOthers = store.tiles(in: .others)
        apps = rawApps.map { DockTile(raw: $0) }
        others = rawOthers.map { DockTile(raw: $0) }
        loadedFingerprint = Self.fingerprint(apps: rawApps, others: rawOthers)
        loadedMarks = marks
        undoStack.removeAll()
        redoStack.removeAll()
        selection = []
        conflict = false
        didChange()
        refreshBackups()
        refreshLayouts()
    }

    /// Called when an app launches or quits: the open and recent apps are read again,
    /// leaving the edits and their history alone.
    func refreshTransientApps() {
        recentApps = store.recentApps()
        openAppURLs = openApps()
        updateTransientApps()
    }

    /// Computed against the apps the editor pins, so the preview shows the Dock as it will be once applied.
    /// Apps already listed keep their tile, and so their place in the preview's animations.
    private func updateTransientApps() {
        let entries = TransientApp.entries(
            pinned: apps + others, open: openAppURLs, recents: recentApps, appearance: appearance
        )
        guard entries != transientApps.map(\.entry) else { return }
        let known = Dictionary(transientApps.map { ($0.entry.url, $0.tile) }, uniquingKeysWith: { first, _ in first })
        transientApps = entries.map { TransientApp(entry: $0, tile: known[$0.url] ?? DockTile(fileURL: $0.url)) }
    }

    /// Order, type and target of the tiles. Whole dictionaries are not compared:
    /// the Dock may fill them in after it restarts, which would report false conflicts.
    private static func fingerprint(apps: [[String: Any]], others: [[String: Any]]) -> [[String]] {
        [apps, others].map { $0.map(DockTile.identity(of:)) }
    }

    /// True if the Dock was modified elsewhere since it was last loaded.
    func dockChangedSinceLoad() -> Bool {
        Self.fingerprint(apps: store.tiles(in: .apps), others: store.tiles(in: .others)) != loadedFingerprint
    }

    /// Writes the layout to the Dock preferences, then restarts the Dock.
    /// Without `force`, refuses to overwrite a Dock modified elsewhere since it was loaded.
    func apply(force: Bool = false) {
        guard !demo else {
            errorMessage = String(localized: "Demo mode: the Dock is not modified.")
            return
        }
        if !force, dockChangedSinceLoad() {
            conflict = true
            return
        }
        do {
            let backup = try saveBackup()
            let rawApps = apps.map(\.raw)
            let rawOthers = others.map(\.raw)
            try store.write(apps: rawApps, others: rawOthers)
            loadedFingerprint = Self.fingerprint(apps: rawApps, others: rawOthers)
            loadedMarks = marks
            didChange()
            archive.pruneBackups(keeping: backup, limit: historyLimit())
        } catch {
            errorMessage = error.localizedDescription
        }
        refreshBackups()
    }

    /// Puts the Dock back as it was in `backup`. The current state is backed up first,
    /// so that the restore itself can be undone from the history.
    func restore(_ backup: DockBackup) {
        guard !demo else { return }
        do {
            guard let saved = DockArchive.read(backup.url) else {
                throw NSError(spaceDock: 2, String(localized: "The backup can't be read."))
            }
            let backup = try saveBackup()
            try store.write(apps: saved.apps, others: saved.others)
            archive.pruneBackups(keeping: backup, limit: historyLimit())
            reload()
        } catch {
            errorMessage = error.localizedDescription
            refreshBackups()
        }
    }

    // MARK: - Layouts

    /// True if saving under `input` would replace a layout.
    func layoutExists(named input: String) -> Bool {
        guard let name = DockArchive.layoutName(from: input) else { return false }
        return FileManager.default.fileExists(atPath: archive.layoutURL(named: name).path)
    }

    /// Saves what the editor shows, unapplied changes included, replacing any layout of that name.
    func saveLayout(named input: String) {
        guard let name = DockArchive.layoutName(from: input) else {
            errorMessage = String(localized: "A layout needs a name.")
            return
        }
        do {
            try archive.saveLayout((apps.map(\.raw), others.map(\.raw)), named: name)
        } catch {
            errorMessage = error.localizedDescription
        }
        refreshLayouts()
    }

    /// Replaces the contents of the editor with a saved layout, as a single edit that can be undone.
    /// Like any edit, it reaches the Dock only once applied.
    func loadLayout(_ layout: SavedLayout) {
        guard let saved = DockArchive.read(layout.url) else {
            errorMessage = String(localized: "The layout “\(layout.name)” can't be read.")
            refreshLayouts()
            return
        }
        edit {
            apps = saved.apps.map { DockTile(raw: $0) }
            others = saved.others.map { DockTile(raw: $0) }
        }
    }

    /// Moves the layout to the Trash, from where it can still be recovered. In demo mode it is only a temporary
    /// file, which has no business in the user's Trash: it is just removed.
    func deleteLayout(_ layout: SavedLayout) {
        do {
            if demo {
                try FileManager.default.removeItem(at: layout.url)
            } else {
                try moveToTrash(layout.url)
            }
        } catch {
            errorMessage = error.localizedDescription
        }
        refreshLayouts()
    }

    // MARK: - Backup

    /// Saves the Dock as it is now, which is not what the editor shows if there are unapplied changes.
    private func saveBackup() throws -> URL {
        try archive.saveBackup((store.tiles(in: .apps), store.tiles(in: .others)), at: now())
    }

    private func refreshBackups() {
        backups = archive.backups()
        originalBackup = archive.original()
        hasBackup = !backups.isEmpty || originalBackup != nil
    }

    private func refreshLayouts() {
        layouts = archive.layouts()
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
        let remaining = selection.filter { section(of: $0) != nil }
        if remaining != selection {
            selection = remaining
        }
        if let selectionAnchor, section(of: selectionAnchor) == nil {
            self.selectionAnchor = nil
        }
        updateTransientApps()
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
        select(tile.id)
    }

    /// Inserts a spacer right before or right after an item.
    func insertSpacer(_ kind: TileKind, nextTo id: UUID, after: Bool) {
        guard let section = section(of: id),
              let index = tiles(in: section).firstIndex(where: { $0.id == id }) else { return }
        insertSpacer(kind, in: section, at: after ? index + 1 : index)
    }

    /// Adds a spacer after the last selected item, or at the end of the apps if nothing is selected.
    func addSpacer(_ kind: TileKind) {
        if let last = selectedTiles.last {
            insertSpacer(kind, nextTo: last.id, after: true)
        } else {
            insertSpacer(kind, in: .apps, at: apps.count)
        }
    }

    /// Turns a spacer into another kind of spacer, keeping its place and its identity.
    func convertSpacer(_ id: UUID, to kind: TileKind) {
        guard let section = section(of: id) else { return }
        edit {
            mutate(section) { tiles in
                guard let index = tiles.firstIndex(where: { $0.id == id }),
                      let converted = tiles[index].converted(to: kind) else { return }
                tiles[index] = converted
            }
        }
    }

    /// Moves tiles, in the given order, to `section` at position `index` counted without them.
    /// Only spacers can change section.
    func move(_ ids: [UUID], to section: DockSection, at index: Int) {
        let all = apps + others
        let moving = ids.compactMap { id in all.first { $0.id == id } }
        guard !moving.isEmpty, moving.count == ids.count,
              moving.allSatisfy({ $0.kind != .item || self.section(of: $0.id) == section }) else { return }
        let movingIDs = Set(ids)
        edit {
            apps.removeAll { movingIDs.contains($0.id) }
            others.removeAll { movingIDs.contains($0.id) }
            mutate(section) { $0.insert(contentsOf: moving, at: min(max(index, 0), $0.count)) }
        }
    }

    /// Removes tiles from both sections, as one edit.
    func remove(_ ids: Set<UUID>) {
        edit {
            apps.removeAll { ids.contains($0.id) }
            others.removeAll { ids.contains($0.id) }
        }
    }

    func removeSelection() {
        remove(selection)
    }

    /// Moves the selected tiles of each section by `offset` positions, as a block that keeps its order.
    /// A section stops as soon as one of its selected tiles reaches the edge.
    func moveSelection(by offset: Int) {
        let step = offset < 0 ? -1 : 1
        edit {
            for section in [DockSection.apps, .others] {
                mutate(section) { tiles in
                    for _ in 0..<abs(offset) {
                        guard Self.shift(&tiles, selected: selection, by: step) else { break }
                    }
                }
            }
        }
    }

    /// Moves every selected tile one position in the direction of `step` (-1 or 1).
    /// Returns false, without changing anything, if a selected tile is already at the edge.
    private static func shift(_ tiles: inout [DockTile], selected: Set<UUID>, by step: Int) -> Bool {
        let order = step < 0 ? Array(tiles.indices) : tiles.indices.reversed()
        guard let edge = order.first, !selected.contains(tiles[edge].id) else { return false }
        // Walking from the edge, each selected tile swaps with the unselected one in front of it:
        // a run of selected tiles moves as a whole, and the tile it passes ends up behind it.
        for index in order.dropFirst()
        where selected.contains(tiles[index].id) && !selected.contains(tiles[index + step].id) {
            tiles.swapAt(index, index + step)
        }
        return true
    }

    var hasSpacers: Bool {
        (apps + others).contains { $0.kind != .item }
    }

    /// Removes every spacer of both sections, whatever its kind, as one edit.
    func removeAllSpacers() {
        edit {
            apps.removeAll { $0.kind != .item }
            others.removeAll { $0.kind != .item }
        }
    }

    // MARK: - Adding files

    /// Adds files as one edit. The tiles that belong to `section` go at position `index`;
    /// the others (an app dropped among the folders, for instance) go at the end of their own section.
    func add(_ urls: [URL], in section: DockSection, at index: Int) {
        add(urls) { $0 == section ? index : nil }
    }

    /// Adds files as one edit, after the last selected tile of their section, or at the end of it.
    func add(_ urls: [URL]) {
        add(urls) { section in
            self.tiles(in: section).lastIndex { self.selection.contains($0.id) }.map { $0 + 1 }
        }
    }

    /// Pins an open or recent app at the end of the apps, as one edit.
    func keep(_ app: TransientApp) {
        add([app.entry.url], in: .apps, at: apps.count)
    }

    /// True if the file already has a tile, whatever form its path was written in.
    func contains(_ fileURL: URL) -> Bool {
        let target = DockTile.target(ofFile: fileURL)
        return (apps + others).contains { $0.kind == .item && $0.target == target }
    }

    /// Inserts a tile per file in the section it belongs to, at the position `index` gives
    /// (nil: the end), then selects the new tiles. A file already in the Dock is not added twice:
    /// its tile is selected instead.
    private func add(_ urls: [URL], at index: (DockSection) -> Int?) {
        var known = Dictionary(
            (apps + others).filter { $0.kind == .item }.map { ($0.target, $0.id) },
            uniquingKeysWith: { first, _ in first }
        )
        var added: [DockSection: [DockTile]] = [:]
        var selected: Set<UUID> = []
        for url in urls {
            let tile = DockTile(fileURL: url)
            if let existing = known[tile.target] {
                selected.insert(existing)
                continue
            }
            known[tile.target] = tile.id
            added[DockTile.section(for: url), default: []].append(tile)
            selected.insert(tile.id)
        }
        edit {
            for (section, tiles) in added {
                let position = index(section) ?? self.tiles(in: section).count
                mutate(section) { $0.insert(contentsOf: tiles, at: min(max(position, 0), $0.count)) }
            }
        }
        selection = selected
        selectionAnchor = nil
    }

    // MARK: - Selection

    enum SelectionChange {
        /// The tile alone (click).
        case replace
        /// The tile is added, or taken out if it was selected (⌘-click).
        case toggle
        /// Every tile from the last one clicked to this one, in display order, is added (⇧-click).
        case extend
    }

    /// Last tile clicked: where ⇧-click extends the selection from.
    private var selectionAnchor: UUID?

    /// Selected tiles in display order: apps, then others.
    var selectedTiles: [DockTile] {
        (apps + others).filter { selection.contains($0.id) }
    }

    func select(_ id: UUID, _ change: SelectionChange = .replace) {
        guard section(of: id) != nil else { return }
        switch change {
        case .replace:
            selection = [id]
        case .toggle:
            if selection.contains(id) {
                selection.remove(id)
            } else {
                selection.insert(id)
            }
        case .extend:
            let order = (apps + others).map(\.id)
            if let selectionAnchor, let from = order.firstIndex(of: selectionAnchor), let to = order.firstIndex(of: id) {
                selection.formUnion(order[min(from, to)...max(from, to)])
            } else {
                selection = [id]
            }
        }
        selectionAnchor = id
    }

    func deselectAll() {
        selection = []
        selectionAnchor = nil
    }
}
