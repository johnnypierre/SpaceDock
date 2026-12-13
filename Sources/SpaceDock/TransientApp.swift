import AppKit

/// An app the Dock shows after the pinned ones without keeping it: open, or recently used.
/// The preview draws it dimmed; it is never selected, moved, removed or written.
struct TransientApp: Identifiable {
    enum Reason: Equatable {
        case open, recent
    }

    struct Entry: Equatable {
        let url: URL
        let reason: Reason
    }

    let entry: Entry
    /// Label and icon, drawn like those of a pinned app.
    let tile: DockTile

    var id: UUID { tile.id }

    /// The Dock shows the Finder at the start of the apps, whether pinned or not.
    private static let finderURL = URL(fileURLWithPath: "/System/Library/CoreServices/Finder.app")

    /// What the Dock adds after the pinned items: the open apps, then at most `recentCount` recent apps
    /// if recents are shown. An app appears once, and never when it is pinned.
    static func entries(
        pinned: [DockTile], open: [URL], recents: [[String: Any]], appearance: DockAppearance
    ) -> [Entry] {
        var shown = Set(pinned.map(\.target))
        shown.insert(DockTile.target(ofFile: finderURL))
        var entries = open.filter { shown.insert(DockTile.target(ofFile: $0)).inserted }
            .map { Entry(url: $0, reason: .open) }
        guard appearance.showsRecents else { return entries }
        // `recent-apps` only holds apps; a tile without a file path is skipped.
        let recentURLs = recents.map(DockTile.target(of:)).filter { $0.hasPrefix("/") }
            .map { URL(fileURLWithPath: $0) }
            .filter { shown.insert(DockTile.target(ofFile: $0)).inserted }
        entries += recentURLs.prefix(appearance.recentCount).map { Entry(url: $0, reason: .recent) }
        return entries
    }

    /// The open apps that have a Dock icon, oldest launch first.
    static func openAppURLs() -> [URL] {
        NSWorkspace.shared.runningApplications
            .filter { $0.activationPolicy == .regular }
            .sorted { ($0.launchDate ?? .distantPast) < ($1.launchDate ?? .distantPast) }
            // A binary run outside a bundle (swift run) has no app to show.
            .compactMap { $0.bundleURL?.pathExtension == "app" ? $0.bundleURL : nil }
    }
}
