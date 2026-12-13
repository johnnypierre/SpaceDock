import XCTest
@testable import SpaceDock

final class DockTileTests: XCTestCase {
    func testSpacers() {
        let spacer = DockTile(raw: Raw.spacer())
        XCTAssertEqual(spacer.kind, .spacer)
        XCTAssertEqual(spacer.label, "Spacer")
        XCTAssertNil(spacer.icon)

        let small = DockTile(raw: Raw.spacer(small: true))
        XCTAssertEqual(small.kind, .smallSpacer)
        XCTAssertEqual(small.label, "Small spacer")

        XCTAssertEqual(DockTile.spacer(.smallSpacer).kind, .smallSpacer)
        XCTAssertEqual(DockTile.spacer(.spacer).raw["tile-type"] as? String, "spacer-tile")
    }

    func testItemLabels() {
        XCTAssertEqual(DockTile(raw: Raw.app("Mail")).kind, .item)
        XCTAssertEqual(DockTile(raw: Raw.app("Mail")).label, "Mail")

        let url: [String: Any] = [
            "tile-type": "url-tile",
            "tile-data": ["label": "Example", "url": ["_CFURLString": "https://example.com", "_CFURLStringType": 15]],
        ]
        XCTAssertEqual(DockTile(raw: url).label, "Example")

        let unlabeled: [String: Any] = [
            "tile-type": "file-tile",
            "tile-data": ["file-data": ["_CFURLString": "file:///Applications/Some%20App.app/", "_CFURLStringType": 15]],
        ]
        XCTAssertEqual(DockTile(raw: unlabeled).label, "Some App")

        // Without a path, no icon: the preview draws a placeholder instead.
        let pathless = DockTile(raw: ["tile-type": "file-tile"])
        XCTAssertEqual(pathless.label, "Item")
        XCTAssertNil(pathless.icon)
    }

    func testIdentity() {
        // A file is identified by its path, whichever form the preferences give it in.
        XCTAssertEqual(DockTile.identity(of: Raw.app("Mail")), "file-tile|/Applications/Mail.app")
        let plainPath: [String: Any] = [
            "tile-type": "file-tile",
            "tile-data": ["file-data": ["_CFURLString": "/Applications/Mail.app", "_CFURLStringType": 0]],
        ]
        XCTAssertEqual(DockTile.identity(of: plainPath), DockTile.identity(of: Raw.app("Mail")))
        XCTAssertEqual(DockTile.identity(of: Raw.spacer()), "spacer-tile|")
        let url: [String: Any] = [
            "tile-type": "url-tile",
            "tile-data": ["label": "Example", "url": ["_CFURLString": "https://example.com"]],
        ]
        XCTAssertEqual(DockTile.identity(of: url), "url-tile|https://example.com")

        // Settings the Dock fills in on its own don't change the identity.
        var filledIn = Raw.app("Mail")
        filledIn["GUID"] = 1234
        XCTAssertEqual(DockTile.identity(of: filledIn), DockTile.identity(of: Raw.app("Mail")))
    }

    func testResized() throws {
        let spacer = DockTile(raw: Raw.spacer())
        let small = try XCTUnwrap(spacer.resized())
        XCTAssertEqual(small.kind, .smallSpacer)
        XCTAssertEqual(small.id, spacer.id)
        XCTAssertEqual(small.resized()?.kind, .spacer)
        XCTAssertNil(DockTile(raw: Raw.app("Mail")).resized())
    }
}
