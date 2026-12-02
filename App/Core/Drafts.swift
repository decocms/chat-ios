import Foundation

/// composer.drafts on disk: each room's drafts, thread → text, in the app's
/// defaults, so leaving the room or closing the app brings them back. Cleared
/// on sign-out. Web draftStore.ts; Android Drafts.kt.
// ponytail: one defaults key per room, no global cap; add Android's 64-draft prune if it ever grows.
enum Drafts {
    private static let prefix = "drafts."

    static func load(room: String) -> [String: String] {
        UserDefaults.standard.dictionary(forKey: prefix + room) as? [String: String] ?? [:]
    }

    static func save(room: String, _ drafts: [String: String]) {
        let kept = drafts.filter { !$0.value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
        if kept.isEmpty { UserDefaults.standard.removeObject(forKey: prefix + room) }
        else { UserDefaults.standard.set(kept, forKey: prefix + room) }
    }

    static func clearAll() {
        for key in UserDefaults.standard.dictionaryRepresentation().keys where key.hasPrefix(prefix) {
            UserDefaults.standard.removeObject(forKey: key)
        }
    }
}
