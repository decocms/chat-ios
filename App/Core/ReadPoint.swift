import Foundation

/// Your read point in a room: the one source of the "N mensagens não lidas" line (web shared/state/select.ts
/// `readPoint` and state/index.ts `opened` / `openedReadPoint`, decocms/chat#1537). It is /api/me's `read_id`, or a
/// read here a moment ago when that one is further: /api/me can come back late, and the line must not come back over
/// lines you already read. The room's socket receipt is not a source: it moves as the socket opens, racing the room's
/// first state, so it can already hold this open's read and the line would not show.
struct ReadPoints {
    /// Per room, the newest line you read here, over /api/me's `read_id` until it catches up.
    private(set) var reads: [String: Int] = [:]

    /// You read the room up to `id` (any of its threads: the room's read point covers them all, web intents.ts `read`).
    mutating func read(room: String, upTo id: Int) {
        guard id > 0 else { return }
        reads[room] = max(reads[room] ?? 0, id)
    }

    /// The room's read point: /api/me's `read_id` (`server`, 0 or nil when the account does not know it yet) or your
    /// read here, the further one. Nil: nobody knows it, so the room opens at its newest line. Taken once as the room
    /// opens, before that open reads anything: a read a moment ago counts, this open's own read does not hide the line.
    func point(room: String, server: Int?) -> Int? {
        let point = max(server ?? 0, reads[room] ?? 0)
        return point > 0 ? point : nil
    }
}
