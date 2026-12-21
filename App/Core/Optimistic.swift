import Foundation

/// system.unconfirmed, the pure half (web features/optimistic/index.ts): every change drawn before the room answers is
/// classified once, `ok` (done), `refused` (surely not done) or `lost` (maybe done: no answer, a dropped socket).
/// `refused` rolls back at once and says so; `ok` and `lost` stay drawn until the room's copy shows them, with
/// `confirmSeconds` only as a backstop.
enum Optimistic {
    enum Outcome: Equatable { case ok, refused, lost }

    /// How long an answered (or lost) change stays drawn without the room's copy confirming it (web CONFIRM_MS,
    /// shared/sendMetrics.ts).
    static let confirmSeconds: Double = 10

    /// Reasons that say the answer was lost, not that the change was refused: it may have run (web `LOST`, plus the
    /// socket's own "desconectado" when it drops with commands in flight).
    static let lostReasons: Set<String> = ["timeout", "disconnected", "server error", "unconfirmed", "network", "failed",
                                           "desconectado"]

    /// The one classification (web `classify`): nil is ok; not sent at all (offline) or a reason the room gave is
    /// refused; anything else (no answer in time, a drop, a transport error) is lost.
    static func classify(_ error: Error?) -> Outcome {
        guard let error else { return .ok }
        switch error as? SocketError {
        case .offline: return .refused
        case .unconfirmed: return .lost
        case let .refused(reason, _): return lostReasons.contains(reason) ? .lost : .refused
        case nil:
            if let url = error as? URLError, url.code == .notConnectedToInternet { return .refused }
            return .lost
        }
    }

    /// One action at a time with a phase on screen (web `createAction`): `pending` while it goes; refused is `error`;
    /// lost, or answered without the room's copy showing it in `confirmSeconds`, is `unconfirmed`, which keeps it busy
    /// until the person says they reviewed the current state (`review = true`).
    enum Phase: Equatable { case idle, pending, error, unconfirmed }

    /// A refused change's error as the room gave it (web MutationStatus.svelte `$status.error`).
    static func reason(_ error: Error) -> String {
        if case let .refused(reason, _) = error as? SocketError { return reason }
        return error.localizedDescription
    }

    /// Fixados (web pins/session.ts + PinnedItems.svelte `issueTitle`): what a pin change that did not go says.
    static func pinIssue(_ error: Error) -> String {
        switch error as? SocketError {
        case .offline: return String(localized: "Sem conexão. Seu rascunho foi mantido.")
        case .unconfirmed: return String(localized: "Ainda não recebi confirmação. Confira os fixados antes de tentar de novo.")
        case let .refused(reason, _) where lostReasons.contains(reason):
            return String(localized: "Ainda não recebi confirmação. Confira os fixados antes de tentar de novo.")
        case .refused: return String(localized: "Não deu pra atualizar os fixados. Tente de novo.")
        case nil: return String(localized: "Não deu pra enviar agora. Tente de novo.")
        }
    }
}

/// Optimistic reactions (web features/chat/optimisticReactions.ts): a tap changes your reaction at once. The room's
/// `react` is a toggle, so taps on one chip coalesce: one toggle is in flight per chip, and when it is answered ok
/// another goes only if you changed your mind meanwhile (the last tap wins). A refused one rolls back and the chip
/// shakes; an answered (or lost) one stays drawn until the room's copy shows it, or `Optimistic.confirmSeconds`.
struct ReactionOverlay {
    typealias Reactions = [String: [String]]

    struct Key: Hashable {
        let id: Int
        let emoji: String
    }

    private struct Draw {
        let key: Key
        var want: Bool
        let seq: Int
        /// Answered ok or lost: it goes once the room's copy confirms it.
        var acked = false
    }

    private struct Line {
        /// The room's state of this chip as far as this phone's answered toggles say.
        var base: Bool
        var inflight: Int?
        /// Your last tap.
        var want: Bool
    }

    /// Oldest first.
    private var draws: [Draw] = []
    private var lines: [Key: Line] = [:]
    /// The last toggle answered ok of each chip: one answered later makes older draws obsolete.
    private var answered: [Key: Int] = [:]
    /// The room's copy of each message with a draw over it.
    private var server: [Int: Reactions] = [:]
    private var sequence = 0

    /// A tap on `emoji` of the message drawn with `drawn`. Returns the toggle to send, or nil when it coalesced into
    /// the one in flight (that one is now drawn as your last tap; its answer decides if another goes).
    mutating func toggle(_ key: Key, drawn: Reactions, me: String) -> Int? {
        // No draw over this message yet: what is drawn is the room's copy.
        if server[key.id] == nil { server[key.id] = drawn }
        let want = !(drawn[key.emoji]?.contains(me) ?? false)
        if var line = lines[key], let inflight = line.inflight {
            line.want = want
            lines[key] = line
            if let index = draws.firstIndex(where: { $0.seq == inflight }) { draws[index].want = want }
            return nil
        }
        lines[key] = Line(base: !want, inflight: nil, want: want)
        return start(key)
    }

    /// Does toggle `seq` add your reaction (web optimisticReactions.ts `line.want` when it goes)? Asked as it is sent.
    func adds(_ seq: Int) -> Bool { draws.first { $0.seq == seq }?.want ?? false }

    private mutating func start(_ key: Key) -> Int {
        sequence += 1
        lines[key]?.inflight = sequence
        draws.append(Draw(key: key, want: lines[key]?.want ?? true, seq: sequence))
        return sequence
    }

    /// The answer to toggle `seq`. Returns the next toggle to send (you changed your mind while it went), whether the
    /// chip shakes (refused: rolled back) and the message's reactions to draw now.
    mutating func answer(_ key: Key, seq: Int, outcome: Optimistic.Outcome,
                         me: String) -> (resend: Int?, shake: Bool, draw: Reactions?) {
        let copy = server[key.id]
        var resend: Int?
        if var line = lines[key], line.inflight == seq {
            line.inflight = nil
            if outcome == .ok {
                answered[key] = seq
                line.base.toggle()
            }
            lines[key] = line
            if outcome == .ok, line.want != line.base { resend = start(key) }
            if lines[key]?.inflight == nil { lines[key] = nil }
        }
        if let index = draws.firstIndex(where: { $0.seq == seq }) {
            if outcome == .refused { draws.remove(at: index) } else { draws[index].acked = true }
        }
        settle(me)
        return (resend, outcome == .refused, copy.map { drawn(key.id, over: $0, me: me) })
    }

    /// The backstop: an answered (or lost) toggle the room's copy never showed stops being drawn. Returns the message
    /// and its reactions to draw now, when it was still drawn.
    mutating func expire(_ seq: Int, me: String) -> (id: Int, draw: Reactions)? {
        guard let draw = draws.first(where: { $0.seq == seq && $0.acked }), let copy = server[draw.key.id] else { return nil }
        draws.removeAll { $0.seq == seq }
        settle(me)
        return (draw.key.id, drawn(draw.key.id, over: copy, me: me))
    }

    /// The room's copy of a message's reactions came: the toggles it confirms go. Returns what to draw.
    mutating func sync(_ id: Int, _ reactions: Reactions, me: String) -> Reactions {
        if server[id] != nil { server[id] = reactions }
        settle(me)
        return drawn(id, over: reactions, me: me)
    }

    /// The message's reactions as drawn: the room's copy with your pending toggles over it.
    func drawn(_ id: Int, over reactions: Reactions? = nil, me: String) -> Reactions {
        var result = reactions ?? server[id] ?? [:]
        for draw in draws where draw.key.id == id {
            var who = result[draw.key.emoji] ?? []
            if who.contains(me) == draw.want { continue }
            if draw.want { who.append(me) } else { who.removeAll { $0 == me } }
            result[draw.key.emoji] = who.isEmpty ? nil : who
        }
        return result
    }

    private mutating func settle(_ me: String) {
        draws.removeAll { draw in
            guard draw.acked else { return false }
            let shows = (server[draw.key.id]?[draw.key.emoji]?.contains(me) ?? false) == draw.want
            return shows || (answered[draw.key] ?? 0) > draw.seq
        }
        let live = Set(draws.map(\.key.id)).union(lines.keys.map(\.id))
        server = server.filter { live.contains($0.key) }
        answered = answered.filter { live.contains($0.key.id) }
    }
}
