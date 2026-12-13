import AppKit
import Foundation

enum TileKind {
    case item          // application, dossier, fichier, URL
    case spacer        // espace vide
    case smallSpacer   // demi-espace vide

    var tileType: String? {
        switch self {
        case .spacer: return "spacer-tile"
        case .smallSpacer: return "small-spacer-tile"
        case .item: return nil
        }
    }
}

struct DockTile: Identifiable {
    let id = UUID()
    /// Dictionnaire d'origine, réécrit tel quel dans les préférences du Dock.
    let raw: [String: Any]
    let kind: TileKind
    let label: String
    let icon: NSImage?

    init(raw: [String: Any]) {
        self.raw = raw
        let type = raw["tile-type"] as? String ?? ""
        switch type {
        case "spacer-tile":
            kind = .spacer
            label = "Espace vide"
            icon = nil
        case "small-spacer-tile":
            kind = .smallSpacer
            label = "Demi-espace vide"
            icon = nil
        default:
            kind = .item
            let data = raw["tile-data"] as? [String: Any] ?? [:]
            let path = DockTile.path(from: data)
            label = (data["file-label"] as? String)
                ?? (data["label"] as? String)
                ?? path.map { URL(fileURLWithPath: $0).deletingPathExtension().lastPathComponent }
                ?? "Élément"
            icon = path.map { NSWorkspace.shared.icon(forFile: $0) }
        }
    }

    static func spacer(_ kind: TileKind) -> DockTile {
        DockTile(raw: ["tile-data": [String: Any](), "tile-type": kind.tileType ?? "spacer-tile"])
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

    var dragged: UUID?

    private let domain = "com.apple.dock" as CFString

    init() {
        reload()
    }

    // MARK: - Lecture / écriture

    func reload() {
        CFPreferencesAppSynchronize(domain)
        apps = read(.apps)
        others = read(.others)
        selection = nil
        dirty = false
        hasBackup = FileManager.default.fileExists(atPath: backupURL(named: "backup-last").path)
    }

    private func readRaw(_ section: DockSection) -> [[String: Any]] {
        CFPreferencesCopyAppValue(section.key as CFString, domain) as? [[String: Any]] ?? []
    }

    private func read(_ section: DockSection) -> [DockTile] {
        readRaw(section).map(DockTile.init(raw:))
    }

    private func write(apps: [[String: Any]], others: [[String: Any]]) throws {
        CFPreferencesSetAppValue(DockSection.apps.key as CFString, apps as CFArray, domain)
        CFPreferencesSetAppValue(DockSection.others.key as CFString, others as CFArray, domain)
        guard CFPreferencesAppSynchronize(domain) else {
            throw NSError(domain: "DockApp", code: 1, userInfo: [
                NSLocalizedDescriptionKey: "Impossible d'écrire les préférences du Dock."
            ])
        }
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/killall")
        process.arguments = ["Dock"]
        try process.run()
        process.waitUntilExit()
    }

    /// Écrit la configuration dans les préférences du Dock puis le relance.
    func apply() {
        do {
            try saveBackup()
            try write(apps: apps.map(\.raw), others: others.map(\.raw))
            dirty = false
            hasBackup = true
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    /// Remet le Dock dans l'état précédant la dernière application.
    func restoreLastBackup() {
        do {
            let data = try Data(contentsOf: backupURL(named: "backup-last"))
            let plist = try PropertyListSerialization.propertyList(from: data, format: nil)
            guard let dict = plist as? [String: Any],
                  let apps = dict[DockSection.apps.key] as? [[String: Any]],
                  let others = dict[DockSection.others.key] as? [[String: Any]] else {
                throw NSError(domain: "DockApp", code: 2, userInfo: [
                    NSLocalizedDescriptionKey: "Sauvegarde illisible."
                ])
            }
            try write(apps: apps, others: others)
            reload()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    // MARK: - Sauvegarde

    private var backupDirectory: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("DockApp", isDirectory: true)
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
        // La toute première sauvegarde est conservée à part, jamais écrasée.
        let original = backupURL(named: "backup-original")
        if !FileManager.default.fileExists(atPath: original.path) {
            try data.write(to: original, options: .atomic)
        }
    }

    // MARK: - Édition

    private func section(of id: UUID) -> DockSection? {
        if apps.contains(where: { $0.id == id }) { return .apps }
        if others.contains(where: { $0.id == id }) { return .others }
        return nil
    }

    private func mutate(_ section: DockSection, _ body: (inout [DockTile]) -> Void) {
        switch section {
        case .apps: body(&apps)
        case .others: body(&others)
        }
    }

    /// Ajoute un espace après l'élément sélectionné, sinon à la fin des applications.
    func addSpacer(_ kind: TileKind) {
        let tile = DockTile.spacer(kind)
        if let selection, let section = section(of: selection) {
            mutate(section) { tiles in
                let index = tiles.firstIndex(where: { $0.id == selection }) ?? tiles.count - 1
                tiles.insert(tile, at: index + 1)
            }
        } else {
            apps.append(tile)
        }
        selection = tile.id
        dirty = true
    }

    func removeSelection() {
        guard let selection, let section = section(of: selection) else { return }
        mutate(section) { $0.removeAll { $0.id == selection } }
        self.selection = nil
        dirty = true
    }

    func moveSelection(by offset: Int) {
        guard let selection, let section = section(of: selection) else { return }
        mutate(section) { tiles in
            guard let from = tiles.firstIndex(where: { $0.id == selection }) else { return }
            let to = from + offset
            guard tiles.indices.contains(to) else { return }
            tiles.swapAt(from, to)
            dirty = true
        }
    }

    /// Glisser-déposer : déplace `dragged` à la position de `target` (même section uniquement).
    func move(_ dragged: UUID, onto target: UUID) {
        guard dragged != target,
              let section = section(of: dragged), section == self.section(of: target) else { return }
        mutate(section) { tiles in
            guard let from = tiles.firstIndex(where: { $0.id == dragged }),
                  let to = tiles.firstIndex(where: { $0.id == target }) else { return }
            let tile = tiles.remove(at: from)
            tiles.insert(tile, at: to)
            dirty = true
        }
    }
}
