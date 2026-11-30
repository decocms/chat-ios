import Foundation

/// deco.chat's REST side, as the person (Bearer with scope `person`).
struct ChatAPI {
    let origin: URL
    let token: () async throws -> String
    var session: URLSession = ChatOAuth.makeSession()

    func me() async throws -> Me {
        var request = URLRequest(url: origin.appending(path: "/api/me"))
        request.setValue("Bearer \(try await token())", forHTTPHeaderField: "authorization")
        request.setValue("application/json", forHTTPHeaderField: "accept")
        let (data, response) = try await session.data(for: request)
        try ChatOAuth.checkOK(response, data, step: "/api/me")
        return try JSONDecoder().decode(Me.self, from: data)
    }
}
