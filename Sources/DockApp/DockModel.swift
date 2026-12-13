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

    /// Type et cible d'une tuile, pour comparer deux états du Dock.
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
    /// Vrai quand le Dock a été modifié ailleurs depuis le chargement : à l'utilisateur de trancher.
    @Published var conflict = false

    var dragged: UUID?

    /// Mode démo (`--demo`) : un Dock d'exemple remplace le vrai, et rien n'est jamais écrit.
    let demo: Bool

    private let domain = "com.apple.dock" as CFString
    /// Empreinte du Dock tel qu'il a été lu ou écrit en dernier.
    private var loadedFingerprint: [[String]] = []

    init(demo: Bool = false) {
        self.demo = demo
        reload()
    }

    // MARK: - Lecture / écriture

    func reload() {
        CFPreferencesAppSynchronize(domain)
        let rawApps = readRaw(.apps)
        let rawOthers = readRaw(.others)
        apps = rawApps.map(DockTile.init(raw:))
        others = rawOthers.map(DockTile.init(raw:))
        loadedFingerprint = Self.fingerprint(apps: rawApps, others: rawOthers)
        selection = nil
        dirty = false
        conflict = false
        hasBackup = !demo && FileManager.default.fileExists(atPath: backupURL(named: "backup-last").path)
    }

    private func readRaw(_ section: DockSection) -> [[String: Any]] {
        if demo { return Self.demoDock(section) }
        return CFPreferencesCopyAppValue(section.key as CFString, domain) as? [[String: Any]] ?? []
    }

    /// Dock d'exemple du mode démo : quelques applications livrées avec macOS.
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
        // Safari est un lien symbolique dans /Applications : sans résolution, son icône porte un badge d'alias.
        return paths.map { URL(fileURLWithPath: $0).resolvingSymlinksInPath().path }
            .filter { FileManager.default.fileExists(atPath: $0) }.map {
            [
                "tile-type": section == .apps ? "file-tile" : "directory-tile",
                "tile-data": ["file-data": ["_CFURLString": $0, "_CFURLStringType": 0]],
            ]
        }
    }

    /// Ordre, type et cible des tuiles. On ne compare pas les dictionnaires entiers :
    /// le Dock peut les compléter après son redémarrage, ce qui signalerait de faux conflits.
    private static func fingerprint(apps: [[String: Any]], others: [[String: Any]]) -> [[String]] {
        [apps, others].map { $0.map(DockTile.identity(of:)) }
    }

    /// Vrai si le Dock a été modifié ailleurs depuis le dernier chargement.
    func dockChangedSinceLoad() -> Bool {
        CFPreferencesAppSynchronize(domain)
        return Self.fingerprint(apps: readRaw(.apps), others: readRaw(.others)) != loadedFingerprint
    }

    private static func failure(_ code: Int, _ message: String) -> NSError {
        NSError(domain: "DockApp", code: code, userInfo: [NSLocalizedDescriptionKey: message])
    }

    private func setPreferences(apps: CFPropertyList?, others: CFPropertyList?) throws {
        CFPreferencesSetAppValue(DockSection.apps.key as CFString, apps, domain)
        CFPreferencesSetAppValue(DockSection.others.key as CFString, others, domain)
        guard CFPreferencesAppSynchronize(domain) else {
            throw Self.failure(1, "Impossible d'écrire les préférences du Dock.")
        }
    }

    private func restartDock() throws {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/killall")
        process.arguments = ["Dock"]
        do {
            try process.run()
        } catch {
            throw Self.failure(3, "Le Dock n'a pas pu être relancé : \(error.localizedDescription)")
        }
        process.waitUntilExit()
        guard process.terminationStatus == 0 else {
            throw Self.failure(3, "Le Dock n'a pas pu être relancé (killall : code \(process.terminationStatus)).")
        }
    }

    /// Écrit les préférences puis relance le Dock. En cas d'échec, les préférences sont remises
    /// dans leur état précédent pour rester d'accord avec le Dock encore en cours d'exécution.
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
                throw Self.failure(4, "\(cause.localizedDescription) Les préférences n'ont pas pu être remises dans leur état précédent : utilisez « Restaurer… ».")
            }
            throw Self.failure(5, "\(cause.localizedDescription) Rien n'a été modifié.")
        }
    }

    /// Écrit la configuration dans les préférences du Dock puis le relance.
    /// Sans `force`, refuse d'écraser un Dock modifié ailleurs depuis le chargement.
    func apply(force: Bool = false) {
        guard !demo else {
            errorMessage = "Mode démo : le Dock n'est pas modifié."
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
            dirty = false
            hasBackup = true
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    /// Remet le Dock dans l'état précédant la dernière application.
    /// L'état courant prend la place de la sauvegarde : restaurer une seconde fois y revient.
    func restoreLastBackup() {
        guard !demo else { return }
        do {
            let url = backupURL(named: "backup-last")
            let data = try Data(contentsOf: url)
            let plist = try PropertyListSerialization.propertyList(from: data, format: nil)
            guard let dict = plist as? [String: Any],
                  let apps = dict[DockSection.apps.key] as? [[String: Any]],
                  let others = dict[DockSection.others.key] as? [[String: Any]] else {
                throw Self.failure(2, "Sauvegarde illisible.")
            }
            try saveBackup()
            do {
                try write(apps: apps, others: others)
            } catch {
                // Restauration annulée : on remet la sauvegarde qu'on vient de remplacer.
                try? data.write(to: url, options: .atomic)
                throw error
            }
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
