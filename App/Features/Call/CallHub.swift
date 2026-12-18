import Foundation
import SwiftUI

/// The app's one call (call.persist): it outlives the room screen, holds its
/// own call socket (`/ws/<room>?call=1`), and shows a ring that arrives on
/// /ws-me (call.ring). Android CallHub.kt.
@MainActor
@Observable
final class CallHub {
    static let shared = CallHub()

    struct Ring: Equatable {
        let room: String
        let from: String
        let name: String
        let until: Double
    }

    private(set) var call: CallSession?
    /// Your email, from /api/me (a ring answered from anywhere needs it).
    var me: String?
    var showStage = false
    var ring: Ring?
    private var socket: RoomSocket?
    private var ringTimer: Task<Void, Never>?

    var inCall: Bool { call?.phase == .joining || call?.phase == .inCall }

    /// Start or join `room`'s call. Joining another room's call hangs up this one. `record` false: "Call sem gravar".
    func join(room: String, title: String, thread: String = RoomModel.main, me: String?, names: [String: String],
              avatars: [String: Double], auth: AuthModel, record: Bool = true) async {
        if let call, call.room == room, inCall { showStage = true; return }
        await leave()
        ring = nil
        let api = ChatAPI(origin: auth.origin, token: auth.accessToken)
        let session = CallSession(room: room, roomTitle: title, thread: thread, me: me ?? self.me, api: api)
        session.names = names
        session.avatars = avatars
        call = session
        showStage = true
        if HomeModel.usesSampleData {
            session.sample()
            return
        }
        let socket = RoomSocket(origin: auth.origin, path: "/ws/\(room)", call: true, token: auth.accessToken)
        socket.onEvent = { [weak session] event in
            if case let .call(peers, _, _) = event { session?.peers = peers }
            if case .accessLost = event { Task { await session?.leave() } }
        }
        session.command = { [weak socket] method, params in Task { try? await socket?.send(method, params) } }
        self.socket = socket
        socket.start()
        await session.join(record: record)
        if session.phase == .ended { socket.stop(); self.socket = nil }
    }

    func leave() async {
        guard let call else { return }
        if inCall, !HomeModel.usesSampleData { await call.leave() }
        socket?.stop()
        socket = nil
        self.call = nil
        showStage = false
    }

    /// A `ring` on /ws-me: someone calls you, or (no `from`) the ring stopped.
    func ringing(room: String, from: String?, name: String?, until: Double) {
        ringTimer?.cancel()
        guard let from, !inCall else { if ring?.room == room { ring = nil }; return }
        ring = Ring(room: room, from: from, name: name ?? from, until: until)
        let wait = max(0, until / 1000 - Date().timeIntervalSince1970)
        ringTimer = Task { try? await Task.sleep(nanoseconds: UInt64(wait * 1_000_000_000)); if !Task.isCancelled { ring = nil } }
    }

    func decline(auth: AuthModel) async {
        guard let ring else { return }
        self.ring = nil
        try? await ChatAPI(origin: auth.origin, token: auth.accessToken).callDecline(ring.room)
    }
}

extension CallSession {
    /// The UI tests' call: two people in, Rafael speaking, no media.
    func sample() {
        names = ["gui@deco.cx": "Gui", "rafael@deco.cx": "Rafael"]
        setSample(peers: [CallPeer(email: "gui@deco.cx", session: "s-me", tracks: ["mic"]),
                          CallPeer(email: "rafael@deco.cx", session: "s-rafa", tracks: ["mic"], muted: false)],
                  speaking: ["rafael@deco.cx"])
    }
}
