import SwiftUI
import UIKit

/// Images that need the person's token (`/api/avatar/<email>?v=<version>`, `/api/books/<id>/icon?v=<version>`):
/// AsyncImage cannot send a header. Memory cache, and the failures' rules (ImageFailures): a 403 or 404 is never
/// asked again for the same path (a person with no photo is not refetched on every row), any other failure is asked
/// again after a minute or as soon as the app is back (`retryFailed`).
@MainActor
@Observable
final class RemoteImages {
    static let shared = RemoteImages()

    /// Bumped when the failures are forgotten (`retryFailed`): a picture on screen that did not load keys its load on
    /// it, so it asks again.
    private(set) var generation = 0
    @ObservationIgnored private var origin: URL?
    @ObservationIgnored private var token: (() async throws -> String)?
    @ObservationIgnored private var cache: [String: UIImage] = [:]
    @ObservationIgnored private var failures = ImageFailures()
    @ObservationIgnored private var inFlight: [String: Task<(UIImage?, Int?), Never>] = [:]
    @ObservationIgnored private let session = ChatOAuth.makeSession()

    func configure(origin: URL, token: @escaping () async throws -> String) {
        self.origin = origin
        self.token = token
    }

    func cached(_ path: String) -> UIImage? { cache[path] }

    /// A picture you have in hand for the path (a room icon just saved here): drawn at once, without a round trip.
    func remember(_ path: String, _ image: UIImage) {
        cache[path] = image
        failures.loaded(path)
    }

    /// The app is back (the person's socket reconnected, the app came to the foreground): the pictures that failed for
    /// a moment are asked again; a 403 or 404 stays.
    func retryFailed() {
        if failures.retry() { generation += 1 }
    }

    func load(_ path: String) async -> UIImage? {
        if let image = cache[path] { return image }
        // The UI tests' room icon: no server to ask, so a plain blue picture stands for it.
        if HomeModel.usesSampleData, ProcessInfo.processInfo.environment["DECO_SAMPLE_ICONS"] != nil, path.hasPrefix("/api/books/") {
            return UIGraphicsImageRenderer(size: CGSize(width: 8, height: 8)).image { context in
                UIColor(red: 0, green: 0, blue: 1, alpha: 1).setFill()
                context.fill(CGRect(x: 0, y: 0, width: 8, height: 8))
            }
        }
        if failures.blocks(path, now: Date()) { return nil }
        if let task = inFlight[path] { return await task.value.0 }
        guard let origin, let token, !HomeModel.usesSampleData else { return nil }
        let task = Task<(UIImage?, Int?), Never> {
            guard var components = URLComponents(url: origin, resolvingAgainstBaseURL: false) else { return (nil, nil) }
            let parts = path.split(separator: "?", maxSplits: 1)
            components.percentEncodedPath = String(parts[0])
            components.percentEncodedQuery = parts.count > 1 ? String(parts[1]) : nil
            guard let url = components.url, let bearer = try? await token() else { return (nil, nil) }
            var request = URLRequest(url: url)
            request.setValue("Bearer \(bearer)", forHTTPHeaderField: "authorization")
            guard let (data, response) = try? await session.data(for: request) else { return (nil, nil) }
            let status = (response as? HTTPURLResponse)?.statusCode
            guard status == 200 else { return (nil, status) }
            return (UIImage(data: data), status)
        }
        inFlight[path] = task
        let (image, status) = await task.value
        inFlight[path] = nil
        if let image { cache[path] = image; failures.loaded(path) } else { failures.failed(path, status: status, now: Date()) }
        return image
    }

    static func avatarPath(_ email: String, version: Double) -> String {
        let encoded = email.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed.subtracting(CharacterSet(charactersIn: "@+"))) ?? email
        return "/api/avatar/\(encoded)?v=\(Int(version))"
    }
}
