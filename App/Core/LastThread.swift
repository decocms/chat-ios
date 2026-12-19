import Foundation

/// navigation.resume-thread (web navigation/recent.ts `visits.last`, application/services.ts `resumeRoom`): the thread
/// you last had open in each room, on this device. Opening a room by itself (the home, its lists, search) goes back to
/// it; a link to a thread, a message, a file or a pane goes where it says. Cleared on sign-out, so it is per account.
enum LastThread {
    private static let prefix = "lastThread."

    static func get(room: String) -> String? {
        UserDefaults.standard.string(forKey: prefix + room)
    }

    /// Main is the default: remembering it is forgetting the thread.
    static func set(room: String, _ thread: String) {
        if thread == RoomModel.main { UserDefaults.standard.removeObject(forKey: prefix + room) }
        else { UserDefaults.standard.set(thread, forKey: prefix + room) }
    }

    static func clearAll() {
        for key in UserDefaults.standard.dictionaryRepresentation().keys where key.hasPrefix(prefix) {
            UserDefaults.standard.removeObject(forKey: key)
        }
    }
}
