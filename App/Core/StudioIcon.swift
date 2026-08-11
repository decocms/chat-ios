import Foundation

/// Studio sends an icon in one of two forms, and both appear in real data:
/// a token like `icon://Globe01?color=sky`, or an https URL to an uploaded image.
enum StudioIcon: Hashable {
    case token(name: String, color: String?)
    case remote(URL)

    init?(raw: String) {
        guard let components = URLComponents(string: raw) else { return nil }

        if components.scheme == "icon" {
            // `icon://Globe01?color=sky` parses the name into the *host*, not the path.
            guard let name = components.host, !name.isEmpty else { return nil }
            let color = components.queryItems?.first { $0.name == "color" }?.value
            self = .token(name: name, color: color)
            return
        }

        guard components.scheme == "https" || components.scheme == "http",
              let url = components.url
        else { return nil }
        self = .remote(url)
    }
}
