import XCTest
@testable import SpaceDock

final class BackupRetentionTests: XCTestCase {
    private let store = MemoryPreferenceStore()

    func testDefaultsToTenWhenNothingIsStored() {
        XCTAssertEqual(BackupRetention.limit(in: store), 10)
    }

    func testStoredValueInRangeIsUsedAsIs() {
        for limit in [5, 6, 10, 49, 50] {
            store.values[BackupRetention.key] = limit
            XCTAssertEqual(BackupRetention.limit(in: store), limit)
        }
    }

    func testStoredValueOutOfRangeIsClamped() {
        for (stored, expected) in [(4, 5), (0, 5), (-12, 5), (51, 50), (1_000_000, 50)] {
            store.values[BackupRetention.key] = stored
            XCTAssertEqual(BackupRetention.limit(in: store), expected, "stored \(stored)")
        }
    }

    func testStoredValueThatIsNotANumberFallsBackToTheDefault() {
        for stored in ["12", [12], true as Any, 7.5] as [Any] {
            store.values[BackupRetention.key] = stored
            XCTAssertEqual(BackupRetention.limit(in: store), 10, "stored \(stored)")
        }
    }

    func testSettingTheLimitStoresTheClampedValue() {
        let settings = AppSettings(
            store: store, languages: LanguageOverride(store: store, available: []), runningLanguage: nil
        )
        settings.backupLimit = 30
        XCTAssertEqual(store.values[BackupRetention.key] as? Int, 30)
        settings.backupLimit = 2
        XCTAssertEqual(settings.backupLimit, 5)
        settings.backupLimit = 500
        XCTAssertEqual(settings.backupLimit, 50)
        XCTAssertEqual(store.values[BackupRetention.key] as? Int, 50)
    }
}

final class LanguageOverrideTests: XCTestCase {
    private let store = MemoryPreferenceStore()
    private let nine = ["en", "fr", "de", "es", "it", "pt-BR", "nl", "ja", "zh-Hans"]
    private var system = ["fr-FR"]

    private func override(available: [String]? = nil) -> LanguageOverride {
        LanguageOverride(store: store, available: available ?? nine, systemLanguages: { [unowned self] in system })
    }

    func testNoValueIsSystem() {
        XCTAssertEqual(override().choice, .system)
    }

    func testEveryLanguageRoundTrips() {
        let override = override()
        for code in nine {
            override.select(.language(code))
            XCTAssertEqual(store.values["AppleLanguages"] as? [String], [code])
            XCTAssertEqual(override.choice, .language(code))
        }
    }

    func testSystemRemovesTheKeyInsteadOfWritingAValue() {
        let override = override()
        override.select(.language("de"))
        override.select(.system)
        XCTAssertNil(store.values["AppleLanguages"])
        XCTAssertFalse(store.values.keys.contains("AppleLanguages"))
        XCTAssertEqual(override.choice, .system)
    }

    func testRegionalValueIsShownAsItsLanguage() {
        // What System Settings → Language & Region → Applications writes.
        for (stored, language) in [
            ("fr-FR", "fr"), ("de-DE", "de"), ("es-419", "es"), ("pt-PT", "pt-BR"), ("zh-Hans-CN", "zh-Hans"), ("ja-JP", "ja"),
        ] {
            store.values["AppleLanguages"] = [stored]
            XCTAssertEqual(override().choice, .language(language), stored)
        }
    }

    func testForeignValueIsShownAsWhatTheAppResolvesItTo() {
        store.values["AppleLanguages"] = ["ko"]
        XCTAssertEqual(override().choice, .language("en"), "no match: the app is in English")
        store.values["AppleLanguages"] = ["ko", "it-IT"]
        XCTAssertEqual(override().choice, .language("it"), "the first language the app has")
        store.values["AppleLanguages"] = ["zh-Hant"]
        XCTAssertEqual(override().choice, .language("en"))
    }

    func testReadingNeverRewritesAForeignValue() {
        store.values["AppleLanguages"] = ["ko", "fr-FR"]
        _ = override().choice
        XCTAssertEqual(store.values["AppleLanguages"] as? [String], ["ko", "fr-FR"])
    }

    func testUnusableValueIsSystem() {
        for stored in [[String](), "fr", 3, ["fr", 3], [String: String]()] as [Any] {
            store.values["AppleLanguages"] = stored
            XCTAssertEqual(override().choice, .system, "\(stored)")
        }
    }

    func testWithoutLanguagesThereIsNothingToChoose() {
        store.values["AppleLanguages"] = ["fr-FR"]
        XCTAssertEqual(override(available: []).choice, .system)
        XCTAssertTrue(override(available: []).options.isEmpty)
    }

    func testSystemResolvesTheSystemLanguagesAgainstTheAppLanguages() {
        let override = override()
        XCTAssertEqual(override.resolvedLanguage(of: .system), "fr")
        system = ["ko", "pt-PT"]
        XCTAssertEqual(override.resolvedLanguage(of: .system), "pt-BR")
        system = ["ko"]
        XCTAssertEqual(override.resolvedLanguage(of: .system), "en")
        system = []
        XCTAssertNil(override.resolvedLanguage(of: .system), "unknown, so it never claims to match")
        XCTAssertEqual(override.resolvedLanguage(of: .language("de")), "de")
    }

    func testOptionsAreNamedInTheirOwnLanguage() {
        let names = Dictionary(uniqueKeysWithValues: override().options.map { ($0.code, $0.name) })
        XCTAssertEqual(names, [
            "en": "English", "fr": "Français", "de": "Deutsch", "es": "Español", "it": "Italiano",
            "pt-BR": "Português (Brasil)", "nl": "Nederlands", "ja": "日本語", "zh-Hans": "简体中文",
        ])
        XCTAssertEqual(override().options.count, 9)
    }

    // MARK: Relaunch

    private func settings(running: String?, available: [String]? = nil) -> AppSettings {
        AppSettings(store: store, languages: override(available: available), runningLanguage: running)
    }

    func testNoRelaunchWhenTheChoiceIsTheRunningLanguage() {
        let settings = settings(running: "fr")
        XCTAssertFalse(settings.needsRelaunch, "System resolves to French, as does the system")
        settings.languageChoice = .language("fr")
        XCTAssertFalse(settings.needsRelaunch)
    }

    func testRelaunchWhenTheChoiceDiffersFromTheRunningLanguage() {
        let settings = settings(running: "fr")
        settings.languageChoice = .language("de")
        XCTAssertTrue(settings.needsRelaunch)
        settings.languageChoice = .system
        XCTAssertFalse(settings.needsRelaunch, "back to what is running")
        system = ["en-US"]
        XCTAssertTrue(settings.needsRelaunch, "System now resolves to English")
    }

    func testStartedWithAnotherLanguageThanTheStoredOneAsksForARelaunch() {
        // `-AppleLanguages (en)` on the command line wins over what is stored, until the next launch.
        store.values["AppleLanguages"] = ["fr"]
        XCTAssertTrue(settings(running: "en").needsRelaunch)
    }

    func testNeverAsksForARelaunchWithoutLanguages() {
        let settings = settings(running: nil, available: [])
        XCTAssertFalse(settings.canChooseLanguage)
        XCTAssertFalse(settings.needsRelaunch)
    }

    // MARK: Updates

    func testAutomaticUpdateChecksAreOnUnlessTurnedOff() {
        let settings = settings(running: nil)
        XCTAssertTrue(settings.automaticUpdateChecks)
        XCTAssertTrue(UpdateChecker.automaticChecksEnabled(in: store))
        settings.automaticUpdateChecks = false
        XCTAssertEqual(store.values[UpdateChecker.autoCheckKey] as? Bool, false)
        XCTAssertFalse(UpdateChecker.automaticChecksEnabled(in: store))
        settings.automaticUpdateChecks = true
        XCTAssertTrue(settings.automaticUpdateChecks)
    }
}

/// The real store, on a file of a temporary directory: the user's preferences are not touched.
final class UserDefaultsStoreTests: XCTestCase {
    private var directory: URL!
    private var suite: String { directory.appendingPathComponent("suite").path }

    override func setUpWithError() throws {
        directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("SpaceDockTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try FileManager.default.removeItem(at: directory)
    }

    func testRoundTrip() throws {
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        let store = UserDefaultsStore(defaults: defaults, domain: suite)
        XCTAssertNil(store.value(forKey: "AppleLanguages"))
        store.set(["de"], forKey: "AppleLanguages")
        XCTAssertEqual(store.value(forKey: "AppleLanguages") as? [String], ["de"])
        store.set(nil, forKey: "AppleLanguages")
        XCTAssertNil(store.value(forKey: "AppleLanguages"))
        store.set(30, forKey: "backupsToKeep")
        XCTAssertEqual(store.value(forKey: "backupsToKeep") as? Int, 30)
    }

    func testReadsTheOwnValueNotTheOneTheArgumentsOrTheGlobalDomainGive() throws {
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        let store = UserDefaultsStore(defaults: defaults, domain: suite)
        // What `-AppleLanguages (en)` does to the process.
        defaults.setVolatileDomain(["AppleLanguages": ["en"]], forName: UserDefaults.argumentDomain)
        XCTAssertEqual(defaults.object(forKey: "AppleLanguages") as? [String], ["en"])
        XCTAssertNil(store.value(forKey: "AppleLanguages"), "what the arguments set is not the app's own value")

        store.set(["de"], forKey: "AppleLanguages")
        XCTAssertEqual(store.value(forKey: "AppleLanguages") as? [String], ["de"])
        XCTAssertEqual(defaults.object(forKey: "AppleLanguages") as? [String], ["en"], "the arguments still win")
    }

    func testTheValueIsKeptInTheFileOfTheDomain() throws {
        let store = UserDefaultsStore(defaults: try XCTUnwrap(UserDefaults(suiteName: suite)), domain: suite)
        store.set(12, forKey: "backupsToKeep")
        XCTAssertEqual(UserDefaultsStore(defaults: try XCTUnwrap(UserDefaults(suiteName: suite)), domain: suite)
            .value(forKey: "backupsToKeep") as? Int, 12)
    }
}

final class RelaunchTests: XCTestCase {
    private var directory: URL!

    override func setUpWithError() throws {
        directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("SpaceDockTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try FileManager.default.removeItem(at: directory)
    }

    /// Runs the shell of `Relaunch` with a stand-in for `open`, which only records its arguments.
    private func startWaiting(for pid: Int32, opening path: String) throws -> (shell: Process, log: URL) {
        let log = directory.appendingPathComponent("opened.txt")
        let opener = directory.appendingPathComponent("open.sh")
        try "#!/bin/sh\necho \"$@\" > '\(log.path)'\n".write(to: opener, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: opener.path)
        let shell = Process()
        shell.executableURL = URL(fileURLWithPath: "/bin/sh")
        shell.arguments = Relaunch.arguments(waitingFor: pid, thenOpening: path, using: opener.path)
        try shell.run()
        return (shell, log)
    }

    func testOpensTheAppOnlyOnceTheProcessIsGone() throws {
        let app = Process()
        app.executableURL = URL(fileURLWithPath: "/bin/sleep")
        app.arguments = ["1"]
        try app.run()
        let (shell, log) = try startWaiting(for: app.processIdentifier, opening: "/Applications/Some App.app")
        defer { if shell.isRunning { shell.terminate() } }

        Thread.sleep(forTimeInterval: 0.4)
        XCTAssertTrue(app.isRunning)
        XCTAssertFalse(FileManager.default.fileExists(atPath: log.path), "opened while the app was still there")

        shell.waitUntilExit()
        XCTAssertEqual(shell.terminationStatus, 0)
        // A new instance (-n), and a path with a space reaches `open` as one argument.
        XCTAssertEqual(try String(contentsOf: log, encoding: .utf8), "-n /Applications/Some App.app\n")
    }

    func testOpensTheAppRightAwayWhenTheProcessIsAlreadyGone() throws {
        let gone = Process()
        gone.executableURL = URL(fileURLWithPath: "/usr/bin/true")
        try gone.run()
        gone.waitUntilExit()
        let (shell, log) = try startWaiting(for: gone.processIdentifier, opening: "/Applications/SpaceDock.app")
        shell.waitUntilExit()
        XCTAssertEqual(try String(contentsOf: log, encoding: .utf8), "-n /Applications/SpaceDock.app\n")
    }
}
