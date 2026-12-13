import XCTest
@testable import SpaceDock

/// The pure parts of the update notice: no network, no UI.
final class UpdateCheckerTests: XCTestCase {
    func testParseVersion() {
        XCTAssertEqual(UpdateChecker.parseVersion("1.2.0"), [1, 2, 0])
        XCTAssertEqual(UpdateChecker.parseVersion("1.10"), [1, 10])
        XCTAssertEqual(UpdateChecker.parseVersion("7"), [7])
        XCTAssertEqual(UpdateChecker.parseVersion("01.002"), [1, 2])
    }

    func testParseVersionRejectsAnythingElse() {
        for bad in ["", "1.2.0-beta", "v1.2", "1..2", ".1", "1.", "1.2.x", "1 .2", "-1.0", "+1.0", "1.2 ", "١.٢", "99999999999999999999.1"] {
            XCTAssertNil(UpdateChecker.parseVersion(bad), "\"\(bad)\"")
        }
    }

    func testIsNewerComparesNumerically() {
        XCTAssertTrue(UpdateChecker.isNewer("1.10.0", than: "1.9.0"), "10 is more than 9, not less")
        XCTAssertTrue(UpdateChecker.isNewer("2.0.0", than: "1.99.99"))
        XCTAssertTrue(UpdateChecker.isNewer("1.2.1", than: "1.2.0"))
        XCTAssertFalse(UpdateChecker.isNewer("1.9.0", than: "1.10.0"))
        XCTAssertFalse(UpdateChecker.isNewer("1.1.0", than: "1.2.0"))
    }

    func testIsNewerTreatsMissingComponentsAsZero() {
        XCTAssertFalse(UpdateChecker.isNewer("1.2", than: "1.2.0"))
        XCTAssertFalse(UpdateChecker.isNewer("1.2.0", than: "1.2"))
        XCTAssertTrue(UpdateChecker.isNewer("1.2.1", than: "1.2"))
        XCTAssertTrue(UpdateChecker.isNewer("2", than: "1.9.9"))
    }

    func testIsNewerIsFalseForEqualVersions() {
        XCTAssertFalse(UpdateChecker.isNewer("1.2.0", than: "1.2.0"))
    }

    func testIsNewerNeverTrueForUnparsableInput() {
        XCTAssertFalse(UpdateChecker.isNewer("2.0.0-beta", than: "1.0.0"))
        XCTAssertFalse(UpdateChecker.isNewer("2.0.0", than: "dev"))
        XCTAssertFalse(UpdateChecker.isNewer("", than: "1.0.0"))
        XCTAssertFalse(UpdateChecker.isNewer("v2.0.0", than: "1.0.0"))
    }

    func testDecodeReleaseStripsTheLeadingV() {
        let json = #"{"tag_name":"v1.3.0","html_url":"https://github.com/johnnypierre/SpaceDock/releases/tag/v1.3.0","id":1}"#
        XCTAssertEqual(
            UpdateChecker.decodeRelease(Data(json.utf8)),
            ReleaseInfo(version: "1.3.0", pageURL: "https://github.com/johnnypierre/SpaceDock/releases/tag/v1.3.0")
        )
    }

    func testDecodeReleaseKeepsATagWithoutV() {
        let json = #"{"tag_name":"1.3.0","html_url":"https://github.com/x/y"}"#
        XCTAssertEqual(UpdateChecker.decodeRelease(Data(json.utf8))?.version, "1.3.0")
    }

    func testDecodeReleaseRejectsMalformedPayloads() {
        for json in ["", "not json", "[]", "{}", #"{"tag_name":"v1.0"}"#, #"{"html_url":"https://github.com/x"}"#, #"{"tag_name":1,"html_url":"u"}"#] {
            XCTAssertNil(UpdateChecker.decodeRelease(Data(json.utf8)), json)
        }
    }

    func testDownloadURLKeepsAGitHubPage() {
        let page = "https://github.com/johnnypierre/SpaceDock/releases/tag/v1.3.0"
        XCTAssertEqual(UpdateChecker.downloadURL(for: ReleaseInfo(version: "1.3.0", pageURL: page)).absoluteString, page)
    }

    func testDownloadURLFallsBackToTheReleasesPage() {
        let fallback = "https://github.com/johnnypierre/SpaceDock/releases"
        for page in [
            "https://evil.example.com/SpaceDock.dmg",
            "http://github.com/johnnypierre/SpaceDock",
            "https://github.com.evil.example/x",
            "file:///Applications/Calculator.app",
            "",
            "not a url",
        ] {
            XCTAssertEqual(UpdateChecker.downloadURL(for: ReleaseInfo(version: "1.3.0", pageURL: page)).absoluteString, fallback, page)
        }
    }

    func testIsCheckDue() {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let day: TimeInterval = 24 * 60 * 60
        XCTAssertTrue(UpdateChecker.isCheckDue(lastCheck: nil, now: now))
        XCTAssertFalse(UpdateChecker.isCheckDue(lastCheck: now, now: now))
        XCTAssertFalse(UpdateChecker.isCheckDue(lastCheck: now.addingTimeInterval(-day + 1), now: now))
        XCTAssertTrue(UpdateChecker.isCheckDue(lastCheck: now.addingTimeInterval(-day), now: now))
        XCTAssertTrue(UpdateChecker.isCheckDue(lastCheck: now.addingTimeInterval(-3 * day), now: now))
        // A last check in the future means the clock moved: check again.
        XCTAssertTrue(UpdateChecker.isCheckDue(lastCheck: now.addingTimeInterval(1), now: now))
    }
}
