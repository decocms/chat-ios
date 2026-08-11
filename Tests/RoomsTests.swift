import XCTest

@testable import Deco

final class RepoDecodingTests: XCTestCase {
    /// Verbatim from a live COLLECTION_VIRTUAL_MCP_LIST response, trimmed to the
    /// fields the app reads. Decoding is tested against the server's real shape
    /// rather than one invented to match the model.
    private let repoJSON = """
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

    private func decode(_ json: String) throws -> Repo {
        try JSONDecoder().decode(Repo.self, from: Data(json.utf8))
    }

    func testDecodesRepo() throws {
        let repo = try decode(repoJSON)
        XCTAssertEqual(repo.id, "vir_watbpRDty_KY24VgudDjl")
        XCTAssertEqual(repo.title, "deco-ios")
        XCTAssertEqual(repo.slug, "decocms/deco-ios")
    }

    /// A virtual MCP without a githubRepo is a plain agent, not a repo, so it has
    /// no slug to show.
    func testAgentWithoutRepositoryHasNoSlug() throws {
        let repo = try decode("""
        {"id": "vir_y0", "title": "Hackathon OS", "icon": "icon://Trophy01?color=lime",
         "metadata": {"instructions": null, "runtime": {"env": []}}}
        """)
        XCTAssertNil(repo.slug)
        XCTAssertNil(repo.repository)
    }

    func testMissingMetadataDecodesRatherThanThrowing() throws {
        let repo = try decode(#"{"id": "vir_x", "title": "Bare"}"#)
        XCTAssertNil(repo.slug)
        XCTAssertNil(repo.icon)
    }

    /// Studio has rows with a null title in real data, so this must not throw.
    func testNullTitleFallsBack() throws {
        XCTAssertEqual(try decode(#"{"id": "vir_x", "title": null}"#).title, "Untitled")
    }
}

final class RoomOrderingTests: XCTestCase {
    private func room(_ branch: String) -> Room {
        Room(repoID: "r", branch: branch, summary: nil, openTasks: 0, needsAttention: false)
    }

    /// main is a repo's first room, wherever it arrives in the payload.
    func testDefaultBranchSortsFirst() {
        let ordered = [room("zeta"), room("alpha"), room("main")].inRoomOrder()
        XCTAssertEqual(ordered.map(\.branch), ["main", "alpha", "zeta"])
    }

    func testRemainingRoomsAreAlphabetical() {
        let ordered = [room("fix/b"), room("feat/a"), room("main")].inRoomOrder()
        XCTAssertEqual(ordered.map(\.branch), ["main", "feat/a", "fix/b"])
    }

    func testOrderingIsStableWhenThereIsNoDefaultBranch() {
        let ordered = [room("beta"), room("alpha")].inRoomOrder()
        XCTAssertEqual(ordered.map(\.branch), ["alpha", "beta"])
    }

    func testOnlyTheDefaultBranchIsTheFirstRoom() {
        XCTAssertTrue(room("main").isDefault)
        XCTAssertFalse(room("mainline").isDefault)
        XCTAssertFalse(room("feature/main").isDefault)
    }

    /// Room ids must be unique per repo and survive a refetch, so they are derived
    /// from repo and branch rather than from list position.
    func testIdentityCombinesRepoAndBranch() {
        XCTAssertEqual(room("feat/x").id, "r#feat/x")
        XCTAssertNotEqual(
            Room(repoID: "a", branch: "main", summary: nil, openTasks: 0, needsAttention: false).id,
            Room(repoID: "b", branch: "main", summary: nil, openTasks: 0, needsAttention: false).id
        )
    }
}

final class StudioIconTests: XCTestCase {
    func testParsesIconToken() {
        guard case let .token(name, color) = StudioIcon(raw: "icon://Globe01?color=sky") else {
            return XCTFail("expected a token icon")
        }
        // The name lands in the URL *host*, not the path — the easy thing to get
        // wrong here, and it silently yields an empty name if you read .path.
        XCTAssertEqual(name, "Globe01")
        XCTAssertEqual(color, "sky")
    }

    func testParsesTokenWithoutColor() {
        guard case let .token(name, color) = StudioIcon(raw: "icon://Zap") else {
            return XCTFail("expected a token icon")
        }
        XCTAssertEqual(name, "Zap")
        XCTAssertNil(color)
    }

    /// The other form that shows up in real data: an uploaded image.
    func testParsesRemoteImageURL() {
        let raw = "https://studio.decocms.com/api/deco-studio/files/connection-icons/09368c.jpg"
        guard case let .remote(url) = StudioIcon(raw: raw) else {
            return XCTFail("expected a remote icon")
        }
        XCTAssertEqual(url.absoluteString, raw)
    }

    func testRejectsUnknownSchemeSoTheViewCanFallBack() {
        XCTAssertNil(StudioIcon(raw: "data:image/png;base64,AAAA"))
        XCTAssertNil(StudioIcon(raw: ""))
    }
}
