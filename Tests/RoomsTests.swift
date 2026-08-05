import XCTest

@testable import Deco

final class RoomDecodingTests: XCTestCase {
    /// Verbatim from a live COLLECTION_VIRTUAL_MCP_LIST response, trimmed to the
    /// fields the app reads. Decoding is tested against the server's real shape
    /// rather than one invented to match the model.
    private let repoRoomJSON = """
    {
      "id": "vir_watbpRDty_KY24VgudDjl",
      "title": "deco-ios",
      "icon": "icon://Globe01?color=sky",
      "pinned": false,
      "status": "active",
      "metadata": {
        "instructions": null,
        "githubRepo": {
          "url": "https://github.com/decocms/deco-ios",
          "owner": "decocms",
          "name": "deco-ios",
          "installationId": 120173638,
          "connectionId": "conn_TDbbvJkSRxwtsJ4z2HRf_"
        }
      }
    }
    """

    private func decode(_ json: String) throws -> Room {
        try JSONDecoder().decode(Room.self, from: Data(json.utf8))
    }

    func testDecodesRepoRoom() throws {
        let room = try decode(repoRoomJSON)
        XCTAssertEqual(room.id, "vir_watbpRDty_KY24VgudDjl")
        XCTAssertEqual(room.title, "deco-ios")
        XCTAssertTrue(room.isRepo)
        XCTAssertEqual(room.repository?.slug, "decocms/deco-ios")
        XCTAssertEqual(room.subtitle, "decocms/deco-ios")
    }

    func testAgentWithoutRepositoryIsNotARepoRoom() throws {
        let room = try decode("""
        {"id": "vir_y0", "title": "Hackathon OS", "icon": "icon://Trophy01?color=lime",
         "metadata": {"instructions": null, "runtime": {"env": []}}}
        """)
        XCTAssertFalse(room.isRepo)
        XCTAssertNil(room.repository)
        XCTAssertNil(room.subtitle)
    }

    func testMissingMetadataDecodesRatherThanThrowing() throws {
        let room = try decode(#"{"id": "vir_x", "title": "Bare"}"#)
        XCTAssertFalse(room.isRepo)
        XCTAssertNil(room.icon)
        XCTAssertFalse(room.pinned)
    }

    /// Studio has rooms with a null title in real data, so this must not throw.
    func testNullTitleFallsBack() throws {
        let room = try decode(#"{"id": "vir_x", "title": null}"#)
        XCTAssertEqual(room.title, "Untitled")
    }
}

final class RoomIconTests: XCTestCase {
    func testParsesIconToken() {
        guard case let .token(name, color) = RoomIcon(raw: "icon://Globe01?color=sky") else {
            return XCTFail("expected a token icon")
        }
        // The name lands in the URL *host*, not the path — the easy thing to get
        // wrong here, and it silently yields an empty name if you read .path.
        XCTAssertEqual(name, "Globe01")
        XCTAssertEqual(color, "sky")
    }

    func testParsesTokenWithoutColor() {
        guard case let .token(name, color) = RoomIcon(raw: "icon://Zap") else {
            return XCTFail("expected a token icon")
        }
        XCTAssertEqual(name, "Zap")
        XCTAssertNil(color)
    }

    /// The other form that shows up in real data: an uploaded image.
    func testParsesRemoteImageURL() {
        let raw = "https://studio.decocms.com/api/deco-studio/files/connection-icons/09368c.jpg"
        guard case let .remote(url) = RoomIcon(raw: raw) else {
            return XCTFail("expected a remote icon")
        }
        XCTAssertEqual(url.absoluteString, raw)
    }

    func testRejectsUnknownSchemeSoTheViewCanFallBack() {
        XCTAssertNil(RoomIcon(raw: "data:image/png;base64,AAAA"))
        XCTAssertNil(RoomIcon(raw: ""))
    }
}
