import Foundation

/// What a pin's row shows and what it opens (web features/pins/model.ts resolvePin, pinFileDetail): a link is its title
/// or host with host+path under it (a GitHub mark for github.com), a live pin "Ao vivo · <host>", a file its name with
/// "PDF · 2.1 MB", an app its title or tool; one that no longer resolves says why.
struct PinTarget: Equatable {
    enum Kind: Equatable { case link, live, file, app, unavailable }
    let kind: Kind
    let label: String
    var detail: String?
    /// A github.com link: the branch mark instead of the globe.
    var github = false

    /// web normalizePinLink: http(s) only, a bare host gets https, nothing over 2000 or with control characters.
    static func normalizeLink(_ value: String) -> URL? {
        let text = value.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, text.count <= 2000, !text.unicodeScalars.contains(where: { $0.value < 0x20 || $0.value == 0x7F }) else { return nil }
        let withScheme = text.range(of: #"^[a-z]+://"#, options: [.regularExpression, .caseInsensitive]) != nil ? text : "https://" + text
        guard let url = URL(string: withScheme), let scheme = url.scheme?.lowercased(), scheme == "http" || scheme == "https",
              url.host != nil else { return nil }
        return url
    }

    /// web panels.ts kb.
    static func kb(_ n: Double) -> String {
        n > 1e6 ? String(format: "%.1f MB", n / 1e6) : "\(max(1, Int((n / 1e3).rounded()))) KB"
    }

    /// web pinFileDetail: "PDF · 2.1 MB", the extension (or MIME subtype) and the size.
    static func fileDetail(name: String, type: String, size: Double) -> String {
        let ext = name.range(of: #"\.([a-z0-9]{1,8})$"#, options: [.regularExpression, .caseInsensitive]).map { String(name[$0].dropFirst()) }
        let subtype = type.range(of: #"^[\w.+-]+/([\w-]{1,12})$"#, options: .regularExpression)
            .flatMap { _ in type.split(separator: "/").last.map(String.init) }
        let kind = (ext ?? subtype ?? "").uppercased()
        return [kind, size.isFinite && size >= 0 ? kb(size) : ""].filter { !$0.isEmpty }.joined(separator: " · ")
    }

    static func of(_ pin: Pin, files: [Attachment]) -> PinTarget {
        let title = pin.title.flatMap { $0.isEmpty ? nil : $0 }
        switch pin.kind {
        case "link":
            guard let url = normalizeLink(pin.ref), let rawHost = url.host else {
                return PinTarget(kind: .unavailable, label: title ?? pin.ref, detail: String(localized: "Link inválido"))
            }
            let host = rawHost.replacingOccurrences(of: #"^www\."#, with: "", options: .regularExpression)
            let path = url.path.replacingOccurrences(of: #"/+$"#, with: "", options: .regularExpression)
            return PinTarget(kind: .link, label: title ?? host, detail: host + path,
                             github: host == "github.com" || host.hasSuffix(".github.com"))
        case "live":
            guard let url = normalizeLink(pin.ref), let rawHost = url.host else {
                return PinTarget(kind: .unavailable, label: title ?? pin.ref, detail: String(localized: "Link inválido"))
            }
            let host = rawHost.replacingOccurrences(of: #"^www\."#, with: "", options: .regularExpression) + (url.port.map { ":\($0)" } ?? "")
            return PinTarget(kind: .live, label: title ?? host, detail: String(localized: "Ao vivo · \(host)"))
        case "file":
            if let file = files.first(where: { $0.id == pin.ref }) {
                return PinTarget(kind: .file, label: title ?? file.name, detail: fileDetail(name: file.name, type: file.type, size: file.size))
            }
            return PinTarget(kind: .file, label: title ?? pin.ref)
        case "app":
            let tool = pin.ref.split(separator: "?", maxSplits: 1).first.map(String.init)?.split(separator: "/").last.map(String.init)
            return PinTarget(kind: .app, label: title ?? tool ?? pin.ref)
        default:
            return PinTarget(kind: .unavailable, label: title ?? pin.ref, detail: String(localized: "Item indisponível"))
        }
    }
}
