import SwiftUI
import XCTest

@testable import Deco

final class ChatModelTests: XCTestCase {
    func testMeDecodesTheServersShape() throws {
        let json = #"""
        {"email":"a@x.com","name":"Ana","avatar":3,"dm":"dmabc123",
         "books":[{"id":"k3j9x2ab","title":"iOS","folder":null,"summary":null,"updated_at":1764500000000,
          "created_at":1760000000000,"icon":null,"busy_until":null,"position":0,"tint":null,"opened_at":1764499000000,
          "last_human_id":812,"last_agent_id":815,"read_id":810,"sandboxes_running":0,"members":"a@x.com,b@x.com","dm":0}],
         "friends":[],"waits":[],"v":"abc123"}
        """#
        let me = try JSONDecoder().decode(Me.self, from: Data(json.utf8))
        XCTAssertEqual(me.email, "a@x.com")
        XCTAssertEqual(me.books.first?.title, "iOS")
        XCTAssertEqual(me.books.first?.isDM, false)
        XCTAssertEqual(me.books.first?.unread, .human(5))
    }

    /// inbox.wait-badges / user-center.count: /api/me's counts, one per conversation unread for you (shared/needsYou.ts).
    func testUnreadForYouReadsTheServersCounts() throws {
        let json = #"""
        {"email":"a@x.com","name":"Ana","books":[],"friends":[],
         "waits":[{"book_id":"r1","ref":"m9","thread":"main","ts":1},{"book_id":"r1","ref":"b3","thread":"main","ts":1}],
         "counts":{"r1":{"main":1,"t2":1},"r2":{"main":1}}}
        """#
        let me = try JSONDecoder().decode(Me.self, from: Data(json.utf8))
        XCTAssertEqual(me.unreadCounts(in: "r1"), ["main": 1, "t2": 1])
        XCTAssertEqual(me.unreadForYou(in: "r1"), 2)
        XCTAssertEqual(me.unreadForYou, 3)
        // A cache from before counts: one per thread with an unread (u) wait; asks (m, b) are not counted.
        var old = me
        old.counts = nil
        old.waits = [Me.Wait(book_id: "r1", room: nil, ref: "u5", thread: "t2", topic: nil, author: nil, author_name: nil, text: nil, ts: 1),
                     Me.Wait(book_id: "r1", room: nil, ref: "m9", thread: "main", topic: nil, author: nil, author_name: nil, text: nil, ts: 1)]
        XCTAssertEqual(old.unreadForYou, 1)
    }

    /// ds.avatar: the same pictures as the web (values printed by its web/lib/components/boring.ts).
    func testGeneratedPicturesAreTheWebs() {
        let gui = Generated.Face(" Gui@deco.cx")
        XCTAssertEqual([gui.background, gui.body], [0xD0EC1A, 0x151042])
        XCTAssertEqual([gui.x, gui.y, gui.angle, gui.faceX, gui.faceY, gui.faceAngle, gui.mouth, gui.eyes], [5, 5, 311, 7, 5, 1, 21, 1])
        XCTAssertEqual([gui.round, gui.smile], [false, false])
        let rafael = Generated.Face("rafael@deco.cx")
        XCTAssertEqual([rafael.x, rafael.y, rafael.angle, rafael.scale, rafael.faceX, rafael.faceY, rafael.eyes], [7, -3, 217, 1.1, 3.5, -1, 2])
        XCTAssertTrue(rafael.smile)
        let room = Generated.Marble("deco.chat iOS (Swift)")
        XCTAssertEqual([room.background, room.first.color, room.second.color], [0x69DAEC, 0x151042, 0xD0EC1A])
        XCTAssertEqual([room.first.angle, room.second.x, room.second.y, room.second.angle, room.scale], [152, -4, 4, -228, 1.2])
        XCTAssertEqual(Generated.Marble("Operação").first.angle, 56)
    }

    /// inbox.threads: the chip counts threads only (a room's main and a DM aren't in the list).
    func testInboxNumberLeavesOutTheMains() {
        var me = Me(email: "a@x.com", name: nil, books: [])
        me.counts = ["r1": ["main": 1, "t2": 1], "r2": ["main": 1], "r3": ["t9": 1]]
        XCTAssertEqual(me.unreadThreads, 2)
        XCTAssertEqual(me.unreadForYou, 4)
    }

    /// GET /api/inbox/threads, with the nulls the server sends; a page joins the list once per thread, latest first.
    func testInboxThreadsDecodeAndJoin() throws {
        let json = #"""
        {"threads":[{"book_id":"r1","room":"iOS","thread":"t1","title":"Login","why":["need","wrote"],"creator":"a@x.com",
          "creator_agent":null,"last":{"id":9,"author":"b@x.com","author_name":null,"kind":null,"name":null,"via":null,"text":"oi"},
          "ts":5,"done":false,"status":"todo","tasks":{"done":0,"total":2}},
         {"book_id":"r1","room":"iOS","thread":"t2","title":"Vazia","why":["wrote"],"creator":null,"creator_agent":{"via":"gemini"},
          "last":null,"ts":3,"done":false,"status":"doing","tasks":{"done":0,"total":0}}],"next":"WzNd"}
        """#
        let page = try JSONDecoder().decode(InboxPage.self, from: Data(json.utf8))
        XCTAssertEqual(page.next, "WzNd")
        XCTAssertEqual(page.threads[0].last?.text, "oi")
        XCTAssertNil(page.threads[1].last)
        XCTAssertEqual(page.threads[1].creator_agent?.via, "gemini")
        let newer = InboxThread(book_id: "r2", room: "ux", thread: "t1", title: "Nova", ts: 9)
        XCTAssertEqual(InboxThread.joined(page.threads, [page.threads[1], newer]).map(\.id), ["r2/t1", "r1/t1", "r1/t2"])
    }

    /// The web's unread(): a person's line is a count, only agents' is a dot.
    func testUnreadFollowsTheWeb() {
        XCTAssertEqual(Book(id: "a", title: "", updatedAt: 0, lastHumanID: 12, lastAgentID: 10, readID: 10).unread, .human(2))
        XCTAssertEqual(Book(id: "a", title: "", updatedAt: 0, lastHumanID: 10, lastAgentID: 14, readID: 10).unread, .agent)
        XCTAssertEqual(Book(id: "a", title: "", updatedAt: 0, lastHumanID: 10, lastAgentID: 10, readID: 10).unread, .none)
    }
}

final class RoomEventTests: XCTestCase {
    private func frame(_ json: String) -> RoomEvent? { RoomEvent.parse(Data(json.utf8)) }

    func testStateFrameCarriesTitleMessagesAndThreads() {
        let event = frame(#"""
        {"jsonrpc":"2.0","method":"state","params":{"me":"a@x.com","book":{"title":"iOS"},"names":{"a@x.com":"Ana"},
         "messages":[{"id":815,"thread":"main","author":"a@x.com","ts":1764500000000,"text":"shipped","kind":"agent",
          "via":"Claude Opus 5.5","agent_name":"claude-2","tag":"done","reply_to":812,"files":[],"reactions":{"👍":["b@x.com"]}}],
         "epics":[{"id":"e1","title":"Login","tasks":[{"id":"t1","title":"x","done":true,"status":"done","owner":null}],
          "owner":"a@x.com","status":null,"created":5}],
         "members":["a@x.com","b@x.com"],"online":["a@x.com"],"unread":["e1"],"full":["main"],"avatars":{"a@x.com":3}}}
        """#)
        guard case let .state(snapshot) = event else { return XCTFail("not a state: \(String(describing: event))") }
        XCTAssertEqual(snapshot.book?.title, "iOS")
        XCTAssertEqual(snapshot.messages.first?.agentName, "claude-2")
        XCTAssertEqual(snapshot.messages.first?.reactions["👍"], ["b@x.com"])
        XCTAssertEqual(snapshot.epics?.first?.tasksDone, 1)
        XCTAssertEqual(snapshot.unread, ["e1"])
        XCTAssertEqual(snapshot.avatars?["a@x.com"], 3)
    }

    func testLiveEvents() {
        XCTAssertEqual(frame(#"{"jsonrpc":"2.0","method":"msg","params":{"m":{"id":9,"thread":"main","author":"b@x.com","ts":1,"text":"oi"}}}"#),
                       .message(Message(id: 9, author: "b@x.com", ts: 1, text: "oi")))
        XCTAssertEqual(frame(#"{"jsonrpc":"2.0","method":"msgEdit","params":{"id":9,"text":"","deleted":1764500000000}}"#),
                       .edited(id: 9, text: "", deleted: true))
        XCTAssertEqual(frame(#"{"jsonrpc":"2.0","method":"msgEdit","params":{"id":9,"text":"novo","edited":1}}"#),
                       .edited(id: 9, text: "novo", deleted: false))
        XCTAssertEqual(frame(#"{"jsonrpc":"2.0","method":"reactions","params":{"id":9,"reactions":{"🎉":["a"]}}}"#),
                       .reactions(id: 9, reactions: ["🎉": ["a"]]))
        XCTAssertEqual(frame(#"{"jsonrpc":"2.0","method":"older","params":{"thread":"e1","messages":[],"more":false}}"#),
                       .older(thread: "e1", messages: [], more: false))
        XCTAssertEqual(frame(#"{"jsonrpc":"2.0","method":"me","params":{"book":"x"}}"#), .meChanged)
        XCTAssertEqual(frame(#"{"jsonrpc":"2.0","id":"c-1","result":null}"#), .reply(id: "c-1", error: nil))
        XCTAssertEqual(frame(#"{"jsonrpc":"2.0","id":"c-2","error":{"code":-32000,"message":"não"}}"#), .reply(id: "c-2", error: "não"))
        XCTAssertNil(frame(#"{"jsonrpc":"2.0","method":"typing","params":{"who":"b"}}"#))
    }

    /// Each thread shows only its own lines; a message seen twice (state, then
    /// live) shows once; news in another thread marks that thread unread.
    @MainActor
    func testThreadsKeepTheirOwnMessagesAndUnread() {
        let model = RoomModel(book: Book(id: "r", title: "R", updatedAt: 0))
        model.apply(.state(RoomSnapshot(me: "a", messages: [Message(id: 1, author: "a", ts: 1, text: "x")])))
        model.apply(.message(Message(id: 1, author: "a", ts: 1, text: "x")))
        model.apply(.message(Message(id: 2, thread: "e1", author: "b", ts: 2, text: "y")))
        model.apply(.message(Message(id: 3, author: "b", ts: 3, text: "z")))
        XCTAssertEqual(model.messages.map(\.id), [1, 3])
        XCTAssertEqual(model.unreadThreads, ["e1"])
        model.open("e1")
        XCTAssertEqual(model.messages.map(\.id), [2])
        XCTAssertTrue(model.unreadThreads.isEmpty)
        model.apply(.edited(id: 2, text: "", deleted: true))
        XCTAssertTrue(model.messages.first?.deleted ?? false)
    }

    /// A reconnect's snapshot must not drop the older pages already scrolled in.
    @MainActor
    func testReconnectKeepsOlderPages() {
        let model = RoomModel(book: Book(id: "r", title: "R", updatedAt: 0))
        model.apply(.older(thread: "main", messages: [Message(id: 1, author: "a", ts: 1, text: "old")], more: false))
        model.apply(.state(RoomSnapshot(messages: [Message(id: 50, author: "a", ts: 50, text: "new")])))
        XCTAssertEqual(model.messages.map(\.id), [1, 50])
    }

    @MainActor
    func testAgentMessagesAreNamedAsTheirPersonsAgent() {
        let model = RoomModel(book: Book(id: "r", title: "R", updatedAt: 0))
        model.apply(.state(RoomSnapshot(names: ["gui@deco.cx": "Gui"])))
        // "claude-2 de Gui" in Portuguese, "Gui's claude-2" in English (the test host's language).
        let name = model.name(of: Message(id: 1, author: "gui@deco.cx", ts: 0, text: "", kind: "agent", agentName: "claude-2"))
        XCTAssertTrue(["claude-2 de Gui", "Gui's claude-2"].contains(name), name)
        XCTAssertEqual(model.name(of: Message(id: 2, author: "ana@x.com", ts: 0, text: "")), "ana")
    }
}

/// "14:21 · via Decochat for iOS" (sent_via): what the row shows, what the app sends, the setting.
final class SentViaTests: XCTestCase {
    private func message(_ json: String) -> Message? {
        guard case let .message(m) = RoomEvent.parse(Data(#"{"jsonrpc":"2.0","method":"msg","params":{"m":\#(json)}}"#.utf8))
        else { return nil }
        return m
    }

    func testMessageKeepsTheAppItWasSentFrom() {
        let sent = message(#"{"id":9,"thread":"main","author":"b@x.com","ts":1,"text":"oi","via":null,"sent_via":"ios"}"#)
        XCTAssertEqual(sent?.sentVia, "ios")
        XCTAssertEqual(sent?.viaLine, "via Decochat for iOS")
        // A server before sent_via, a null, an app this version doesn't know: nothing shown.
        XCTAssertNil(message(#"{"id":9,"thread":"main","author":"b@x.com","ts":1,"text":"oi"}"#)?.viaLine)
        XCTAssertNil(message(#"{"id":9,"thread":"main","author":"b@x.com","ts":1,"text":"oi","sent_via":null}"#)?.viaLine)
        XCTAssertNil(message(#"{"id":9,"thread":"main","author":"b@x.com","ts":1,"text":"oi","sent_via":"fax"}"#)?.viaLine)
        // The disk cache keeps it.
        let cached = try? JSONDecoder().decode(Message.self, from: JSONEncoder().encode(sent))
        XCTAssertEqual(cached?.sentVia, "ios")
    }

    func testEveryAppHasItsName() {
        XCTAssertEqual(Message.clientNames, [
            "web": "Decochat for Web", "pwa": "Decochat Web App", "ios": "Decochat for iOS",
            "android": "Decochat for Android", "android-auto": "Decochat for Android Auto", "mac": "Decochat for Mac",
            "windows": "Decochat for Windows", "linux": "Decochat for Linux", "cli": "Decochat CLI",
            "mcp": "Decochat MCP", "studio": "Decochat Studio",
        ])
        XCTAssertNil(Message.clientNames["car"])
    }

    /// The same cases as decocms/chat scripts/sent-via.test.ts, for shared/sentVia.ts sentViaText.
    func testSentViaTextMatchesTheServer() {
        XCTAssertEqual(Message.sentViaText("ios"), "Decochat for iOS")
        XCTAssertEqual(Message.sentViaText("cli", model: "Claude Opus 5.5"), "Decochat CLI · Claude Opus 5.5")
        XCTAssertEqual(Message.sentViaText("cli", model: "deco-chat CLI"), "Decochat CLI")
        XCTAssertEqual(Message.sentViaText("cli", model: "Antigravity · Gemini 3.8 Flash"),
                       "Decochat CLI · Antigravity · Gemini 3.8 Flash")
        XCTAssertNil(Message.sentViaText("fax"))
        XCTAssertNil(Message.sentViaText(nil, model: "Claude"))
        // Parts are trimmed and empty ones dropped; every spelling of deco.chat is left out.
        XCTAssertEqual(Message.sentViaText("mcp", model: " Deco.Chat ·  · Claude "), "Decochat MCP · Claude")
    }

    /// An agent's model joins the app when the name line shows its @name, without saying the app twice.
    func testAgentLineAddsItsModelOnce() {
        func agent(_ via: String?, name: String?) -> String? {
            Message(id: 1, author: "a", ts: 0, text: "", kind: "agent", via: via, agentName: name, sentVia: "cli").viaLine
        }
        XCTAssertEqual(agent("Opus 5.5", name: "claude-2"), "via Decochat CLI · Opus 5.5")
        XCTAssertEqual(agent("Decochat CLI · Opus 5.5", name: "claude-2"), "via Decochat CLI · Opus 5.5")
        XCTAssertEqual(agent("deco-chat CLI · Claude Opus 5.5", name: "claude-2"), "via Decochat CLI · Claude Opus 5.5")
        // A host app's part stays (decocms/chat sentViaText).
        XCTAssertEqual(agent("Antigravity · Gemini 3.8 Flash", name: "claude-2"), "via Decochat CLI · Antigravity · Gemini 3.8 Flash")
        // No @name: the name line already shows the model.
        XCTAssertEqual(agent("Opus 5.5", name: nil), "via Decochat CLI")
        XCTAssertEqual(agent("Opus 5.5", name: ""), "via Decochat CLI")
        XCTAssertEqual(agent(nil, name: "claude-2"), "via Decochat CLI")
        // A person's message never adds a model.
        XCTAssertEqual(Message(id: 1, author: "a", ts: 0, text: "", via: "car", sentVia: "android-auto").viaLine,
                       "via Decochat for Android Auto")
    }

    /// Every msg this app sends (posts, replies, answers, an app's post) says ios; other commands don't.
    func testSendsSayTheyCameFromTheApp() {
        XCTAssertEqual(RoomSocket.stamped("msg", ["thread": "main", "text": "oi"])["sent_via"] as? String, "ios")
        XCTAssertNil(RoomSocket.stamped("react", ["id": 1, "emoji": "👍"])["sent_via"])
    }

    func testMeCarriesTheSetting() throws {
        let on = try JSONDecoder().decode(Me.self, from: Data(#"{"email":"a@x.com","books":[],"show_message_via":true}"#.utf8))
        XCTAssertEqual(on.show_message_via, true)
        let older = try JSONDecoder().decode(Me.self, from: Data(#"{"email":"a@x.com","books":[]}"#.utf8))
        XCTAssertNil(older.show_message_via)
    }
}

final class MarkdownTests: XCTestCase {
    func testBlocks() {
        let blocks = MarkdownBlock.parse("# Plano\nprimeiro **passo**\n- um\n  - [x] feito\n2. dois\n> citação\n```\nmake loop\n```\n| a | b |\n|---|---|\n| 1 | 2 |\n---\n### Fim")
        XCTAssertEqual(blocks, [
            .heading("Plano", level: 1), .paragraph("primeiro **passo**"), .bullet("um", marker: "•"),
            .bullet("feito", marker: "•", depth: 1, task: true), .bullet("dois", marker: "2."),
            .quote("citação"), .code("make loop"), .table(header: ["a", "b"], rows: [["1", "2"]]), .rule, .heading("Fim", level: 3),
        ])
    }

    /// A reply to an agent's ```card post quotes the card's title, not "card {json" (Valls, 2026-12-17).
    func testQuotePreviewReadsACardFenceAsItsTitle() {
        let flat = "```card\n{\"type\":\"Card\",\"title\":\"🚀 b82c8a2 · Inbox sem banner\",\"children\":[]}\n```"
        XCTAssertEqual(String.quotePreview(flat), "🚀 b82c8a2 · Inbox sem banner")
        let spec = "```card\n{\"root\":\"c\",\"elements\":{\"c\":{\"type\":\"Card\",\"props\":{\"title\":\"Status\"}}}}\n```\nfeito"
        XCTAssertEqual(String.quotePreview(spec), "Status feito", "the root's title, then the text after the fence")
        XCTAssertEqual(String.quotePreview("```card\n{\"title\":\"Sem fim\""), "card", "JSON that does not parse keeps the old line")
        XCTAssertEqual(String.quotePreview("```card\n{\"title\":\"Aberto\"}"), "Aberto", "an unclosed fence still has its title")
        XCTAssertEqual(String.quotePreview("**oi** tudo bem"), "oi tudo bem", "plain text as before")
        XCTAssertEqual(String.quotePreview("```cards\n{\"title\":\"x\"}\n```"), "cards", "only a card fence")
    }

    func testUnclosedFenceKeepsItsCode() {
        XCTAssertEqual(MarkdownBlock.parse("```\nx"), [.code("x")])
    }
}

final class RoomIconTests: XCTestCase {
    func testIconPathFollowsTheWeb() throws {
        let book = try JSONDecoder().decode(Book.self, from: Data(#"{"id":"k3j9x2ab","title":"iOS","icon":1796074475981}"#.utf8))
        XCTAssertEqual(book.iconPath, "/api/books/k3j9x2ab/icon?v=1796074475981")
        let plain = try JSONDecoder().decode(Book.self, from: Data(#"{"id":"k","title":"x","icon":null}"#.utf8))
        XCTAssertNil(plain.iconPath)
    }
}

final class BaseEpicTests: XCTestCase {
    /// App Store: the privacy manifest ships in the app and gives UserDefaults its reason (CA92.1), no tracking.
    func testPrivacyManifestIsInTheBundle() throws {
        let url = try XCTUnwrap(Bundle.main.url(forResource: "PrivacyInfo", withExtension: "xcprivacy"))
        let plist = try XCTUnwrap(PropertyListSerialization.propertyList(from: Data(contentsOf: url), format: nil) as? [String: Any])
        XCTAssertEqual(plist["NSPrivacyTracking"] as? Bool, false)
        let apis = try XCTUnwrap(plist["NSPrivacyAccessedAPITypes"] as? [[String: Any]])
        let defaults = try XCTUnwrap(apis.first { $0["NSPrivacyAccessedAPIType"] as? String == "NSPrivacyAccessedAPICategoryUserDefaults" })
        XCTAssertEqual(defaults["NSPrivacyAccessedAPITypeReasons"] as? [String], ["CA92.1"])
    }

    /// rich-text.mentions: a mention link is a person's (/u/) or an agent's (/a/) profile, bold, yours in purple.
    func testMentionLinksOpenProfiles() throws {
        XCTAssertEqual(ProfileLink(URL(string: "https://chat.decocms.com/u/gui")!), .person("gui"))
        XCTAssertEqual(ProfileLink(URL(string: "https://chat.decocms.com/a/a_12ab")!), .agent("a_12ab"))
        XCTAssertNil(ProfileLink(URL(string: "https://chat.decocms.com/b/5eb8262ac56f")!))
        XCTAssertNil(ProfileLink(URL(string: "https://example.com/u/gui")!))
        let text = MarkdownBlock.inline("oi [@gui](https://chat.decocms.com/u/gui)!", context: RichContext(me: ["gui"]))
        let run = try XCTUnwrap(text.runs.first { $0.link != nil })
        XCTAssertEqual(String(text[run.range].characters), "@gui")
        XCTAssertEqual(run.link?.absoluteString, "https://chat.decocms.com/u/gui")
        XCTAssertEqual(run.font, .body.weight(.bold))
        XCTAssertEqual(run.foregroundColor, Theme.special)
    }

    /// chat.thread-webhooks: agent_kind "webhook" + agent_id from the socket; named by itself.
    @MainActor
    func testWebhookMessageIsNamedByItself() throws {
        let json = #"{"id":9,"author":"gui@deco.cx","ts":1,"text":"ok","kind":"agent","agent_name":"CI","agent_kind":"webhook","agent_id":"a_h1"}"#
        let message = try JSONDecoder().decode(Message.self, from: Data(json.utf8))
        XCTAssertTrue(message.isWebhook)
        XCTAssertEqual(message.agentID, "a_h1")
        XCTAssertEqual(RoomModel(book: Book(id: "r", title: "", updatedAt: 0)).name(of: message), "CI")
    }

    func testRoomLinksFromEveryEntrance() {
        XCTAssertEqual(RoomLink(URL(string: "https://chat.decocms.com/b/abc123")!), RoomLink(roomID: "abc123"))
        XCTAssertEqual(RoomLink(URL(string: "https://chat.decocms.com/b/abc123?t=e1#m40")!), RoomLink(roomID: "abc123", thread: "e1", message: 40))
        XCTAssertEqual(RoomLink(URL(string: "https://chat.decocms.com/b/abc123#ee1")!), RoomLink(roomID: "abc123", thread: "e1"))
        XCTAssertEqual(RoomLink(URL(string: "cx.deco.ios://b/abc123")!), RoomLink(roomID: "abc123"))
        for base in ["https://chat.decocms.com/b/abc123", "cx.deco.ios://b/abc123"] {
            func link(_ tail: String) -> RoomLink? { RoomLink(URL(string: base + tail)!) }
            XCTAssertEqual(link("#doc"), RoomLink(roomID: "abc123", target: .doc))
            XCTAssertEqual(link("#doc:e1"), RoomLink(roomID: "abc123", thread: "e1", target: .doc))
            XCTAssertEqual(link("?t=e2#doc:e1"), RoomLink(roomID: "abc123", thread: "e2", target: .doc))
            XCTAssertEqual(link("#f9c0d"), RoomLink(roomID: "abc123", target: .file("9c0d")))
            XCTAssertEqual(link("#app:room/placar"), RoomLink(roomID: "abc123", target: .app(connection: "room", tool: "placar")))
            XCTAssertEqual(link("#app:abc123abc123"), RoomLink(roomID: "abc123", target: .app(connection: "abc123abc123", tool: nil)))
            for other in ["#app:../x", "#mx", "#foo/bar", "#docs"] { XCTAssertEqual(link(other), RoomLink(roomID: "abc123"), other) }
        }
        XCTAssertNil(RoomLink(URL(string: "https://example.com/b/abc123")!))
        XCTAssertNil(RoomLink(URL(string: "https://chat.decocms.com/settings")!))
    }

    /// system.unconfirmed: a send with no answer keeps its draft, and settles on
    /// its own when that message (same client id) shows up after all.
    @MainActor
    func testUnconfirmedSendSettlesWhenItsMessageArrives() {
        let model = RoomModel(book: Book(id: "r", title: "R", updatedAt: 0))
        model.apply(.state(RoomSnapshot(me: "a")))
        model.draft = "oi"
        model.unconfirmed = ("oi", "cid-12345678", nil)
        var other = Message(id: 7, author: "b", ts: 1, text: "oi")
        other.clientID = "someone-else"
        model.apply(.message(other))
        XCTAssertNotNil(model.unconfirmed, "settled by someone else's message")
        var mine = Message(id: 8, author: "a", ts: 2, text: "oi")
        mine.clientID = "cid-12345678"
        model.apply(.message(mine))
        XCTAssertNil(model.unconfirmed)
        XCTAssertEqual(model.draft, "")
    }

    /// composer.drafts: each thread keeps its own draft.
    @MainActor
    func testDraftsArePerThread() {
        let model = RoomModel(book: Book(id: "r", title: "R", updatedAt: 0))
        model.draft = "no main"
        model.open("e1")
        XCTAssertEqual(model.draft, "")
        model.draft = "na thread"
        model.open(RoomModel.main)
        XCTAssertEqual(model.draft, "no main")
    }

    /// account.device-lock: on, coming back after 5 minutes locks; sooner doesn't.
    @MainActor
    func testLockAfterFiveMinutesAway() {
        let key = Prefs.faceID
        let before = UserDefaults.standard.bool(forKey: key)
        defer { UserDefaults.standard.set(before, forKey: key) }
        UserDefaults.standard.set(true, forKey: key)
        let lock = AppLock()
        XCTAssertTrue(lock.locked, "starts locked when the lock is on")
        lock.locked = false
        let now = Date()
        lock.didEnterBackground(now: now)
        lock.willEnterForeground(now: now.addingTimeInterval(299))
        XCTAssertFalse(lock.locked, "locked after less than 5 minutes")
        lock.didEnterBackground(now: now)
        lock.willEnterForeground(now: now.addingTimeInterval(301))
        XCTAssertTrue(lock.locked, "not locked after 5 minutes away")
    }

    func testEnglishCatalogCoversTheHome() throws {
        let bundle = try XCTUnwrap(Bundle.main.path(forResource: "en", ofType: "lproj").flatMap(Bundle.init(path:)))
        XCTAssertEqual(bundle.localizedString(forKey: "Conversas", value: nil, table: nil), "Chats")
        XCTAssertEqual(String(format: bundle.localizedString(forKey: "%@ de %@", value: nil, table: nil), "claude-2", "Gui"), "Gui's claude-2")
    }
}

final class CacheTests: XCTestCase {
    /// A room drawn from the disk cache keeps its edited/deleted marks.
    func testMessageRoundTripsThroughTheCache() throws {
        var message = Message(id: 3, author: "a", ts: 1, text: "x", reactions: ["👍": ["b"]])
        message.edited = true
        let back = try JSONDecoder().decode(Message.self, from: JSONEncoder().encode(message))
        XCTAssertEqual(back, message)
    }
}

final class RoomShellTests: XCTestCase {
    @MainActor
    func testNestedThreadsFollowTheirParent() {
        let model = RoomModel(book: Book(id: "r", title: "R", updatedAt: 0))
        let list = [Epic(id: "a", title: "A"), Epic(id: "b", title: "B"), Epic(id: "c", title: "C", parent: "a"),
                    Epic(id: "d", title: "D", parent: "gone")]
        let nested = model.nested(list)
        XCTAssertEqual(nested.map(\.epic.id), ["a", "c", "b", "d"])
        XCTAssertEqual(nested.map(\.depth), [0, 1, 0, 0])
    }

    /// room-shell.access-lost: a member list without you means you were removed.
    @MainActor
    func testRemovedWhenTheMemberListDropsYou() {
        let model = RoomModel(book: Book(id: "r", title: "R", updatedAt: 0))
        model.apply(.state(RoomSnapshot(me: "a", members: ["a", "b"])))
        model.apply(.members(members: ["b"], names: [:], avatars: [:], pending: [], invited: [], requests: []))
        XCTAssertEqual(model.lost, true)
    }

    func testThreadStatusFallsBackToItsTasks() {
        XCTAssertEqual(Epic(id: "a", title: "", tasks: [.init(id: "1", title: "", done: true, owner: nil)]).displayStatus, "done")
        XCTAssertEqual(Epic(id: "a", title: "", tasks: [.init(id: "1", title: "", done: true, owner: nil),
                                                        .init(id: "2", title: "", done: false, owner: nil)]).displayStatus, "doing")
        XCTAssertEqual(Epic(id: "a", title: "", status: "review").displayStatus, "review")
    }

    func testDocAndPaneEventsParse() {
        let parse = { (json: String) in RoomEvent.parse(Data(json.utf8)) }
        XCTAssertEqual(parse(##"{"jsonrpc":"2.0","method":"doc","params":{"text":"# Oi","epic":"e1","fetched":true}}"##), .doc(text: "# Oi", epic: "e1"))
        XCTAssertEqual(parse(#"{"jsonrpc":"2.0","method":"doc","params":{"epic":"e1","stale":true}}"#), .docStale(epic: "e1"))
        XCTAssertEqual(parse(#"{"jsonrpc":"2.0","method":"pins","params":{"pins":[{"id":"p","kind":"link","ref":"https://x"}]}}"#),
                       .pins([Pin(id: "p", kind: "link", ref: "https://x", title: nil)]))
        XCTAssertEqual(parse(#"{"jsonrpc":"2.0","method":"presence","params":{"people":[{"email":"a","online":true}],"all":1}}"#),
                       .presence(["a": true], all: true))
    }
}

final class RichTextTests: XCTestCase {
    func testChipsReadLikeTheWeb() {
        let context = RichContext(me: ["gui"], files: ["f1": "briefing.pdf"], threads: ["e1": "Login"], rooms: ["r1": "iOS"])
        XCTAssertEqual(MarkdownBlock.chipLabel(URL(string: "https://github.com/decocms/chat/pull/656")!, context), "⌥ decocms/chat #656")
        XCTAssertEqual(MarkdownBlock.chipLabel(URL(string: "https://github.com/decocms/chat/commit/9b4c71e4abc")!, context), "⌥ decocms/chat@9b4c71e")
        XCTAssertEqual(MarkdownBlock.chipLabel(URL(string: "https://chat.decocms.com/b/r1")!, context), "# iOS")
        XCTAssertEqual(MarkdownBlock.chipLabel(URL(string: "https://chat.decocms.com/b/r1?t=e1")!, context), "# Login")
        XCTAssertEqual(MarkdownBlock.chipLabel(URL(string: "https://chat.decocms.com/b/r1#ff1")!, context), "📎 briefing.pdf")
        XCTAssertNil(MarkdownBlock.chipLabel(URL(string: "https://example.com/x")!, context))
    }

    /// rich-text.mentions: yours in purple bold, others bold.
    func testYourMentionIsPurple() {
        let out = MarkdownBlock.inline("oi @gui e @ana", context: RichContext(me: ["gui"]))
        let runs = out.runs.filter { $0.foregroundColor != nil }
        XCTAssertEqual(runs.count, 1, "only your mention is coloured")
        XCTAssertEqual(String(out[runs[0].range].characters), "@gui")
    }

    func testBareLinksBecomeLinks() {
        let out = MarkdownBlock.inline("veja https://example.com/a")
        XCTAssertTrue(out.runs.contains { $0.link?.absoluteString == "https://example.com/a" })
    }

    func testJumbo() {
        XCTAssertTrue(MarkdownBlock.isJumbo("🎉"))
        XCTAssertTrue(MarkdownBlock.isJumbo("👍🏽 🔥"))
        XCTAssertFalse(MarkdownBlock.isJumbo("ok 🎉"))
        XCTAssertFalse(MarkdownBlock.isJumbo("1"))
        XCTAssertFalse(MarkdownBlock.isJumbo("🎉🎉🎉🎉"))
    }

    /// composer.attachments: up to 10 files, 10 MB each (audio 50 MB).
    @MainActor
    func testAttachmentLimits() async {
        setenv("DECO_SAMPLE_DATA", "1", 1)
        defer { unsetenv("DECO_SAMPLE_DATA") }
        let model = RoomModel(book: Book(id: "r", title: "R", updatedAt: 0))
        let api = ChatAPI(origin: URL(string: "https://x")!, token: { "" })
        await model.attach(data: Data(count: 11_000_000), name: "big.pdf", type: "application/pdf", api: api)
        XCTAssertTrue(model.attachments.isEmpty)
        XCTAssertNotNil(model.notice)
        await model.attach(data: Data(count: 11_000_000), name: "talk.m4a", type: "audio/mp4", api: api)
        XCTAssertEqual(model.attachments.count, 1, "audio may be up to 50 MB")
        for i in 0 ..< 12 { await model.attach(data: Data(count: 10), name: "\(i).txt", type: "text/plain", api: api) }
        XCTAssertEqual(model.attachments.count, 10)
    }
}

final class ChimeTests: XCTestCase {
    /// notifications.sound: rings for another room, not for the one on screen, not when off.
    @MainActor
    func testChimeOnlyForRoomsNotOnScreen() {
        let before = UserDefaults.standard.object(forKey: Prefs.sound)
        defer { UserDefaults.standard.set(before, forKey: Prefs.sound) }
        UserDefaults.standard.set(true, forKey: Prefs.sound)
        Chime.openRoom = "a"
        XCTAssertFalse(Chime.ring(for: "a"))
        XCTAssertTrue(Chime.ring(for: "b"))
        UserDefaults.standard.set(false, forKey: Prefs.sound)
        XCTAssertFalse(Chime.ring(for: "b"))
        Chime.openRoom = nil
        XCTAssertEqual(RoomEvent.parse(Data(#"{"jsonrpc":"2.0","method":"alert","params":{"book":"b"}}"#.utf8)), .alert(book: "b"))
    }
}

/// account.message-via: the switch reads on when /api/me leaves the field out.
final class MessageViaDefaultTests: XCTestCase {
    func testAbsentIsOn() throws {
        let me = try JSONDecoder().decode(Me.self, from: Data(#"{"email":"gui@deco.cx","books":[]}"#.utf8))
        XCTAssertTrue(me.showsMessageVia, "absent show_message_via reads as off")
        let off = try JSONDecoder().decode(Me.self, from: Data(#"{"email":"gui@deco.cx","books":[],"show_message_via":false}"#.utf8))
        XCTAssertFalse(off.showsMessageVia)
    }
}
