import Foundation

/// The call endpoints (src/api.ts /api/books/:id/call/*). Only our Worker talks
/// to Cloudflare's Realtime SFU; the app sends it SDP and track names.
extension ChatAPI {
    /// `record` false: a call without the recorder (web callApi.ts `norec=1`, src/book.ts callJoin's noRecord).
    func callJoin(_ room: String, thread: String, record: Bool = true) async throws -> String {
        let query = "thread=\(thread.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? thread)&norec=\(record ? "0" : "1")"
        let json = try await callPost(room, "join?\(query)", [:])
        guard let session = json["session"] as? String else { throw APIError(status: 502, message: "sem sessão") }
        return session
    }

    /// Publish: our offer and the tracks it pushes (mid → name); returns the SFU's answer SDP.
    func callPush(_ room: String, session: String, offer: String, push: [(mid: String, name: String)]) async throws -> String {
        let json = try await callPost(room, "tracks", [
            "session": session, "offer": ["type": "offer", "sdp": offer],
            "push": push.map { ["mid": $0.mid, "name": $0.name] },
        ])
        guard let answer = (json["sessionDescription"] as? [String: Any])?["sdp"] as? String else {
            throw APIError(status: 502, message: "sem resposta do SFU")
        }
        return answer
    }

    struct PullResult {
        /// key "session/name" → mid of the transceiver that will carry it.
        let mids: [String: String]
        let offer: String?
        let renegotiate: Bool
    }

    /// Subscribe: others' tracks; the SFU sends an offer we must answer when it asks to renegotiate.
    func callPull(_ room: String, session: String, pull: [CallPlan.Pull]) async throws -> PullResult {
        let json = try await callPost(room, "tracks", ["session": session, "pull": pull.map { ["session": $0.session, "name": $0.name] }])
        var mids: [String: String] = [:]
        for track in json["tracks"] as? [[String: Any]] ?? [] where track["errorCode"] == nil || track["errorCode"] is NSNull {
            if let mid = track["mid"] as? String, let name = track["trackName"] as? String, let from = track["sessionId"] as? String {
                mids["\(from)/\(name)"] = mid
            }
        }
        let offer = (json["sessionDescription"] as? [String: Any])?["sdp"] as? String
        return PullResult(mids: mids, offer: offer, renegotiate: json["requiresImmediateRenegotiation"] as? Bool ?? false)
    }

    func callAnswer(_ room: String, session: String, answer: String) async throws {
        _ = try await callPost(room, "answer", ["session": session, "answer": ["type": "answer", "sdp": answer]])
    }

    /// Stop receiving (`mids`) or stop publishing your own tracks (`names`).
    func callClose(_ room: String, session: String, mids: [String], names: [String] = []) async throws {
        var body: [String: Any] = ["session": session, "mids": mids]
        if !names.isEmpty { body["names"] = names }
        _ = try await callPost(room, "close", body)
    }

    func callLeave(_ room: String, session: String) async throws {
        _ = try await callPost(room, "leave", ["session": session])
    }

    /// "Recusar" a ring (only the person rung).
    func callDecline(_ room: String) async throws {
        _ = try await callPost(room, "decline", [:])
    }

    private func callPost(_ room: String, _ path: String, _ body: [String: Any]) async throws -> [String: Any] {
        let data = try await raw("POST", "/api/books/\(room)/call/\(path)",
                                 body: JSONSerialization.data(withJSONObject: body), contentType: "application/json")
        return (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] ?? [:]
    }
}
