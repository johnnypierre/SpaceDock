import Foundation

/// New tiles for files chosen in an open panel or dropped from the Finder.
extension DockTile {
    private enum FileKind {
        case app, folder, file
    }

    /// The section a file goes to: an app with the apps, anything else with the folders and files.
    static func section(for fileURL: URL) -> DockSection {
        fileKind(of: fileURL.resolvingSymlinksInPath()) == .app ? .apps : .others
    }

    /// A tile written like the entries the Dock writes itself: a `file://` URL (`_CFURLStringType` 15),
    /// with a trailing slash for a folder or a bundle, and a label. The Dock adds the rest
    /// (GUID, bookmark, file type…) the next time it starts.
    init(fileURL: URL) {
        let url = Self.resolved(fileURL)
        // What the file is comes from the end of any chain of links: the path written may still be one.
        let file = url.resolvingSymlinksInPath()
        let kind = Self.fileKind(of: file)
        let isDirectory = (try? file.resourceValues(forKeys: [.isDirectoryKey]))?.isDirectory == true
        // The name the Finder shows, but never with ".app", which the Dock does not show either.
        let name = FileManager.default.displayName(atPath: file.path)
        let label = kind == .app && name.hasSuffix(".app") ? String(name.dropLast(4)) : name
        self.init(raw: [
            "tile-type": kind == .folder ? "directory-tile" : "file-tile",
            "tile-data": [
                "file-data": [
                    "_CFURLString": URL(fileURLWithPath: url.path, isDirectory: isDirectory).absoluteString,
                    "_CFURLStringType": 15,
                ],
                "file-label": label,
            ] as [String: Any],
        ])
    }

    /// A symbolic link is replaced by what it points to, one level only: /Applications/Safari.app becomes
    /// /System/Cryptexes/App/System/Applications/Safari.app, the path of Safari in the Dock's own default.plist.
    private static func resolved(_ url: URL) -> URL {
        let url = url.standardizedFileURL
        guard let destination = try? FileManager.default.destinationOfSymbolicLink(atPath: url.path) else { return url }
        return URL(fileURLWithPath: destination, relativeTo: url.deletingLastPathComponent()).absoluteURL.standardizedFileURL
    }

    private static func fileKind(of url: URL) -> FileKind {
        let values = try? url.resourceValues(forKeys: [.isApplicationKey, .isDirectoryKey, .isPackageKey])
        if values?.isApplication == true { return .app }
        // A package that is not an app (an .rtfd document, a library…) opens as a file, not as a stack.
        if values?.isDirectory == true, values?.isPackage != true { return .folder }
        return .file
    }
}
