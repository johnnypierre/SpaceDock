import Foundation

/// A saved state of the Dock, from the history or the original one.
struct DockBackup: Identifiable, Hashable {
    let url: URL
    let date: Date
    /// The Dock as it was before SpaceDock first wrote to it.
    let isOriginal: Bool

    var id: URL { url }
}

/// A layout saved under a name by the user.
struct SavedLayout: Identifiable, Hashable {
    let name: String
    let url: URL

    var id: URL { url }
}

/// The files SpaceDock keeps in its support directory. Each holds both sections of the Dock,
/// in the format `defaults import com.apple.dock <file>` expects:
/// - `Backups/`: the state before each write, the most recent ones only (see `BackupRetention`);
/// - `backup-original.plist`: the state before the very first write, never overwritten;
/// - `Layouts/<name>.plist`: the layouts saved by the user.
struct DockArchive {
    typealias Sections = (apps: [[String: Any]], others: [[String: Any]])

    let directory: URL

    var backupsDirectory: URL { directory.appendingPathComponent("Backups", isDirectory: true) }
    var layoutsDirectory: URL { directory.appendingPathComponent("Layouts", isDirectory: true) }
    var originalURL: URL { directory.appendingPathComponent("backup-original.plist") }
    /// The single backup of versions up to 1.1, overwritten at each write.
    var legacyURL: URL { directory.appendingPathComponent("backup-last.plist") }

    // MARK: - Files

    static func data(_ sections: Sections) throws -> Data {
        let plist: [String: Any] = [
            DockSection.apps.key: sections.apps,
            DockSection.others.key: sections.others,
        ]
        return try PropertyListSerialization.data(fromPropertyList: plist, format: .xml, options: 0)
    }

    /// The two sections stored in a file; nil if it can't be read.
    static func read(_ url: URL) -> Sections? {
        guard let data = try? Data(contentsOf: url),
              let plist = try? PropertyListSerialization.propertyList(from: data, format: nil),
              let dict = plist as? [String: Any],
              let apps = dict[DockSection.apps.key] as? [[String: Any]],
              let others = dict[DockSection.others.key] as? [[String: Any]] else { return nil }
        return (apps, others)
    }

    // MARK: - Backups

    /// UTC, so that the names sort in time order whatever the time zone or daylight saving time.
    private static let stampFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(identifier: "UTC")
        formatter.dateFormat = "yyyy-MM-dd'T'HH-mm-ss'Z'"
        return formatter
    }()
    private static let stampLength = 20

    /// Saves `sections` in the history, and as the original if there is none yet. Returns the backup's file.
    /// Pruning is left to the caller, once the write that follows has succeeded.
    func saveBackup(_ sections: Sections, at date: Date) throws -> URL {
        let data = try Self.data(sections)
        try FileManager.default.createDirectory(at: backupsDirectory, withIntermediateDirectories: true)
        if !FileManager.default.fileExists(atPath: originalURL.path) {
            try data.write(to: originalURL, options: .atomic)
        }
        let url = newBackupURL(at: date)
        try data.write(to: url, options: .withoutOverwriting)
        return url
    }

    /// A free name for a backup made at `date`. A second backup in the same second gets a `-2` suffix, and so on.
    private func newBackupURL(at date: Date) -> URL {
        let stamp = Self.stampFormatter.string(from: date)
        var name = stamp
        var sequence = 1
        while FileManager.default.fileExists(atPath: backupsDirectory.appendingPathComponent("\(name).plist").path) {
            sequence += 1
            name = "\(stamp)-\(sequence)"
        }
        return backupsDirectory.appendingPathComponent("\(name).plist")
    }

    /// The history, most recent first. Files not named by SpaceDock are left out.
    func backups() -> [DockBackup] {
        let urls = (try? FileManager.default.contentsOfDirectory(at: backupsDirectory, includingPropertiesForKeys: nil)) ?? []
        return urls.compactMap { url -> (backup: DockBackup, sequence: Int)? in
            guard url.pathExtension == "plist" else { return nil }
            let name = url.deletingPathExtension().lastPathComponent
            guard let date = Self.stampFormatter.date(from: String(name.prefix(Self.stampLength))) else { return nil }
            let suffix = name.dropFirst(Self.stampLength)
            let sequence = suffix.isEmpty ? 1 : suffix.first == "-" ? Int(suffix.dropFirst()) : nil
            guard let sequence else { return nil }
            return (DockBackup(url: url, date: date, isOriginal: false), sequence)
        }
        .sorted { ($0.backup.date, $0.sequence) > ($1.backup.date, $1.sequence) }
        .map(\.backup)
    }

    func original() -> DockBackup? {
        guard let values = try? originalURL.resourceValues(forKeys: [.contentModificationDateKey]),
              let date = values.contentModificationDate else { return nil }
        return DockBackup(url: originalURL, date: date, isOriginal: true)
    }

    /// Deletes the backups beyond the `limit` most recent ones, but never `written`: the backup of the write just made
    /// holds the only copy of the state it replaced, even when it sorts last because the clock went back.
    /// It counts toward `limit`, which is never taken below 1. The original is not part of the history.
    func pruneBackups(keeping written: URL, limit: Int) {
        // Compared by name: both are in the backups directory, but the listing may spell its path another way.
        let others = backups().filter { $0.url.lastPathComponent != written.lastPathComponent }
        for backup in others.dropFirst(max(limit, 1) - 1) {
            try? FileManager.default.removeItem(at: backup.url)
        }
    }

    /// Moves the backup of versions up to 1.1 into the history, dated from its last change.
    /// If that fails, the file stays where it is and nothing else happens.
    func migrateLegacyBackup() {
        guard let values = try? legacyURL.resourceValues(forKeys: [.contentModificationDateKey]),
              let date = values.contentModificationDate,
              (try? FileManager.default.createDirectory(at: backupsDirectory, withIntermediateDirectories: true)) != nil
        else { return }
        try? FileManager.default.moveItem(at: legacyURL, to: newBackupURL(at: date))
    }

    // MARK: - Layouts

    /// A name usable as a file name: without `/` or `:`, trimmed, and not starting with a dot,
    /// which would hide the file. Nil if nothing is left.
    static func layoutName(from input: String) -> String? {
        let name = input
            .replacingOccurrences(of: "/", with: "-")
            .replacingOccurrences(of: ":", with: "-")
            .drop { $0 == "." || $0.isWhitespace }
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return name.isEmpty ? nil : name
    }

    func layoutURL(named name: String) -> URL {
        layoutsDirectory.appendingPathComponent("\(name).plist")
    }

    func saveLayout(_ sections: Sections, named name: String) throws {
        try FileManager.default.createDirectory(at: layoutsDirectory, withIntermediateDirectories: true)
        try Self.data(sections).write(to: layoutURL(named: name), options: .atomic)
    }

    /// The saved layouts, sorted by name as the Finder does.
    func layouts() -> [SavedLayout] {
        let urls = (try? FileManager.default.contentsOfDirectory(at: layoutsDirectory, includingPropertiesForKeys: nil)) ?? []
        return urls.filter { $0.pathExtension == "plist" }
            .map { SavedLayout(name: $0.deletingPathExtension().lastPathComponent, url: $0) }
            .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }
}
