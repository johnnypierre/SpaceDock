import Foundation
import XCTest

/// Guards the `Resources/<language>.lproj/Localizable.strings` files: the keys are the English strings of
/// the sources, and a missing, extra or mistyped one only shows at run time, in one language.
final class LocalizationTests: XCTestCase {
    private static let resources = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        .appendingPathComponent("Resources", isDirectory: true)

    /// Language code (`fr`, `pt-BR`…) to its table.
    private func tables() throws -> [String: [String: String]] {
        let directories = try FileManager.default.contentsOfDirectory(at: Self.resources, includingPropertiesForKeys: nil)
            .filter { $0.pathExtension == "lproj" }
        var tables: [String: [String: String]] = [:]
        for directory in directories {
            let file = directory.appendingPathComponent("Localizable.strings")
            let data = try Data(contentsOf: file)
            let plist = try PropertyListSerialization.propertyList(from: data, format: nil)
            tables[directory.deletingPathExtension().lastPathComponent] = try XCTUnwrap(plist as? [String: String], file.path)
        }
        return tables
    }

    /// The type of each argument of a format string, by position: `%@` and `%lld` are told apart,
    /// because a translation that changed one into the other would crash or print garbage.
    private func arguments(of format: String) -> [Int: String] {
        let pattern = #"%(?:(\d+)\$)?[-+ #0]*(?:\d+)?(?:\.\d+)?(hh|h|ll|l|q|z|t|j|L)?([@dDiuUxXoOfFeEgGaAcCsSp%])"#
        let regex = try! NSRegularExpression(pattern: pattern)
        var arguments: [Int: String] = [:]
        var next = 1
        for match in regex.matches(in: format, range: NSRange(format.startIndex..., in: format)) {
            func group(_ index: Int) -> String? {
                Range(match.range(at: index), in: format).map { String(format[$0]) }
            }
            let conversion = group(3)!
            guard conversion != "%" else { continue }
            let position = group(1).flatMap(Int.init) ?? next
            next = position + 1
            arguments[position] = (group(2) ?? "") + conversion
        }
        return arguments
    }

    func testEveryLanguageIsThere() throws {
        let languages = Set(try tables().keys)
        XCTAssertEqual(languages, ["en", "fr", "de", "es", "it", "pt-BR", "nl", "ja", "zh-Hans"])
    }

    func testEnglishMapsEveryKeyToItself() throws {
        let english = try XCTUnwrap(tables()["en"])
        XCTAssertFalse(english.isEmpty)
        for (key, value) in english {
            XCTAssertEqual(value, key)
        }
    }

    func testEveryLanguageHasExactlyTheEnglishKeys() throws {
        let tables = try tables()
        let english = Set(try XCTUnwrap(tables["en"]).keys)
        for (language, table) in tables.sorted(by: { $0.key < $1.key }) {
            let keys = Set(table.keys)
            XCTAssertEqual(english.subtracting(keys), [], "\(language): keys missing")
            XCTAssertEqual(keys.subtracting(english), [], "\(language): keys English does not have")
        }
    }

    func testEveryTranslationKeepsTheArgumentsOfItsKey() throws {
        for (language, table) in try tables().sorted(by: { $0.key < $1.key }) {
            for (key, value) in table {
                XCTAssertFalse(value.trimmingCharacters(in: .whitespaces).isEmpty, "\(language): \(key) is empty")
                XCTAssertEqual(arguments(of: value), arguments(of: key), "\(language): \(key)")
            }
        }
    }
}
