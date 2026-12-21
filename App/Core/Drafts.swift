import Foundation
import SwiftUI

/// composer.drafts on disk: each room's drafts, thread → text, in the app's
/// defaults, so leaving the room or closing the app brings them back. Cleared
/// on sign-out. Web draftStore.ts; Android Drafts.kt.
// ponytail: one defaults key per room, no global cap; add Android's 64-draft prune if it ever grows.
enum Drafts {
    private static let prefix = "drafts."

    static func load(room: String) -> [String: String] {
        UserDefaults.standard.dictionary(forKey: prefix + room) as? [String: String] ?? [:]
    }

    @MainActor static func save(room: String, _ drafts: [String: String]) {
        let kept = drafts.filter { !$0.value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
        if kept.isEmpty { UserDefaults.standard.removeObject(forKey: prefix + room) }
        else { UserDefaults.standard.set(kept, forKey: prefix + room) }
        DraftChanges.shared.saved(room: room, kept)
    }

    /// room-sidebar.draft-row: the line a row outside the room shows for its thread's draft (Pra você), read from
    /// memory and redrawn when that draft changes (DraftChanges), not from the defaults on every redraw.
    @MainActor static func line(room: String, thread: String) -> String? {
        line(DraftChanges.shared.drafts(room: room)[thread])
    }

    /// room-sidebar.draft-row: the thread's unsent draft on this device, on one line (web InboxRow `oneLine`), or nil.
    static func line(_ text: String?) -> String? {
        guard let text else { return nil }
        let line = text.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        return line.isEmpty ? nil : line
    }

    @MainActor static func clearAll() {
        for key in UserDefaults.standard.dictionaryRepresentation().keys where key.hasPrefix(prefix) {
            UserDefaults.standard.removeObject(forKey: key)
        }
        DraftChanges.shared.cleared()
    }
}

/// The drafts as views outside their room read them: each room's, loaded once and kept in step with every save, and a
/// version that changes with them, so a view that read a draft redraws when it changes (web drafts.unsent store).
@MainActor
@Observable
final class DraftChanges {
    static let shared = DraftChanges()
    private var version = 0
    @ObservationIgnored private var rooms: [String: [String: String]] = [:]

    func drafts(room: String) -> [String: String] {
        _ = version
        if let known = rooms[room] { return known }
        let loaded = Drafts.load(room: room)
        rooms[room] = loaded
        return loaded
    }

    fileprivate func saved(room: String, _ kept: [String: String]) {
        guard rooms[room] != kept else { return }
        rooms[room] = kept
        version += 1
    }

    fileprivate func cleared() {
        rooms = [:]
        version += 1
    }
}

extension Text {
    /// room-sidebar.draft-row (web InboxRow.svelte `data-inbox-draft`): a pencil and "Rascunho:" in the warning color,
    /// then the draft's line, in the place of the row's preview.
    static func draft(_ line: String) -> Text {
        Text(Image(systemName: "pencil")).foregroundColor(Theme.warning)
            + Text(verbatim: " ")
            + Text("Rascunho").fontWeight(.medium).foregroundColor(Theme.warning)
            + Text(verbatim: ": ").fontWeight(.medium).foregroundColor(Theme.warning)
            + Text(verbatim: line)
    }
}
