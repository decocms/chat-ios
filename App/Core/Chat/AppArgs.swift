import CoreFoundation
import Foundation

/// Default arguments of an MCP app (apps.default-args, web shared/appArgs.ts): a URL query after the tool in a doc
/// marker or an app link (`[[app:<connection>/<tool>?org=acme&site=shop]]`, `#app:<connection>/<tool>?org=acme`). They
/// become the input of the app's opening tool call.
enum AppArgs {
    static let max = 1000
    private static let maxKeys = 20
    private static let maxValue = 500

    /// Parses `a=1&b=x%20y` (with or without a leading `?`). nil = not legal args; [:] = none.
    static func parse(_ query: String) -> [String: String]? {
        let text = query.hasPrefix("?") ? String(query.dropFirst()) : query
        if text.isEmpty { return [:] }
        if text.count > max || text.unicodeScalars.contains(where: { $0.properties.isWhitespace || $0.value < 0x20 || $0.value == 0x7F || "|]#".unicodeScalars.contains($0) }) {
            return nil
        }
        let parts = text.split(separator: "&", omittingEmptySubsequences: false)
        if parts.count > maxKeys { return nil }
        var args: [String: String] = [:]
        for part in parts {
            guard let at = part.firstIndex(of: "="), at != part.startIndex,
                  let name = String(part[..<at]).removingPercentEncoding,
                  let value = String(part[part.index(after: at)...]).replacingOccurrences(of: "+", with: " ").removingPercentEncoding,
                  name.wholeMatch(of: /[A-Za-z_][\w.-]{0,63}/) != nil, name != "__proto__", value.count <= maxValue,
                  !value.unicodeScalars.contains(where: { $0.value < 0x20 || $0.value == 0x7F }), args[name] == nil
            else { return nil }
            args[name] = value
        }
        return args
    }

    /// encodeURIComponent's unreserved set.
    private static let unreserved = CharacterSet(charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-_.!~*'()")

    /// The canonical query (without `?`), "" when there are none. Keys in order, so the same args read the same.
    static func format(_ args: [String: String]) -> String {
        args.sorted { $0.key < $1.key }.map { key, value in
            "\(key.addingPercentEncoding(withAllowedCharacters: unreserved) ?? key)=\(value.addingPercentEncoding(withAllowedCharacters: unreserved) ?? value)"
        }.joined(separator: "&")
    }

    /// Keeps only the keys the tool's inputSchema declares (all, when it declares no properties), typed as it says.
    static func input(_ args: [String: String], schema: Any?) -> [String: Any] {
        let properties = (schema as? [String: Any])?["properties"] as? [String: Any]
        var input: [String: Any] = [:]
        for (name, value) in args {
            if let properties, properties[name] == nil { continue }
            let type = (properties?[name] as? [String: Any])?["type"] as? String
            if type == "number" || type == "integer", !value.trimmingCharacters(in: .whitespaces).isEmpty, let number = Double(value), number.isFinite {
                input[name] = number
            } else if type == "boolean", value == "true" || value == "false" {
                input[name] = value == "true"
            } else {
                input[name] = value
            }
        }
        return input
    }
}

/// MCP Apps expects an object in `hostContext.toolInfo.tool`. Older servers can omit the descriptor.
enum AppToolInfo {
    static func connection(name: String, title: String, descriptor: [String: Any]?) -> [String: Any] {
        if let descriptor,
           let toolName = descriptor["name"] as? String, !toolName.isEmpty,
           let schema = descriptor["inputSchema"] as? [String: Any], schema["type"] as? String == "object",
           schema["properties"] == nil || schema["properties"] is [String: [String: Any]],
           schema["required"] == nil || schema["required"] is [String],
           descriptor["title"] == nil || descriptor["title"] is String,
           descriptor["description"] == nil || descriptor["description"] is String,
           descriptor["_meta"] == nil || descriptor["_meta"] is [String: Any],
           validAnnotations(descriptor["annotations"]) {
            return descriptor
        }
        return ["name": name, "title": title.isEmpty ? name : title, "inputSchema": ["type": "object"]]
    }

    // The Web SDK requires its known annotation fields to have the right type. Keep extension fields intact.
    private static func validAnnotations(_ value: Any?) -> Bool {
        guard let value else { return true }
        guard let annotations = value as? [String: Any],
              annotations["title"] == nil || annotations["title"] is String else { return false }
        let hints = ["readOnlyHint", "destructiveHint", "idempotentHint", "openWorldHint"]
        return hints.allSatisfy { key in
            guard let hint = annotations[key] else { return true }
            // JSONSerialization bridges booleans and numbers to NSNumber. The SDK rejects numeric hints.
            guard let number = hint as? NSNumber else { return false }
            return CFGetTypeID(number) == CFBooleanGetTypeID()
        }
    }
}

/// A doc's app marker (web documents/appMarkers.ts): `[[app:<connection>/<tool>?a=b|m]]` alone in its paragraph, with
/// optional default args and a size P, M or G (M when absent).
struct DocAppMarker: Equatable {
    let connection: String
    let tool: String
    var args: [String: String] = [:]
    var size: String = "m"
    /// Its place among the doc's markers (the n-th), so a resize rewrites the right one.
    var occurrence = 0

    static func parse(_ line: String) -> DocAppMarker? {
        guard let found = line.trimmingCharacters(in: .whitespaces)
            .wholeMatch(of: /(?i)\[\[app:([\w-]+)\/([\w.-]+)(?:\?([^\s|\]]{1,1000}))?(?:\|([pmg]))?\]\]/),
            let args = found.3.map({ AppArgs.parse(String($0)) }) ?? [:]
        else { return nil }
        return DocAppMarker(connection: String(found.1), tool: String(found.2), args: args,
                            size: found.4.map { $0.lowercased() } ?? "m")
    }

    /// The doc with this marker's size rewritten (web resizeDocumentApp); nil when the doc no longer has it as read.
    func resized(in source: String, to size: String) -> String? {
        var lines = source.components(separatedBy: "\n")
        var seen = 0
        for (index, line) in lines.enumerated() {
            guard let marker = DocAppMarker.parse(line) else { continue }
            defer { seen += 1 }
            guard seen == occurrence else { continue }
            guard marker.connection == connection, marker.tool == tool, marker.args == args, marker.size == self.size else { return nil }
            lines[index] = line.replacing(/(?i)(?:\|[pmg])?\]\](?=\s*$)/, with: "|\(size)]]")
            return lines.joined(separator: "\n")
        }
        return nil
    }
}
