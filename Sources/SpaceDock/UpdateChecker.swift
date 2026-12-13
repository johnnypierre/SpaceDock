import AppKit
import SwiftUI

/// A release as published on GitHub, reduced to what the update notice needs.
struct ReleaseInfo: Equatable {
    /// Tag name without its leading `v`.
    let version: String
    let pageURL: String
}

/// Update notice based on the latest GitHub Release. Nothing is sent beyond the request itself.
@MainActor
enum UpdateChecker {
    private static let apiURL = URL(string: "https://api.github.com/repos/johnnypierre/SpaceDock/releases/latest")!
    private nonisolated static let releasesPage = URL(string: "https://github.com/johnnypierre/SpaceDock/releases")!
    nonisolated static let autoCheckKey = "autoCheckForUpdates"
    private static let lastCheckKey = "lastUpdateCheck"
    private static let skippedKey = "skippedUpdateVersion"
    private nonisolated static let interval: TimeInterval = 24 * 60 * 60

    private enum Outcome {
        case available(ReleaseInfo)
        case upToDate
        case failed
    }

    // MARK: Pure helpers (no UI, no network)

    /// "1.10.0" becomes [1, 10, 0]. Anything that is not dot-separated digits is rejected,
    /// so a pre-release tag such as "1.2.0-beta" never counts as an update.
    nonisolated static func parseVersion(_ string: String) -> [Int]? {
        let parts = string.split(separator: ".", omittingEmptySubsequences: false)
        guard !parts.isEmpty else { return nil }
        var numbers: [Int] = []
        for part in parts {
            guard !part.isEmpty, part.allSatisfy({ $0 >= "0" && $0 <= "9" }), let number = Int(part) else { return nil }
            numbers.append(number)
        }
        return numbers
    }

    /// Component by component; missing components count as 0. Unparsable input is never newer.
    nonisolated static func isNewer(_ candidate: String, than current: String) -> Bool {
        guard let new = parseVersion(candidate), let old = parseVersion(current) else { return false }
        for index in 0..<max(new.count, old.count) {
            let a = index < new.count ? new[index] : 0
            let b = index < old.count ? old[index] : 0
            if a != b { return a > b }
        }
        return false
    }

    /// Reads `tag_name` and `html_url` from the GitHub "latest release" payload.
    nonisolated static func decodeRelease(_ data: Data) -> ReleaseInfo? {
        struct Payload: Decodable {
            let tag_name: String
            let html_url: String
        }
        guard let payload = try? JSONDecoder().decode(Payload.self, from: data) else { return nil }
        let tag = payload.tag_name
        return ReleaseInfo(version: tag.hasPrefix("v") ? String(tag.dropFirst()) : tag, pageURL: payload.html_url)
    }

    /// The release page when it is a GitHub URL, the repository's releases page otherwise.
    nonisolated static func downloadURL(for release: ReleaseInfo) -> URL {
        if release.pageURL.hasPrefix("https://github.com/"), let url = URL(string: release.pageURL) {
            return url
        }
        return releasesPage
    }

    /// True when the last attempt is missing, older than 24 hours, or dated in the future (clock change).
    nonisolated static func isCheckDue(lastCheck: Date?, now: Date) -> Bool {
        guard let lastCheck else { return true }
        let elapsed = now.timeIntervalSince(lastCheck)
        return elapsed >= interval || elapsed < 0
    }

    // MARK: Checks

    static var automaticChecksEnabled: Bool {
        UserDefaults.standard.object(forKey: autoCheckKey) as? Bool ?? true
    }

    private static var currentVersion: String? {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String
    }

    /// Silent in every failure case. The attempt is timestamped up front, so a failure is not retried
    /// at each launch and the unauthenticated GitHub rate limit is never an issue.
    static func checkAutomatically(demo: Bool) {
        let defaults = UserDefaults.standard
        guard !demo, automaticChecksEnabled, let current = currentVersion,
              isCheckDue(lastCheck: defaults.object(forKey: lastCheckKey) as? Date, now: Date())
        else { return }
        defaults.set(Date(), forKey: lastCheckKey)
        Task {
            guard case .available(let release) = await fetch(current: current),
                  release.version != defaults.string(forKey: skippedKey)
            else { return }
            present(release, current: current)
        }
    }

    /// Always answers, unlike the automatic check.
    static func checkManually() {
        guard let current = currentVersion else {
            show(
                message: String(localized: "Can't check for updates"),
                detail: String(localized: "SpaceDock is not running from an app bundle, so it has no version.")
            )
            return
        }
        Task {
            switch await fetch(current: current) {
            case .available(let release):
                present(release, current: current)
            case .upToDate:
                show(message: String(localized: "You're up to date"), detail: String(localized: "SpaceDock \(current) is the latest version."))
            case .failed:
                show(
                    message: String(localized: "Couldn't check for updates"),
                    detail: String(localized: "The latest release could not be retrieved. Try again later.")
                )
            }
        }
    }

    private static func fetch(current: String) async -> Outcome {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = 10
        configuration.timeoutIntervalForResource = 15
        let session = URLSession(configuration: configuration)
        defer { session.finishTasksAndInvalidate() }
        var request = URLRequest(url: apiURL)
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        guard let (data, response) = try? await session.data(for: request),
              (response as? HTTPURLResponse)?.statusCode == 200,
              let release = decodeRelease(data)
        else { return .failed }
        return isNewer(release.version, than: current) ? .available(release) : .upToDate
    }

    // MARK: Alerts

    private static func present(_ release: ReleaseInfo, current: String) {
        let alert = NSAlert()
        alert.messageText = String(localized: "SpaceDock \(release.version) is available")
        alert.informativeText = String(localized: "You have version \(current).")
        alert.addButton(withTitle: String(localized: "Download"))
        alert.addButton(withTitle: String(localized: "Later"))
        alert.addButton(withTitle: String(localized: "Skip This Version"))
        switch alert.runModal() {
        case .alertFirstButtonReturn:
            NSWorkspace.shared.open(downloadURL(for: release))
        case .alertThirdButtonReturn:
            UserDefaults.standard.set(release.version, forKey: skippedKey)
        default:
            break
        }
    }

    private static func show(message: String, detail: String) {
        let alert = NSAlert()
        alert.messageText = message
        alert.informativeText = detail
        alert.runModal()
    }
}

/// App menu, right after About.
struct UpdateCommands: Commands {
    /// Demo mode: no request is made, and the user's preferences are not written.
    let demo: Bool
    @AppStorage(UpdateChecker.autoCheckKey) private var automaticChecks = true

    var body: some Commands {
        CommandGroup(after: .appInfo) {
            Button("Check for Updates…") { UpdateChecker.checkManually() }
                .disabled(demo)
            Toggle("Automatically Check for Updates", isOn: $automaticChecks)
                .disabled(demo)
        }
    }
}
