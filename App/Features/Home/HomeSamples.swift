import Foundation

/// What the UI tests and previews draw: one of each kind of row.
extension Me {
    /// The sample group conversation (dms.group); "Criar grupo" opens it on samples.
    static let sampleGroupID = "grp0123456789"

    static var sample: Me {
        let now = Date().timeIntervalSince1970 * 1000
        var ios = Book(id: "5eb8262ac56f", title: "deco.chat iOS (Swift)", updatedAt: now - 60000,
                       lastHumanID: 62, lastAgentID: 60, readID: 58)
        ios.owner = "gui@deco.cx"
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
        // Your rail: the two deco.chat clients in a folder, then chat-ux.
        ios.position = 1; ios.railFolder = "fclients0001"
        desktop.position = 2; desktop.railFolder = "fclients0001"
        ux.position = 3
        var me = Me(email: "gui@deco.cx", name: "Gui", books: [ios, desktop, ux, dm, group])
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
        return me
    }
}

extension Inbox {
    static var sample: Inbox {
        let now = Date().timeIntervalSince1970 * 1000
        return Inbox(
            waits: (Me.sample.waits ?? []) + [
                Me.Wait(book_id: "5eb8262ac56f", room: "deco.chat iOS (Swift)", ref: "ec2c2c2c2",
                        thread: "c2c2c2c2", topic: "Testes do login", author: nil, author_name: nil,
                        text: "Todas as tarefas feitas", ts: now - 180_000)
            ],
            mentions: [Mention(book_id: "f94aedb83899", room: "chat-ux", msg_id: 41, thread: "main", author: "valls@deco.cx",
                               author_name: "Valls", text: "@gui olha o placar", ts: now - 300_000)],
            tasks: [Task(book_id: "5eb8262ac56f", room: "deco.chat iOS (Swift)", epic_id: "a5671a52", epic: "Implementar o app iOS",
                         task_id: "t1", title: "Login com escopo person", status: "review")]
        )
    }
}

extension RouteSuggestion {
    static let sample = RouteSuggestion(
        pick: Pick(book_id: "5eb8262ac56f", book_title: "deco.chat iOS (Swift)", epic_id: "a5671a52", epic_title: "Implementar o app iOS"),
        reason: "Fala do app iOS.", alternatives: [Pick(book_id: "f94aedb83899", book_title: "chat-ux", epic_id: nil, epic_title: nil)],
        new_room_title: "Revisão do app"
    )
}

extension SearchResult {
    static func sample(_ query: String) -> SearchResult {
        SearchResult(epics: [Thread(id: "a5671a52", title: "Implementar o app iOS", done: false, room_id: "5eb8262ac56f",
                                    room: "deco.chat iOS (Swift)")],
                     messages: [Hit(id: 5, thread: "a5671a52", topic: "Implementar o app iOS", author: "gui@deco.cx",
                                    snippet: "funcionou \(query)", room_id: "5eb8262ac56f", room: "deco.chat iOS (Swift)", ts: 0)])
    }
}
