import Foundation

/// The last good copy of what the server said, on disk, so screens draw at once
/// on the next launch and refresh behind (home.instant-draw, navigation.room-cache).
/// Signing out wipes it: rooms must not outlive the session (auth.logout).
enum LocalCache {
    static var directory: URL {
        let base = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
        return base.appending(path: "deco-chat", directoryHint: .isDirectory)
    }

    static func read(_ name: String) -> Data? {
        try? Data(contentsOf: directory.appending(path: name))
    }

    static func write(_ name: String, _ data: Data) {
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try? data.write(to: directory.appending(path: name), options: [.atomic, .completeFileProtection])
    }

    static func remove(_ name: String) {
        try? FileManager.default.removeItem(at: directory.appending(path: name))
    }

    static func clear() {
        try? FileManager.default.removeItem(at: directory)
    }
}
