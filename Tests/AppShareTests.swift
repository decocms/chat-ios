import XCTest
@testable import Deco

final class AppShareTests: XCTestCase {
    func testOnlyRoomHTMLAppsCanBeShared() {
        XCTAssertEqual(AppShareLink.appName("apps/retro-2026.html", type: "text/html"), "retro-2026")
        XCTAssertNil(AppShareLink.appName("retro-2026.html", type: "text/html"))
        XCTAssertNil(AppShareLink.appName("apps/retro-2026.html", type: "application/octet-stream"))
        XCTAssertNil(AppShareLink.appName("apps/folder/retro-2026.html", type: "text/html"))
        XCTAssertNil(AppShareLink.appName("apps/\(String(repeating: "a", count: 61)).html", type: "text/html"))
    }

    func testShareRoutesUseSessionAndServerLink() async throws {
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [ShareURLProtocol.self]
        let api = ChatAPI(origin: URL(string: "https://share.example.invalid")!, token: { "person-token" },
                          session: URLSession(configuration: config))
        let book = "ch0123456789abcdef0123"
        let file = "0123456789abcdef"
        let token = String(repeating: "s", count: 43)
        let url = "https://share.example.invalid/s/\(token)"

        ShareURLProtocol.respond = { request in
            XCTAssertEqual(request.value(forHTTPHeaderField: "authorization"), "Bearer person-token")
            let requestURL = try XCTUnwrap(request.url)
            switch request.httpMethod {
            case "GET":
                XCTAssertEqual(requestURL.path, "/api/share")
                let query = URLComponents(url: requestURL, resolvingAgainstBaseURL: false)?.queryItems
                XCTAssertEqual(query, [URLQueryItem(name: "book", value: book), URLQueryItem(name: "fid", value: file)])
                return Data(#"{"link":null}"#.utf8)
            case "POST":
                XCTAssertEqual(requestURL.path, "/api/share")
                XCTAssertEqual(request.value(forHTTPHeaderField: "content-type"), "application/json")
                return try JSONEncoder().encode(["token": token, "url": url])
            case "DELETE":
                XCTAssertEqual(requestURL.path, "/api/share/\(token)")
                return Data(#"{"ok":true}"#.utf8)
            default:
                XCTFail("Unexpected request method")
                throw URLError(.unsupportedURL)
            }
        }
        defer { ShareURLProtocol.respond = nil }

        let privateLink = try await api.appShare(book, file)
        XCTAssertNil(privateLink)
        let publicLink = try await api.publishAppShare(book, file)
        XCTAssertEqual(publicLink, AppShareLink(url: url, token: token))
        try await api.revokeAppShare(publicLink.token)
    }
}

private final class ShareURLProtocol: URLProtocol {
    static var respond: ((URLRequest) throws -> Data)?

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        do {
            guard let url = request.url, let respond = Self.respond else { throw URLError(.badURL) }
            let body = try respond(request)
            let response = HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil)!
            client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
            client?.urlProtocol(self, didLoad: body)
            client?.urlProtocolDidFinishLoading(self)
        } catch {
            client?.urlProtocol(self, didFailWithError: error)
        }
    }

    override func stopLoading() {}
}
