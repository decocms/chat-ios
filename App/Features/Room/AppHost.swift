import SwiftUI
import WebKit

/// Where an app comes from: a room app (`apps/<name>.html`) or a connection's.
enum AppSource: Hashable, Identifiable {
    case room(name: String, fileID: String)
    /// `args`: its default arguments (apps.default-args, a doc marker's or a link's `?a=b`).
    case connection(id: String, tool: String, title: String, args: [String: String] = [:])

    var id: String {
        switch self {
        case let .room(name, _): "room/\(name)"
        case let .connection(id, tool, _, args): args.isEmpty ? "\(id)/\(tool)" : "\(id)/\(tool)?\(AppArgs.format(args))"
        }
    }

    var isConnection: Bool { if case .connection = self { true } else { false } }

    var title: String {
        switch self {
        case let .room(name, _): name
        case let .connection(_, _, title, _): title
        }
    }
}

/// apps.run + apps.consent: hosts an MCP App in a web view and answers its
/// JSON-RPC (MCP Apps: ui/initialize, tools/call, ui/message, ui/open-link,
/// ui/update-model-context, ui/request-display-mode). Writes the app wants to
/// make as you — posting, creating or moving a task, opening a link, using a
/// connection — ask Permitir / Cancelar first.
@MainActor
@Observable
final class AppHost {
    struct Consent: Identifiable {
        let id = UUID()
        let what: String
        let detail: String
        let answer: (Bool) -> Void
    }

    let source: AppSource
    let model: RoomModel
    let api: ChatAPI
    var html: String?
    var error: String?
    var height: CGFloat = 360
    /// The tallest the page may ask for: a chat embed stays within 420 pt / 55% of the screen (chat.embeds).
    var maxHeight: CGFloat = 900
    var fullscreen = false
    var consent: Consent?
    /// A `ui/message` whose every text block asks for a draft (`_meta` "deco-chat/compose",
    /// old "vibebook/compose"): blocks with a reference `{label}` become quotes, the rest
    /// the field's text. At most 4000 characters. Nil = the message is a post.
    nonisolated static func appDraft(_ blocks: [[String: Any]]) -> (text: String, quotes: [RoomModel.Quote])? {
        func meta(_ block: [String: Any]) -> [String: Any] { block["_meta"] as? [String: Any] ?? [:] }
        func flag(_ value: Any?) -> Bool { (value as? Bool) == true || (value as? String) == "true" }
        guard !blocks.isEmpty, blocks.allSatisfy({ flag(meta($0)["deco-chat/compose"]) || flag(meta($0)["vibebook/compose"]) }) else { return nil }
        var room = 4000
        var quotes: [RoomModel.Quote] = []
        var lines: [String] = []
        for block in blocks {
            let reference = (meta(block)["deco-chat/reference"] ?? meta(block)["vibebook/reference"]) as? [String: Any]
            let label = (reference?["label"] as? String)?
                .replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
                .trimmingCharacters(in: .whitespaces).prefix(120)
            let text = String((block["text"] as? String ?? "").prefix(max(room, 0)))
            room -= text.count
            if let label, !label.isEmpty {
                if !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    quotes.append(.init(label: String(label), text: text.trimmingCharacters(in: .whitespacesAndNewlines)))
                }
            } else {
                lines.append(text)
            }
        }
        let text = lines.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
        return (text, quotes)
    }

    /// Set by the view so the host can answer the page.
    var deliver: (String) -> Void = { _ in }
    private var firstResult: Any = [:]
    /// The opening call's input: the default args the tool takes (apps.default-args).
    private var toolInput: [String: Any] = [:]
    @ObservationIgnored private var audioTail: Task<Void, Never>?
    private var page = UUID()

    init(source: AppSource, model: RoomModel, api: ChatAPI) {
        self.source = source
        self.model = model
        self.api = api
    }

    func load() async {
        page = UUID()
        error = nil
        do {
            switch source {
            case let .room(name, fileID):
                html = HomeModel.usesSampleData ? Self.sampleApp(name) : String(decoding: try await api.file(model.book.id, fileID), as: UTF8.self)
                firstResult = Self.textResult(roomRead())
            case let .connection(id, tool, _, args):
                let ui = try await api.appUI(model.book.id, connection: id, tool: tool)
                html = ui.html
                // Default args: only the keys the tool's inputSchema declares (all when it declares none), web AppFrame.
                toolInput = AppArgs.input(args, schema: ui.inputSchema)
                firstResult = (try? await api.callTool(model.book.id, connection: id, name: tool, arguments: toolInput)) ?? [:]
            }
        } catch let failure as APIError where failure.status == 401 {
            error = String(localized: "Entre na conexão pra usar este app.")
        } catch let failure as APIError where [403, 404].contains(failure.status) && source.isConnection {
            // A connection the viewer can't reach (another person's "só minha", or gone): doc and message alike.
            error = String(localized: "Você não tem acesso a esse app.")
        } catch {
            // The warnings standard: the failure over the frame, its origin (↻ loads it again): "Não deu para abrir o
            // app.", or "Muitas tentativas". The raw text goes to the log.
            self.error = ErrorText.say(error, String(localized: "Não deu para abrir o app."), context: "app")
        }
    }

    // MARK: JSON-RPC from the page

    func receive(_ json: String) {
        guard let data = json.data(using: .utf8),
              let message = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let method = message["method"] as? String else { return }
        let params = message["params"] as? [String: Any] ?? [:]
        let id = message["id"]
        let currentPage = page
        Task {
            guard currentPage == page else { return }
            if let id {
                do {
                    let result = try await handle(method, params)
                    guard currentPage == page else { return }
                    send(["jsonrpc": "2.0", "id": id, "result": result])
                } catch {
                    // The page gets the catalogue's words, never the server's raw text ("429 Too Many Requests"); too
                    // many calls also shows the room's snackbar.
                    let kind = Snack.actionKind(for: error, failure: String(localized: "Não deu para concluir a ação."),
                                                context: method)
                    if kind == .rateLimited { model.warn(.rateLimited) }
                    let words = Snack.text(kind)
                    send(["jsonrpc": "2.0", "id": id, "error": ["code": -32000, "message": words]])
                }
            } else {
                notify(method, params)
            }
        }
    }

    private func send(_ object: [String: Any]) {
        guard let data = try? JSONSerialization.data(withJSONObject: object) else { return }
        deliver(String(decoding: data, as: UTF8.self))
    }

    private func notify(_ method: String, _ params: [String: Any]) {
        switch method {
        case "ui/notifications/initialized":
            send(["jsonrpc": "2.0", "method": "ui/notifications/tool-input", "params": ["arguments": toolInput]])
            send(["jsonrpc": "2.0", "method": "ui/notifications/tool-result", "params": firstResult])
        case "ui/notifications/size-changed":
            if let h = (params["height"] as? NSNumber)?.doubleValue, h > 40 { height = min(CGFloat(h), maxHeight) }
        default:
            break
        }
    }

    private func handle(_ method: String, _ params: [String: Any]) async throws -> Any {
        switch method {
        case "ui/initialize":
            return [
                "protocolVersion": params["protocolVersion"] as? String ?? "2025-06-18",
                "hostInfo": ["name": "deco.chat iOS", "version": "1"],
                "hostCapabilities": ["openLinks": [:], "serverTools": [:], "logging": [:], "message": ["text": [:]],
                                     "updateModelContext": ["text": [:], "structuredContent": [:]]],
                "hostContext": [
                    "theme": UITraitCollection.current.userInterfaceStyle == .dark ? "dark" : "light",
                    "displayMode": fullscreen ? "fullscreen" : "inline",
                    "availableDisplayModes": ["inline", "fullscreen"],
                    "containerDimensions": ["height": height, "width": UIScreen.main.bounds.width - 32],
                    "locale": Locale.current.language.languageCode?.identifier == "en" ? "en-US" : "pt-BR",
                    "timeZone": TimeZone.current.identifier,
                    "platform": "mobile",
                    "user": ["email": model.me ?? "", "name": model.displayName(model.me ?? "")],
                    "room": ["id": model.book.id, "title": model.title],
                    "toolInfo": ["tool": source.title],
                    "deco-chat/compose": !model.book.isChatChannel,
                ] as [String: Any],
            ]
        case "ping":
            return [String: Any]()
        case "tools/list":
            if case .room = source {
                let tools = model.book.isChatChannel ? ["deco_chat_read"] : Self.roomTools
                return ["tools": tools.map { name -> [String: Any] in
                    if name == "deco_chat_file" {
                        return ["name": name, "annotations": ["readOnlyHint": true],
                                "inputSchema": ["type": "object", "required": ["file_id"],
                                                "properties": ["file_id": ["type": "string", "pattern": "^[a-f0-9]{16}$"]]]]
                    }
                    return ["name": name, "inputSchema": ["type": "object"]]
                }]
            }
            return ["tools": [Any]()]
        case "tools/call":
            let name = params["name"] as? String ?? ""
            let arguments = params["arguments"] as? [String: Any] ?? [:]
            switch source {
            case let .connection(id, _, _, _):
                return try await api.callTool(model.book.id, connection: id, name: name, arguments: arguments)
            case .room:
                return try await runRoomTool(name, arguments)
            }
        case "ui/message":
            guard !model.book.isChatChannel else { throw Self.receiveOnly }
            let blocks = (params["content"] as? [[String: Any]] ?? []).filter { $0["type"] as? String == "text" }
            let text = blocks.compactMap { $0["text"] as? String }.joined(separator: "\n")
            if let draft = Self.appDraft(blocks) {
                // composer.app-reference: into the composer, nothing sent: text after a blank line, quotes as chips.
                if !draft.text.isEmpty {
                    let current = model.draft.trimmingCharacters(in: .whitespacesAndNewlines)
                    model.draft = current.isEmpty ? draft.text : current + "\n\n" + draft.text
                }
                model.threadQuotes = Array((model.threadQuotes + draft.quotes).prefix(8))
                return [String: Any]()
            }
            guard await ask(String(localized: "postar"), text) else { throw APIError(status: 403, message: "cancelado") }
            await model.command("msg", ["thread": model.thread, "text": text, "files": [String](), "client_id": UUID().uuidString])
            return [String: Any]()
        case "ui/open-link":
            guard let raw = params["url"] as? String, let url = URL(string: raw), url.scheme?.hasPrefix("http") == true else {
                throw APIError(status: 400, message: "só links http(s)")
            }
            guard await ask(String(localized: "abrir um link"), raw) else { throw APIError(status: 403, message: "cancelado") }
            await UIApplication.shared.open(url)
            return [String: Any]()
        case "ui/update-model-context":
            if case let .connection(id, tool, _, _) = source {
                let text = (params["content"] as? [[String: Any]])?.compactMap { $0["text"] as? String }.joined(separator: "\n") ?? ""
                try await api.setAppContext(model.book.id, connection: id, tool: tool, text: text)
            }
            return [String: Any]()
        case "ui/request-display-mode":
            let mode = params["mode"] as? String ?? "inline"
            fullscreen = mode == "fullscreen"
            return ["mode": mode]
        default:
            throw APIError(status: 404, message: "método \(method) não suportado")
        }
    }

    /// Asks the person; true when they allow it.
    private func ask(_ what: String, _ detail: String) async -> Bool {
        await withCheckedContinuation { continuation in
            consent = Consent(what: what, detail: detail) { allowed in
                continuation.resume(returning: allowed)
            }
        }
    }

    // MARK: Room tools (what a room app can do, as the web's tools.ts)

    static let roomTools = ["deco_chat_read", "deco_chat_file", "deco_chat_post", "deco_chat_add_task", "deco_chat_task_status",
                            "deco_chat_connections", "deco_chat_call_connection"]

    private static let receiveOnly = APIError(status: 403, message: "this conversation is receive-only")

    private func runRoomTool(_ name: String, _ args: [String: Any]) async throws -> Any {
        if model.book.isChatChannel, name != "deco_chat_read" { throw Self.receiveOnly }
        switch name {
        case "deco_chat_file":
            let id = args["file_id"] as? String ?? ""
            let prior = audioTail, current = page, room = model.book.id
            let read = Task { () throws -> (String, Data) in
                await prior?.value
                guard current == page, room == model.book.id else { throw CancellationError() }
                return try await api.roomAudio(room, id: id)
            }
            audioTail = Task { _ = await read.result }
            do {
                let (type, data) = try await read.value
                guard current == page, room == model.book.id else { throw CancellationError() }
                var result = Self.textResult(["file_id": id, "type": type, "size": data.count])
                result["_decoAudioBase64"] = data.base64EncodedString()
                return result
            } catch {
                return ["isError": true, "content": [["type": "text", "text": "audio unavailable"]]]
            }
        case "deco_chat_read":
            return Self.textResult(roomRead(thread: args["thread"] as? String, limit: args["limit"] as? Int ?? 50))
        case "deco_chat_post":
            let text = args["text"] as? String ?? ""
            guard await ask(String(localized: "postar"), text) else { throw APIError(status: 403, message: "cancelado") }
            await model.command("msg", ["thread": args["thread"] as? String ?? model.thread, "text": text, "files": [String](),
                                        "client_id": UUID().uuidString])
            return Self.textResult(["ok": true])
        case "deco_chat_add_task":
            let title = args["title"] as? String ?? ""
            let epic = args["epic_id"] as? String
            let where_ = epic.flatMap { id in model.epics.first { $0.id == id }?.title } ?? String(localized: "sala principal")
            guard await ask(String(localized: "criar uma tarefa"), "\(where_): \(title)") else { throw APIError(status: 403, message: "cancelado") }
            await model.command("task.add", ["epic": epic ?? "", "title": title])
            return Self.textResult(["ok": true])
        case "deco_chat_task_status":
            let id = args["task_id"] as? String ?? ""
            let status = args["status"] as? String ?? ""
            let title = model.epics.flatMap(\.tasks).first { $0.id == id }?.title ?? id
            guard await ask(String(localized: "mover uma tarefa"), "\(title) → \(status)") else { throw APIError(status: 403, message: "cancelado") }
            await model.command("task.status", ["id": id, "status": status])
            return Self.textResult(["ok": true])
        case "deco_chat_connections":
            let list = (try? await api.connections(model.book.id)) ?? []
            return Self.textResult(list.map { ["id": $0.id, "title": $0.title, "scope": $0.scope, "tools": $0.tools.map(\.name)] })
        case "deco_chat_call_connection":
            let cid = args["connection_id"] as? String ?? ""
            let tool = args["tool"] as? String ?? ""
            let arguments = args["arguments"] as? [String: Any] ?? [:]
            let json = (try? JSONSerialization.data(withJSONObject: arguments)).map { String(decoding: $0, as: UTF8.self) } ?? "{}"
            guard await ask(String(localized: "usar \(tool) em \(cid)"), json) else { throw APIError(status: 403, message: "cancelado") }
            return try await api.callTool(model.book.id, connection: cid, name: tool, arguments: arguments)
        default:
            throw APIError(status: 404, message: "tool \(name) desconhecida")
        }
    }

    private func roomRead(thread: String? = nil, limit: Int = 50) -> [String: Any] {
        let messages = model.messages(in: thread ?? model.thread).suffix(max(0, min(limit, 100))).map {
            ["id": $0.id, "from": model.displayName($0.author), "agent": $0.isAgent, "text": $0.text, "at": $0.ts] as [String: Any]
        }
        return [
            "room": ["id": model.book.id, "title": model.title],
            "me": model.me ?? "",
            "members": model.members,
            "doc": model.docs[model.docKey] ?? "",
            "epics": model.epics.map { epic in
                ["id": epic.id, "title": epic.title,
                 "tasks": epic.tasks.map { ["id": $0.id, "title": $0.title, "status": $0.done ? "done" : "todo", "owner": $0.owner ?? ""] }]
            },
            "messages": Array(messages),
        ]
    }

    static func textResult(_ value: Any) -> [String: Any] {
        let text = (try? JSONSerialization.data(withJSONObject: value)).map { String(decoding: $0, as: UTF8.self) } ?? "{}"
        return ["content": [["type": "text", "text": text]], "structuredContent": value]
    }

    /// For the UI tests: a tiny MCP App that initializes, reads the room and posts.
    static func sampleApp(_ name: String) -> String {
        """
        <html><body style="font:16px -apple-system"><h3 id="t">\(name)</h3><p id="s">carregando</p>
        <button id="post" onclick="call('tools/call',{name:'deco_chat_post',arguments:{text:'oi do app'}}).then(()=>{document.getElementById('s').textContent='postado'})">Postar</button>
        <script>
        let n=0; const waits={};
        function call(method,params){const id=++n;window.parent.postMessage({jsonrpc:'2.0',id,method,params},'*');return new Promise(r=>waits[id]=r)}
        window.addEventListener('message',e=>{const m=e.data;if(m.id&&waits[m.id]){waits[m.id](m.result);delete waits[m.id]}
          if(m.method==='ui/notifications/tool-result'){document.getElementById('s').textContent='sala: '+JSON.parse(m.params.content[0].text).room.title}});
        call('ui/initialize',{protocolVersion:'2025-06-18'}).then(()=>window.parent.postMessage({jsonrpc:'2.0',method:'ui/notifications/initialized'},'*'));
        </script></body></html>
        """
    }
}

/// The web view for an app, with the bridge shim: the page's
/// `window.parent.postMessage` reaches the host; the host's answers arrive
/// as `message` events from the page's own window (so `event.source === parent`).
struct AppWebView: UIViewRepresentable {
    let host: AppHost
    var scrolls = true

    static let shim = """
    (function(){
      const native = window.postMessage.bind(window);
      window.postMessage = function(m){ try { window.webkit.messageHandlers.deco.postMessage(JSON.stringify(m)); } catch(e) {} };
      function unpack(m){
        const r=m&&m.result;
        if(r&&typeof r._decoAudioBase64==='string'&&r.structuredContent){
          const s=r._decoAudioBase64, parts=[];
          delete r._decoAudioBase64;
          for(let i=0;i<s.length;i+=131072){
            const raw=atob(s.slice(i,i+131072)), bytes=new Uint8Array(raw.length);
            for(let j=0;j<raw.length;j++)bytes[j]=raw.charCodeAt(j);
            parts.push(bytes);
          }
          r.structuredContent.blob=new Blob(parts,{type:r.structuredContent.type});
        }
        return m;
      }
      window.__decoDeliver = function(json){ native(unpack(JSON.parse(json)), '*'); };
    })();
    """

    func makeCoordinator() -> Coordinator { Coordinator(host: host) }

    func makeUIView(context: Context) -> WKWebView {
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .nonPersistent()
        // apps.room-media (web AppFrame allow="autoplay"): the app's audio and video play in its frame, on their own.
        config.allowsInlineMediaPlayback = true
        config.mediaTypesRequiringUserActionForPlayback = []
        let controller = WKUserContentController()
        controller.addUserScript(WKUserScript(source: Self.shim, injectionTime: .atDocumentStart, forMainFrameOnly: true))
        controller.add(context.coordinator, name: "deco")
        config.userContentController = controller
        let view = WKWebView(frame: .zero, configuration: config)
        view.isOpaque = false
        // In the chat the page is as tall as it asks (up to its cap): a drag over it scrolls the chat, not the page.
        view.scrollView.isScrollEnabled = scrolls
        view.accessibilityIdentifier = A11y.Apps.web
        context.coordinator.view = view
        host.deliver = { [weak view] json in
            let escaped = json.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "'", with: "\\'")
                .replacingOccurrences(of: "\n", with: "\\n").replacingOccurrences(of: "\u{2028}", with: "\\u2028")
            view?.evaluateJavaScript("window.__decoDeliver('\(escaped)')")
        }
        return view
    }

    func updateUIView(_ view: WKWebView, context: Context) {
        guard let html = host.html, context.coordinator.loaded != html else { return }
        context.coordinator.loaded = html
        view.loadHTMLString(html, baseURL: nil)
    }

    final class Coordinator: NSObject, WKScriptMessageHandler {
        let host: AppHost
        weak var view: WKWebView?
        var loaded: String?
        init(host: AppHost) { self.host = host }

        func userContentController(_: WKUserContentController, didReceive message: WKScriptMessage) {
            guard message.frameInfo.isMainFrame, let json = message.body as? String else { return }
            Task { @MainActor in host.receive(json) }
        }
    }
}

/// One app on screen: Expandir / Recarregar, and the consent sheet.
struct AppFrame: View {
    @State var host: AppHost
    var allowsSharing = false
    @State private var reloads = 0

    private var shareFile: String? {
        guard allowsSharing, case let .room(_, fileID) = host.source, let file = host.model.file(fileID),
              AppShareLink.appName(file.name, type: file.type) != nil else { return nil }
        return fileID
    }

    var body: some View {
        VStack(spacing: 6) {
            HStack {
                Text(host.source.title).font(.inter(.subheadline).weight(.semibold))
                Spacer()
                if let shareFile {
                    AppShareButton(file: shareFile, model: host.model, api: host.api, placement: "viewer")
                }
                Button { reloads += 1; Task { await host.load() } } label: { Image(systemName: "arrow.clockwise") }
                    .accessibilityLabel("Recarregar").accessibilityIdentifier(A11y.Apps.reload)
                Button { host.fullscreen = true } label: { Image(systemName: "arrow.up.left.and.arrow.down.right") }
                    .accessibilityLabel("Expandir").accessibilityIdentifier(A11y.Apps.expand)
            }
            if let error = host.error {
                Text(error).font(.inter(.footnote)).foregroundStyle(Theme.destructive).frame(maxWidth: .infinity, alignment: .leading)
            }
            AppWebView(host: host, scrolls: host.maxHeight > 600).id(reloads).frame(height: host.height)
                .clipShape(RoundedRectangle(cornerRadius: 10))
                .overlay(RoundedRectangle(cornerRadius: 10).stroke(Theme.border))
        }
        .task { await host.load() }
        .fullScreenCover(isPresented: $host.fullscreen) {
            NavigationStack {
                AppWebView(host: host).id(reloads).ignoresSafeArea(edges: .bottom)
                    .toolbar {
                        if let shareFile {
                            AppShareButton(file: shareFile, model: host.model, api: host.api, placement: "fullscreen")
                        }
                        Button("Fechar") { host.fullscreen = false }.accessibilityIdentifier(A11y.Apps.closeFull)
                    }
            }
        }
        .alert(item: $host.consent) { consent in
            Alert(title: Text("Este app quer \(consent.what), como você:"), message: Text(consent.detail),
                  primaryButton: .default(Text("Permitir")) { consent.answer(true) },
                  secondaryButton: .cancel(Text("Cancelar")) { consent.answer(false) })
        }
    }
}
