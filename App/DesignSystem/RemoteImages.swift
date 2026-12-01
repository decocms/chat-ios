import SwiftUI
import UIKit

/// Images that need the person's token (`/api/avatar/<email>?v=<version>`):
/// AsyncImage cannot send a header. Memory cache, and a minute of negative
/// cache so a person with no photo is not refetched on every row.
@MainActor
final class RemoteImages {
    static let shared = RemoteImages()

    private var origin: URL?
    private var token: (() async throws -> String)?
    private var cache: [String: UIImage] = [:]
    private var missing: [String: Date] = [:]
    private var inFlight: [String: Task<UIImage?, Never>] = [:]
    private let session = ChatOAuth.makeSession()

    func configure(origin: URL, token: @escaping () async throws -> String) {
        self.origin = origin
        self.token = token
    }

    func cached(_ path: String) -> UIImage? { cache[path] }

    func load(_ path: String) async -> UIImage? {
        if let image = cache[path] { return image }
        if let at = missing[path], Date().timeIntervalSince(at) < 60 { return nil }
        if let task = inFlight[path] { return await task.value }
        guard let origin, let token, !HomeModel.usesSampleData else { return nil }
        let task = Task<UIImage?, Never> {
            guard var components = URLComponents(url: origin, resolvingAgainstBaseURL: false) else { return nil }
            let parts = path.split(separator: "?", maxSplits: 1)
            components.percentEncodedPath = String(parts[0])
            components.percentEncodedQuery = parts.count > 1 ? String(parts[1]) : nil
            guard let url = components.url, let bearer = try? await token() else { return nil }
            var request = URLRequest(url: url)
            request.setValue("Bearer \(bearer)", forHTTPHeaderField: "authorization")
            guard let (data, response) = try? await session.data(for: request),
                  (response as? HTTPURLResponse)?.statusCode == 200 else { return nil }
            return UIImage(data: data)
        }
        inFlight[path] = task
        let image = await task.value
        inFlight[path] = nil
        if let image { cache[path] = image } else { missing[path] = Date() }
        return image
    }

    static func avatarPath(_ email: String, version: Double) -> String {
        let encoded = email.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed.subtracting(CharacterSet(charactersIn: "@+"))) ?? email
        return "/api/avatar/\(encoded)?v=\(Int(version))"
    }
}
