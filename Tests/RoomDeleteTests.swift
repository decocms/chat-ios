import XCTest

@testable import Deco

/// "Apagar sala" (decocms/chat#1147): who sees it, what goes on the wire, what a yes and a no do to the home.
@MainActor
final class RoomDeleteTests: XCTestCase {
    override func tearDown() {
        StubProtocol.handler = nil
        StubProtocol.requests = []
        super.tearDown()
    }

    // MARK: Who sees it (web RoomMenu)

    func testOnlyTheOwnerSeesItAndNeverInADMOrGroup() {
        var room = Book(id: "room00000001", title: "Lançamento", updatedAt: 0)
        room.owner = "gui@deco.cx"
        XCTAssertTrue(room.deletable(by: "gui@deco.cx"), "the owner can't delete their room")
        XCTAssertFalse(room.deletable(by: "rafael@deco.cx"), "a member who isn't the owner can delete")
        XCTAssertFalse(room.deletable(by: nil), "shown before /api/me says who you are")

        var unowned = Book(id: "room00000002", title: "Sem dono", updatedAt: 0)
        XCTAssertFalse(unowned.deletable(by: "gui@deco.cx"), "a room with no owner on its row")
        unowned.owner = ""
        XCTAssertFalse(unowned.deletable(by: ""), "an empty owner matched an empty email")

        var dm = Book(id: "dm0123456789abcdef0123", title: "Rafael", updatedAt: 0, isDM: true)
        dm.owner = "gui@deco.cx"
        XCTAssertFalse(dm.deletable(by: "gui@deco.cx"), "a DM can be deleted")

        var group = Book(id: "grp0123456789", title: "Rafael, Valls", updatedAt: 0)
        group.isGroup = true
        group.owner = "gui@deco.cx"
        XCTAssertFalse(group.deletable(by: "gui@deco.cx"), "a group can be deleted")
    }

    /// The samples the UI tests draw: yours, someone else's, a DM and a group.
    func testSampleRoomsFollowTheRule() {
        let me = Me.sample
        let deletable = me.books.filter { $0.deletable(by: me.email) }.map(\.id)
        XCTAssertEqual(deletable, ["5eb8262ac56f"])
    }

    // MARK: The request

    func testDeleteIsADeleteOnTheRoomAsThePersonWithNoOrigin() async throws {
        StubProtocol.handler = { _ in (200, #"{"ok":true}"#) }
        try await api().deleteRoom("room00000001")
        let request = try XCTUnwrap(StubProtocol.requests.first)
        XCTAssertEqual(StubProtocol.requests.count, 1)
        XCTAssertEqual(request.httpMethod, "DELETE")
        XCTAssertEqual(request.url?.path, "/api/books/room00000001")
        XCTAssertEqual(request.url?.host, "chat.test")
        XCTAssertEqual(request.value(forHTTPHeaderField: "authorization"), "Bearer test-token")
        // The route refuses another site's Origin; a native request sends none.
        XCTAssertNil(request.value(forHTTPHeaderField: "origin"))
    }

    func testRefusalsCarryTheirStatus() async {
        StubProtocol.handler = { _ in (403, #"{"error":"Só o dono da sala pode apagar a sala."}"#) }
        do {
            try await api().deleteRoom("room00000001")
            XCTFail("a 403 passed as success")
        } catch {
            XCTAssertEqual(error as? APIError, APIError(status: 403, message: "Só o dono da sala pode apagar a sala."))
        }
    }

    // MARK: What the home does with the answer

    func testSuccessDropsTheRoomItsCacheAndDraftsEvenIfTheListDoesNotReload() async throws {
        let id = "room00000001"
        let model = try await loadedHome(roomID: id)
        LocalCache.write("room-\(id).json", Data("{}".utf8))
        Drafts.save(room: id, ["main": "rascunho"])
        // After the delete, /api/me fails: the room must leave the list on the delete's own answer.
        StubProtocol.handler = { request in request.httpMethod == "DELETE" ? (200, #"{"ok":true}"#) : (500, "") }

        let deleted = await model.delete(try XCTUnwrap(model.me?.books.first { $0.id == id }))

        XCTAssertTrue(deleted)
        XCTAssertNil(model.deleteError)
        XCTAssertEqual(model.me?.books.map(\.id), ["room00000002"], "the deleted room is still listed")
        XCTAssertNil(LocalCache.read("room-\(id).json"), "the room's disk cache outlived it")
        XCTAssertTrue(Drafts.load(room: id).isEmpty, "the room's drafts outlived it")
        XCTAssertTrue(StubProtocol.requests.contains { $0.httpMethod == "DELETE" && $0.url?.path == "/api/books/\(id)" })
        XCTAssertTrue(StubProtocol.requests.contains { $0.httpMethod == "GET" && $0.url?.path == "/api/me" },
                      "the list isn't read again after the delete")
    }

    func testARefusalKeepsTheRoomAndSaysWhy() async throws {
        let id = "room00000001"
        let model = try await loadedHome(roomID: id)
        LocalCache.write("room-\(id).json", Data("{}".utf8))
        StubProtocol.handler = { request in
            request.httpMethod == "DELETE" ? (403, #"{"error":"Only the room's owner can delete it."}"#) : (500, "")
        }

        let deleted = await model.delete(try XCTUnwrap(model.me?.books.first { $0.id == id }))

        XCTAssertFalse(deleted)
        XCTAssertEqual(model.deleteError, String(localized: "Só o dono da sala pode apagar a sala."))
        XCTAssertEqual(model.me?.books.map(\.id), [id, "room00000002"], "a refused delete dropped the room")
        XCTAssertNotNil(LocalCache.read("room-\(id).json"), "a refused delete wiped the room's cache")
        LocalCache.remove("room-\(id).json")
    }

    /// Before decocms/chat#1147 is deployed the server has no such route: a bare 404 (or 405), not "room not found".
    func testErrorLines() {
        let line = HomeModel.deleteMessage
        XCTAssertEqual(line(APIError(status: 403, message: "x")), String(localized: "Só o dono da sala pode apagar a sala."))
        XCTAssertEqual(line(APIError(status: 400, message: "x")), String(localized: "Uma conversa não pode ser apagada, só arquivada."))
        XCTAssertEqual(line(APIError(status: 404, message: "Sala não encontrada.")), String(localized: "Sala não encontrada."))
        XCTAssertEqual(line(APIError(status: 404, message: "HTTP 404")), String(localized: "Este servidor ainda não apaga salas."))
        XCTAssertEqual(line(APIError(status: 405, message: "HTTP 405")), String(localized: "Este servidor ainda não apaga salas."))
        XCTAssertEqual(line(APIError(status: 500, message: "HTTP 500")), String(localized: "Não deu pra apagar a sala. Tente de novo."))
        XCTAssertEqual(line(URLError(.notConnectedToInternet)), String(localized: "Não deu pra apagar a sala. Tente de novo."))
    }

    // MARK: Helpers

    private func api() -> ChatAPI {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [StubProtocol.self]
        return ChatAPI(origin: URL(string: "https://chat.test")!, token: { "test-token" },
                       session: URLSession(configuration: configuration))
    }

    /// A home whose /api/me lists `roomID` (yours) and one more room.
    private func loadedHome(roomID: String) async throws -> HomeModel {
        let me = """
        {"email":"gui@deco.cx","name":"Gui","books":[
          {"id":"\(roomID)","title":"Lançamento","updated_at":2,"owner":"gui@deco.cx","last_human_id":1,"last_agent_id":0,"read_id":1},
          {"id":"room00000002","title":"Outra","updated_at":1,"owner":"rafael@deco.cx","last_human_id":1,"last_agent_id":0,"read_id":1}]}
        """
        StubProtocol.handler = { request in request.url?.path == "/api/me" ? (200, me) : (404, "") }
        let model = HomeModel(api: api())
        await model.load()
        XCTAssertEqual(model.me?.books.map(\.id), [roomID, "room00000002"])
        StubProtocol.requests = []
        return model
    }
}

/// Answers every request of a session from `handler` and keeps what was asked.
final class StubProtocol: URLProtocol {
    nonisolated(unsafe) static var handler: ((URLRequest) -> (Int, String))?
    nonisolated(unsafe) static var requests: [URLRequest] = []

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        Self.requests.append(request)
        let (status, body) = Self.handler?(request) ?? (500, "")
        let response = HTTPURLResponse(url: request.url!, statusCode: status, httpVersion: "HTTP/1.1", headerFields: nil)!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: Data(body.utf8))
        client?.urlProtocolDidFinishLoading(self)
    }

    override func stopLoading() {}
}
