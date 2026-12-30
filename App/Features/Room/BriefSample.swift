import Foundation

/// The Inbox's summary on sample data (`DECO_SAMPLE_DATA=1`), for the UI tests and screenshots. Nothing here runs live.
/// - `DECO_SAMPLE_BRIEF=full|few|clear`: the sample Inbox has a summary (few: two needs; clear: nothing but dismissed).
/// - `DECO_SAMPLE_BRIEF_REFUSE=done,undo`: the server refuses these (done | snooze | keep | dismiss | undo | bring).
/// - `DECO_SAMPLE_BRIEF_ANSWER=1`: a thread you settle gets a new ask in the next summary.
/// - `DECO_SAMPLE_UNDO=<s>`: how long "Desfazer" stays (a slow runner takes longer than 5 s to read it).
enum BriefSample {
    private static var env: [String: String] { HomeModel.usesSampleData ? ProcessInfo.processInfo.environment : [:] }

    static var undoLife: Double? { env["DECO_SAMPLE_UNDO"].flatMap(Double.init) }

    static func answer(_ what: String) async -> Bool {
        !(env["DECO_SAMPLE_BRIEF_REFUSE"] ?? "").split(separator: ",").contains(Substring(what))
    }

    /// The summary's message card, or nil when the tests did not ask for one.
    static func card(now: Double) -> String? {
        guard let kind = env["DECO_SAMPLE_BRIEF"] else { return nil }
        let hour = 3_600_000.0
        func row(_ thread: String, _ room: String, _ title: String, _ hours: Double, _ more: [String: Any] = [:]) -> [String: Any] {
            let book = room == "Loja" ? "5eb8262ac56f" : "f94aedb83899"
            return ["key": "\(book)/\(thread)", "book": book, "room": room, "thread": thread, "title": title,
                    "since": now - hours * hour].merging(more) { $1 }
        }
        let needs = kind == "clear" ? [] : [
            row("t1", "Loja", "Frete grátis na página do produto", 26,
                ["verb": "decide", "who": "Ana", "line": "Fica acima de R$ 199 ou de R$ 249?", "refs": ["w1"]]),
            row("t2", "Marketing", "Pauta da newsletter de janeiro", 5,
                ["verb": "approve", "who": "Bruno", "line": "Posso mandar para a revisão final?", "refs": ["w2"], "back": "mention"]),
            row("t3", "Loja", "Plano de lançamento da coleção nova, com as datas de cada etapa e quem responde por cada uma", 3,
                ["verb": "review", "who": "Ana", "line": "Coloquei as datas no doc.", "refs": ["w3"]]),
        ]
        let done = [row("t4", "Loja", "Ajustar o banner da home", 8, ["proof": "delivered"])]
        let stuck = [row("t5", "Marketing", "Contrato do fotógrafo", 72,
                         ["who": ["email": "carla@example.com", "name": "Carla"], "line": "Consegue ver o contrato?"])]
        let dismissed = [row("t6", "Marketing", "Ideias para o carnaval", 2), row("t7", "Loja", "Fornecedor de caixas", 4)]
        let brief: [String: Any] = [
            "v": 1, "day": "2026-12-30", "at": now, "name": "Júlia",
            "needs": kind == "few" ? Array(needs.prefix(2)) : needs,
            "done": kind == "full" ? done : [], "stuck": kind == "full" ? stuck : [],
            "sweep": kind == "full" ? [row("t3", "Loja", "Plano de lançamento da coleção nova", 60, ["verb": "review", "why": "read", "refs": ["w3"]])] : [],
            "dismissed": dismissed,
        ]
        let card: [String: Any] = ["root": "r", "elements": ["r": ["type": "Text", "props": ["text": "Resumo"]]],
                                   "state": [InboxBrief.key: brief]]
        return (try? JSONSerialization.data(withJSONObject: card)).flatMap { String(data: $0, encoding: .utf8) }
    }

    /// A row's thread in the triage.
    static func thread(_ row: InboxBrief.Row) -> TriageThread? {
        guard env["DECO_SAMPLE_BRIEF"] != nil, let line = row.line else { return nil }
        let me = "julia@example.com", other = "ana@example.com"
        return TriageThread(messages: [
            Message(id: 1, thread: row.thread, author: me, ts: row.since - 1_200_000, text: "Oi! Como está isso?"),
            Message(id: 2, thread: row.thread, author: other, ts: row.since, text: line),
        ], names: [me: "Júlia", other: row.asker ?? "Carla"], me: me, more: true)
    }

    /// `DECO_SAMPLE_BRIEF_ANSWER`: the summary built again has a new ask in each need you settled.
    @MainActor
    static func refreshed(_ model: InboxBriefModel) {
        guard env["DECO_SAMPLE_BRIEF_ANSWER"] != nil else { return }
        var brief = model.brief
        for i in brief.needs.indices where model.gone.contains(brief.needs[i].key) && brief.needs[i].refs.count == 1 {
            brief.needs[i].refs.append("again-\(i)")
            brief.needs[i].line = "Voltei com a resposta: pode ser acima de R$ 199."
        }
        model.update(brief)
    }
}

private extension TriageThread {
    init(messages: [Message], names: [String: String], me: String, more: Bool) {
        self.messages = messages
        self.names = names
        self.me = me
        self.more = more
    }
}
