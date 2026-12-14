import Foundation

/// Where the settings are kept. The tests and the offscreen snapshots use a store in memory,
/// so that they never touch the real preferences.
protocol PreferenceStore: AnyObject {
    /// The value the app itself keeps for `key`; nil if there is none.
    func value(forKey key: String) -> Any?
    /// Keeps `value` for `key`; nil removes it.
    func set(_ value: Any?, forKey key: String)
}

/// The app's own preferences domain. Reads leave out what `UserDefaults.standard` adds to it: the command-line
/// arguments (`-AppleLanguages (en)`) and the global domain, which holds an `AppleLanguages` of its own.
final class UserDefaultsStore: PreferenceStore {
    private let defaults: UserDefaults
    private let domain: String

    /// Outside a bundle (`swift run`), `UserDefaults.standard` keeps its preferences under the process name.
    init(
        defaults: UserDefaults = .standard,
        domain: String = Bundle.main.bundleIdentifier ?? ProcessInfo.processInfo.processName
    ) {
        self.defaults = defaults
        self.domain = domain
    }

    func value(forKey key: String) -> Any? {
        defaults.persistentDomain(forName: domain)?[key]
    }

    func set(_ value: Any?, forKey key: String) {
        if let value {
            defaults.set(value, forKey: key)
        } else {
            defaults.removeObject(forKey: key)
        }
    }
}

// MARK: - Backups

/// How many backups the history keeps.
enum BackupRetention {
    static let key = "backupsToKeep"
    static let range = 5...50
    static let defaultLimit = 10

    static func clamped(_ limit: Int) -> Int {
        min(max(limit, range.lowerBound), range.upperBound)
    }

    /// The stored limit brought back into `range`; the default if there is none or it isn't a number.
    static func limit(in store: PreferenceStore) -> Int {
        (store.value(forKey: key) as? Int).map(clamped) ?? defaultLimit
    }
}

// MARK: - Language

enum LanguageChoice: Hashable {
    /// Follow macOS: the app has no language override.
    case system
    /// One of the languages of the app, by the code of its `.lproj` directory.
    case language(String)
}

/// The per-app language override: the `AppleLanguages` key of the app's own preferences domain, the one
/// System Settings → Language & Region → Applications writes. The system reads it at launch only.
struct LanguageOverride {
    static let key = "AppleLanguages"

    struct Option: Hashable {
        let code: String
        /// In its own language, as Language & Region lists it.
        let name: String
    }

    let store: PreferenceStore
    /// The languages of the app, as codes of its `.lproj` directories.
    let available: [String]
    /// The languages of the system, in order of preference.
    let systemLanguages: () -> [String]

    init(store: PreferenceStore, available: [String], systemLanguages: @escaping () -> [String] = LanguageOverride.globalLanguages) {
        self.store = store
        self.available = available
        self.systemLanguages = systemLanguages
    }

    /// The user's `AppleLanguages` in the global domain, not the app's own.
    static func globalLanguages() -> [String] {
        let languages = CFPreferencesCopyValue(
            key as CFString, kCFPreferencesAnyApplication, kCFPreferencesCurrentUser, kCFPreferencesAnyHost
        )
        return languages as? [String] ?? []
    }

    /// The language of the app, written in itself ("Français", "简体中文").
    static func name(of code: String) -> String {
        let locale = Locale(identifier: code)
        let name = locale.localizedString(forIdentifier: code) ?? code
        return name.prefix(1).uppercased(with: locale) + name.dropFirst()
    }

    var options: [Option] {
        available.map { Option(code: $0, name: Self.name(of: $0)) }
            .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    /// What the picker shows. A stored value that is not one of our codes, such as the `fr-FR` System Settings writes,
    /// is shown as the language the app resolves it to; one that matches none of ours resolves to English, which
    /// is what the app shows then. Only a missing or unusable value is System.
    var choice: LanguageChoice {
        guard let stored = store.value(forKey: Self.key) as? [String],
              let language = Self.resolve(stored, in: available) else { return .system }
        return .language(language)
    }

    func select(_ choice: LanguageChoice) {
        switch choice {
        case .system: store.set(nil, forKey: Self.key)
        case .language(let code): store.set([code], forKey: Self.key)
        }
    }

    /// The language the app is shown in when launched with `choice`.
    func resolvedLanguage(of choice: LanguageChoice) -> String? {
        switch choice {
        case .system: return Self.resolve(systemLanguages(), in: available)
        case .language(let code): return code
        }
    }

    /// The one of `available` the system picks for these preferences, as it does for a bundle's localizations.
    private static func resolve(_ preferences: [String], in available: [String]) -> String? {
        guard !preferences.isEmpty else { return nil }
        // The system answers English when nothing matches, even if the app has no English: that is not an answer.
        return Bundle.preferredLocalizations(from: available, forPreferences: preferences).first { available.contains($0) }
    }
}

// MARK: - Settings window

/// What the Settings window shows and changes. Nothing is cached: each value is read back from the store.
final class AppSettings: ObservableObject {
    private let store: PreferenceStore
    private let languages: LanguageOverride
    /// The language this launch resolved, which is what the interface shows until the next one:
    /// the system applies the override at launch only.
    private let runningLanguage: String?

    init(store: PreferenceStore, languages: LanguageOverride, runningLanguage: String?) {
        self.store = store
        self.languages = languages
        self.runningLanguage = runningLanguage
    }

    /// The app's own preferences. Outside an app bundle there are no translations to choose from.
    convenience init() {
        let store = UserDefaultsStore()
        let bundled = Bundle.main.bundleIdentifier != nil
        self.init(
            store: store,
            languages: LanguageOverride(store: store, available: bundled ? Bundle.main.localizations : []),
            runningLanguage: Bundle.main.preferredLocalizations.first
        )
    }

    var languageOptions: [LanguageOverride.Option] { languages.options }

    var canChooseLanguage: Bool { !languages.available.isEmpty }

    var languageChoice: LanguageChoice {
        get { languages.choice }
        set {
            objectWillChange.send()
            languages.select(newValue)
        }
    }

    /// True when the next launch will not be in the language of this one.
    var needsRelaunch: Bool {
        canChooseLanguage && languages.resolvedLanguage(of: languageChoice) != runningLanguage
    }

    var automaticUpdateChecks: Bool {
        get { UpdateChecker.automaticChecksEnabled(in: store) }
        set {
            objectWillChange.send()
            store.set(newValue, forKey: UpdateChecker.autoCheckKey)
        }
    }

    var backupLimit: Int {
        get { BackupRetention.limit(in: store) }
        set {
            objectWillChange.send()
            store.set(BackupRetention.clamped(newValue), forKey: BackupRetention.key)
        }
    }
}
