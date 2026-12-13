import Foundation

/// Where the Dock is read from and written to. The model only goes through this,
/// so that the demo and the tests never touch the real Dock.
protocol DockStore {
    /// Raw tiles of a section, as the Dock stores them.
    func tiles(in section: DockSection) -> [[String: Any]]
    /// Raw tiles of the recent apps the Dock shows after the pinned ones (`recent-apps`). Never written.
    func recentApps() -> [[String: Any]]
    /// Where the Dock sits and whether it shows recent apps. Never written.
    func appearance() -> DockAppearance
    /// Replaces both sections, then restarts the Dock. On failure, the Dock is left as it was.
    func write(apps: [[String: Any]], others: [[String: Any]]) throws
}

/// The edge of the screen the Dock sits on.
enum DockEdge: Equatable {
    case bottom, left, right

    /// Reads the `orientation` preference. The Dock does not write it while it sits at the bottom,
    /// so a missing or unknown value means the bottom.
    init(orientation: Any?) {
        switch orientation as? String {
        case "left": self = .left
        case "right": self = .right
        default: self = .bottom
        }
    }

    var isVertical: Bool { self != .bottom }

    /// The coordinate along the Dock: left to right at the bottom, top to bottom on the sides.
    func along(_ point: CGPoint) -> CGFloat {
        isVertical ? point.y : point.x
    }

    /// `point` moved by `distance` along the Dock.
    func moving(_ point: CGPoint, by distance: CGFloat) -> CGPoint {
        isVertical ? CGPoint(x: point.x, y: point.y + distance) : CGPoint(x: point.x + distance, y: point.y)
    }
}

/// The Dock settings that change what the preview shows, without being part of what SpaceDock edits.
struct DockAppearance: Equatable {
    static let keys = ["orientation", "show-recents", "show-recent-count"]

    var edge = DockEdge.bottom
    /// "Show suggested and recent apps in Dock" (`show-recents`), on unless turned off.
    var showsRecents = true
    /// How many recent apps the Dock shows (`show-recent-count`), 3 unless changed with `defaults`.
    var recentCount = 3

    init() {}

    /// The preferences, by key; a missing or malformed one keeps the Dock's default.
    init(preferences: [String: Any]) {
        edge = DockEdge(orientation: preferences["orientation"])
        if let showsRecents = preferences["show-recents"] as? Bool {
            self.showsRecents = showsRecents
        }
        if let recentCount = preferences["show-recent-count"] as? Int {
            self.recentCount = max(0, recentCount)
        }
    }
}

extension NSError {
    /// An error whose message is shown to the user as is.
    convenience init(spaceDock code: Int, _ message: String) {
        self.init(domain: "SpaceDock", code: code, userInfo: [NSLocalizedDescriptionKey: message])
    }
}

/// The real Dock: the `com.apple.dock` preferences, and the Dock process restarted with `killall`.
struct SystemDockStore: DockStore {
    private let domain = "com.apple.dock" as CFString

    func tiles(in section: DockSection) -> [[String: Any]] {
        CFPreferencesAppSynchronize(domain)
        return CFPreferencesCopyAppValue(section.key as CFString, domain) as? [[String: Any]] ?? []
    }

    func recentApps() -> [[String: Any]] {
        CFPreferencesAppSynchronize(domain)
        return CFPreferencesCopyAppValue("recent-apps" as CFString, domain) as? [[String: Any]] ?? []
    }

    func appearance() -> DockAppearance {
        CFPreferencesAppSynchronize(domain)
        var preferences: [String: Any] = [:]
        for key in DockAppearance.keys {
            preferences[key] = CFPreferencesCopyAppValue(key as CFString, domain)
        }
        return DockAppearance(preferences: preferences)
    }

    /// On failure, the preferences are put back as they were, so they still match the Dock that is running.
    func write(apps: [[String: Any]], others: [[String: Any]]) throws {
        let previousApps = CFPreferencesCopyAppValue(DockSection.apps.key as CFString, domain)
        let previousOthers = CFPreferencesCopyAppValue(DockSection.others.key as CFString, domain)
        do {
            try setPreferences(apps: apps as CFArray, others: others as CFArray)
            try restartDock()
        } catch let cause {
            do {
                try setPreferences(apps: previousApps, others: previousOthers)
            } catch {
                throw NSError(spaceDock: 4, String(localized: "\(cause.localizedDescription) The preferences couldn't be put back as they were: restore the most recent backup from the Restore Backup menu."))
            }
            throw NSError(spaceDock: 5, String(localized: "\(cause.localizedDescription) Nothing was changed."))
        }
    }

    private func setPreferences(apps: CFPropertyList?, others: CFPropertyList?) throws {
        CFPreferencesSetAppValue(DockSection.apps.key as CFString, apps, domain)
        CFPreferencesSetAppValue(DockSection.others.key as CFString, others, domain)
        guard CFPreferencesAppSynchronize(domain) else {
            throw NSError(spaceDock: 1, String(localized: "Couldn't write the Dock preferences."))
        }
    }

    private func restartDock() throws {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/killall")
        process.arguments = ["Dock"]
        do {
            try process.run()
        } catch {
            throw NSError(spaceDock: 3, String(localized: "Couldn't restart the Dock: \(error.localizedDescription)"))
        }
        process.waitUntilExit()
        guard process.terminationStatus == 0 else {
            throw NSError(spaceDock: 3, String(localized: "Couldn't restart the Dock (killall exited with code \(process.terminationStatus))."))
        }
    }
}

/// Sample Dock of the demo mode: a few apps that ship with macOS, at the bottom of the screen
/// and without recent apps. Writing does nothing.
struct DemoDockStore: DockStore {
    func tiles(in section: DockSection) -> [[String: Any]] {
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

    func recentApps() -> [[String: Any]] { [] }

    func appearance() -> DockAppearance { DockAppearance() }

    func write(apps: [[String: Any]], others: [[String: Any]]) throws {}
}
