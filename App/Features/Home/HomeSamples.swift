import Foundation

/// What the UI tests and previews draw: one of each kind of row.
extension Me {
    /// The sample group conversation (dms.group); "Criar grupo" opens it on samples.
    static let sampleGroupID = "grp0123456789"
    static let sampleChatChannelID = "ch0123456789abcdef0123"

    static var sample: Me {
        let now = Date().timeIntervalSince1970 * 1000
        var ios = Book(id: "5eb8262ac56f", title: "deco.chat iOS (Swift)", updatedAt: now - 60000,
                       lastHumanID: 62, lastAgentID: 60, readID: 58)
        ios.owner = "gui@deco.cx"
        // The thread rows' icon test: this room has an icon (RemoteImages draws the samples' icons plain blue).
        if ProcessInfo.processInfo.environment["DECO_SAMPLE_ICONS"] != nil { ios.icon = 1 }
        // room-shell.icon-hint's test data: you made this room an hour ago and it has no icon, so its banner shows.
        if ProcessInfo.processInfo.environment["DECO_SAMPLE_NEW_ROOM"] != nil { ios.createdAt = now - 3_600_000 }
        ios.lastBy = "rafael@deco.cx"; ios.lastByName = "Rafael Valls"; ios.lastText = "faz mais **simétrico** aí"
        var desktop = Book(id: "e557920a4fe6", title: "deco.chat desktop (Rust)", updatedAt: now - 3_600_000,
                           lastHumanID: 10, lastAgentID: 14, readID: 10, busyUntil: now + 600_000)
        desktop.lastBy = "gui@deco.cx"; desktop.lastAgent = true; desktop.lastText = "rail badges no ar"
        desktop.owner = "rafael@deco.cx"  // someone else's room: the welcome shows there
        var ux = Book(id: "f94aedb83899", title: "chat-ux", updatedAt: now - 86_400_000, lastHumanID: 5, lastAgentID: 5, readID: 5)
        ux.lastBy = "gui@deco.cx"; ux.lastText = "manual de todas as features"
        ux.inCall = ["Rafael", "Valls"]  // a call on here
        var dm = Book(id: "dm0123456789abcdef0123", title: "Rafael", updatedAt: now - 7_200_000,
                      lastHumanID: 3, lastAgentID: 0, readID: 3, isDM: true)
        dm.peerName = "Rafael Valls"; dm.members = "gui@deco.cx,rafael@deco.cx"; dm.lastBy = "rafael@deco.cx"; dm.lastText = "bora amanhã?"
        var group = Book(id: sampleGroupID, title: "Rafael, Valls", updatedAt: now - 10_800_000,
                         lastHumanID: 4, lastAgentID: 0, readID: 4)
        group.isGroup = true
        group.members = "gui@deco.cx,rafael@deco.cx,valls@deco.cx"
        group.lastBy = "valls@deco.cx"; group.lastByName = "Valls"; group.lastText = "fechado, sexta então"
        // You wrote last here: ✓✓ and "Você:" before the line.
        var bia = Book(id: "dmbia0000000000000000", title: "Bia", updatedAt: now - 2 * 86_400_000,
                       lastHumanID: 7, lastAgentID: 0, readID: 7, isDM: true)
        bia.peerName = "Bia Souza"; bia.members = "gui@deco.cx,bia@deco.cx"; bia.lastBy = "gui@deco.cx"; bia.lastText = "te mando amanhã"
        // Your rail: the two deco.chat clients in a folder, then chat-ux.
        ios.position = 1; ios.railFolder = "fclients0001"
        desktop.position = 2; desktop.railFolder = "fclients0001"
        ux.position = 3
        var me = Me(email: "gui@deco.cx", name: "Gui", books: [ios, desktop, ux, dm, group, bia])
        me.folders = [Folder(id: "fclients0001", name: "Clientes deco.chat", tint: "purple", position: 0)]
        me.waits = [Wait(book_id: "5eb8262ac56f", room: "deco.chat iOS (Swift)", ref: "m90", thread: "a5671a52", topic: nil,
                         author: "rafael@deco.cx", author_name: "Rafael", text: "pode revisar o ícone?", ts: now - 120_000),
                    Wait(book_id: "5eb8262ac56f", room: "deco.chat iOS (Swift)", ref: "b95", thread: "main", topic: nil,
                         author: "gui@deco.cx", author_name: "claude-2", text: "Posso dar push em main?", ts: now - 60_000)]
        me.counts = [ios.id: ["a5671a52": 1]]
        me.requests = [FriendRequest(email: "ana@cliente.com", name: "Ana", avatar: nil, msg: "oi Gui, posso te mandar o briefing?")]
        me.sent = [SentRequest(email: "joao@parceiro.com", msg: "oi!", declined: false)]
        me.people = [Person(email: "rafael@deco.cx", name: "Rafael Valls", avatar: nil),
                     Person(email: "valls@deco.cx", name: "Valls", avatar: nil)]
        if ProcessInfo.processInfo.environment["DECO_SAMPLE_CHAT_CHANNEL"] != nil {
            var channel = Book(id: sampleChatChannelID, title: OfficialChat.name, updatedAt: now, lastHumanID: 1)
            channel.lastBy = OfficialChat.author
            channel.lastText = "Seu app chegou."
            me.books.append(channel)
        }
        return me
    }
}

extension InboxPage {
    /// Pages as the server cuts them; DECO_SAMPLE_HEAVY: more threads than a page.
    static func sample(limit: Int, cursor: String?, empty: Bool) -> InboxPage {
        let heavy = ProcessInfo.processInfo.environment["DECO_SAMPLE_HEAVY"] != nil
        let all = empty ? [] : InboxThread.samples + (heavy ? (1 ... 25).map(InboxThread.filler) : [])
        let from = cursor.flatMap { Int($0) } ?? 0, to = min(all.count, from + limit)
        return InboxPage(threads: Array(all[from ..< to]), next: to < all.count ? String(to) : nil)
    }
}

extension InboxThread {
    static var samples: [InboxThread] {
        let now = Date().timeIntervalSince1970 * 1000, ios = "deco.chat iOS (Swift)"
        return [
            InboxThread(book_id: "5eb8262ac56f", room: ios, thread: "a5671a52", title: "Implementar o app iOS", creator: "gui@deco.cx",
                        last: Last(id: 90, author: "rafael@deco.cx", author_name: "Rafael Valls", text: "pode revisar o **ícone**?"), ts: now - 120_000),
            InboxThread(book_id: "5eb8262ac56f", room: ios, thread: "c2c2c2c2", title: "Testes do login", creator: "gui@deco.cx",
                        last: Last(id: 88, author: "gui@deco.cx", kind: "agent", name: "claude-2", via: "Claude Opus 5.5",
                                   text: "Todas as tarefas feitas"), ts: now - 180_000),
            InboxThread(book_id: "f94aedb83899", room: "chat-ux", thread: "d4d4d4d4", title: "Placar por superfície", creator: "gui@deco.cx",
                        last: Last(id: 41, author: "gui@deco.cx", text: "manda o link quando der"), ts: now - 86_400_000),
            // Nobody wrote yet: whoever opened it.
            InboxThread(book_id: "e557920a4fe6", room: "deco.chat desktop (Rust)", thread: "e5e5e5e5", title: "Atalhos da bandeja",
                        creator: "rafael@deco.cx", ts: now - 3 * 86_400_000),
        ]
    }

    static func filler(_ i: Int) -> InboxThread {
        InboxThread(book_id: "f94aedb83899", room: "chat-ux", thread: "fill\(i)", title: "Thread \(i)",
                    ts: Date().timeIntervalSince1970 * 1000 - Double(i + 3) * 86_400_000)
    }
}

extension SearchResult {
    static func sample(_ query: String) -> SearchResult {
        SearchResult(epics: [Thread(id: "a5671a52", title: "Implementar o app iOS", done: false, room_id: "5eb8262ac56f",
                                    room: "deco.chat iOS (Swift)")],
                     messages: [Hit(id: 5, thread: "a5671a52", topic: "Implementar o app iOS", author: "gui@deco.cx",
                                    snippet: "funcionou \(query)", room_id: "5eb8262ac56f", room: "deco.chat iOS (Swift)", ts: 0)])
    }
}
