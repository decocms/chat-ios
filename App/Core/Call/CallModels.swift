import Foundation

/// Someone in the room's call (shared/room.ts CallPeer): their SFU session and
/// what they publish — "mic", "cam", "screen".
struct CallPeer: Codable, Equatable, Hashable {
    let email: String
    let session: String
    var tracks: [String] = []
    var muted: Bool? = nil

    /// The recorder is a peer too (gravador-<room>@call-recorder.invalid): never a person on the stage.
    var isRecorder: Bool { email.hasSuffix("@call-recorder.invalid") }
}

/// A DM ringing: who calls whom, until when (ms).
struct CallRing: Codable, Equatable {
    let from: String
    let to: String
    let until: Double
}

/// What the stage and the pulls are made of (Android CallPlan.kt, web call/session.ts). Pure.
enum CallPlan {
    struct Pull: Hashable { let session: String; let name: String; var key: String { "\(session)/\(name)" } }

    /// Every track of others to receive: their mic and camera (cameras only in the foreground), one screen at most.
    static func wanted(peers: [CallPeer], mySession: String?, foreground: Bool, watching: String? = nil) -> [Pull] {
        let others = peers.filter { $0.session != mySession && !$0.isRecorder }
        let screen = others.first { $0.email == watching && $0.tracks.contains("screen") } ?? others.first { $0.tracks.contains("screen") }
        return others.flatMap { peer in
            peer.tracks.compactMap { name -> Pull? in
                switch name {
                case "mic": return Pull(session: peer.session, name: name)
                case "cam": return foreground ? Pull(session: peer.session, name: name) : nil
                case "screen": return foreground && peer == screen ? Pull(session: peer.session, name: name) : nil
                default: return nil
                }
            }
        }
    }

    /// What to start pulling and what to drop, given what's pulled now (key → mid).
    static func diff(wanted: [Pull], pulled: [String: String]) -> (pull: [Pull], close: [String]) {
        let keys = Set(wanted.map(\.key))
        return (wanted.filter { pulled[$0.key] == nil }, pulled.filter { !keys.contains($0.key) }.map(\.value).sorted())
    }

    /// The people on the stage, me first, the recorder never.
    static func people(peers: [CallPeer], me: String?) -> [CallPeer] {
        let people = peers.filter { !$0.isRecorder }
        return people.filter { $0.email == me } + people.filter { $0.email != me }
    }

    static func recording(_ peers: [CallPeer]) -> Bool { peers.contains(where: \.isRecorder) }

    /// "Heard" = level above 0.02, held for 700 ms (Android CallPlan.speaking).
    static let speakingLevel = 0.02
    static let speakingHoldMs = 700.0

    /// Call lines (shared/call.ts): "📞 iniciou uma call." while on, then a duration or "não atendida".
    /// "📞 iniciou uma call." — not yet edited into its duration or "não atendida".
    static func isOngoing(_ text: String) -> Bool {
        text.range(of: #"iniciou uma call|started a call"#, options: [.regularExpression, .caseInsensitive]) != nil
    }

    static func isMissed(_ text: String) -> Bool {
        text.range(of: #"não atendida|missed call"#, options: [.regularExpression, .caseInsensitive]) != nil
    }
}
