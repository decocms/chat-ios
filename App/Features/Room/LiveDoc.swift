import SwiftUI
import WebKit

/// What the live editor says about its connection (y-websocket's `status` and `sync`).
enum LiveDocStatus { case connecting, connected, disconnected }

/// The editor page's sockets, opened by the app (documents.edit, as chat-android LiveDoc.kt `DocSocketBridge`): the
/// page asks for one with `open`, the app connects with the person's Bearer and passes bytes both ways as base64. Only
/// `/yjs/<room>` or `/yjs/<room>~<epic>` on our server: the page can't send the Bearer anywhere else.
@MainActor
final class DocSocketBridge {
    private let origin: URL
    private let token: () async throws -> String
    private let session = URLSession(configuration: .ephemeral)
    private var sockets: [Int: URLSessionWebSocketTask] = [:]
    /// Runs a line of JS in the page.
    var deliver: (String) -> Void = { _ in }

    init(origin: URL, token: @escaping () async throws -> String) {
        self.origin = origin
        self.token = token
    }

    /// `/yjs/<room>` or `/yjs/<room>~<epic>`, from the URL the page built; nil for anything else.
    nonisolated static func path(of url: String) -> String? {
        guard let path = URLComponents(string: url)?.percentEncodedPath,
              path.wholeMatch(of: /\/yjs\/[A-Za-z0-9]+(~[A-Za-z0-9_-]+)?/) != nil else { return nil }
        return path
    }

    func open(_ id: Int, url: String) {
        guard let path = Self.path(of: url), var parts = URLComponents(url: origin, resolvingAgainstBaseURL: false) else {
            deliver("__decoWs.close(\(id),4403)")
            return
        }
        parts.scheme = parts.scheme == "http" ? "ws" : "wss"
        parts.percentEncodedPath = path
        parts.query = nil
        guard let target = parts.url else { return }
        Task {
            guard let bearer = try? await token() else { deliver("__decoWs.close(\(id),1006)"); return }
            var request = URLRequest(url: target)
            request.setValue("Bearer \(bearer)", forHTTPHeaderField: "authorization")
            let task = session.webSocketTask(with: request)
            sockets[id] = task
            task.resume()
            receive(id, task, opened: false)
        }
    }

    /// URLSessionWebSocketTask says it is open with its first frame or a ping's answer: y-websocket speaks first
    /// (sync step 1), so a ping tells the page it may.
    private func receive(_ id: Int, _ task: URLSessionWebSocketTask, opened: Bool) {
        if !opened {
            task.sendPing { [weak self] error in
                Task { @MainActor in
                    guard let self, self.sockets[id] === task else { return }
                    if error != nil { self.closed(id, task) } else { self.deliver("__decoWs.open(\(id))") }
                }
            }
        }
        task.receive { [weak self] result in
            Task { @MainActor in
                guard let self, self.sockets[id] === task else { return }
                switch result {
                case let .success(.data(bytes)):
                    self.deliver("__decoWs.message(\(id),\"\(bytes.base64EncodedString())\")")
                    self.receive(id, task, opened: true)
                case .success:
                    self.receive(id, task, opened: true)
                case .failure:
                    self.closed(id, task)
                }
            }
        }
    }

    private func closed(_ id: Int, _ task: URLSessionWebSocketTask) {
        sockets[id] = nil
        // A refusal at the upgrade (401 / 403: not a member) is final for y-websocket (4403); the rest reconnects.
        let status = (task.response as? HTTPURLResponse)?.statusCode
        let code = status == 401 || status == 403 ? 4403 : task.closeCode == .invalid ? 1006 : task.closeCode.rawValue
        deliver("__decoWs.close(\(id),\(code))")
    }

    func send(_ id: Int, base64: String) {
        guard let bytes = Data(base64Encoded: base64), let task = sockets[id] else { return }
        task.send(.data(bytes)) { _ in }
    }

    func close(_ id: Int) {
        sockets.removeValue(forKey: id)?.cancel(with: .normalClosure, reason: nil)
    }

    func closeAll() { for id in Array(sockets.keys) { close(id) } }

    /// The y-websocket room of a doc: the room's own (key "") or a thread's.
    nonisolated static func room(_ roomID: String, key: String) -> String { key.isEmpty ? roomID : "\(roomID)~\(key)" }

    /// Your cursor's colour for the others (web room-scope/browser.ts `awarenessColor`: the sum of the account's code
    /// points mod 5 picks --vb-chart-1…5).
    nonisolated static func color(_ account: String) -> String {
        let chart = ["#a696ff", "#009c3f", "#de3c6f", "#fec011", "#01ca82"]
        return chart[account.unicodeScalars.reduce(0) { $0 + Int($1.value) } % 5]
    }

    /// The mount options: where the doc lives and who you are for the others' cursors.
    nonisolated static func mount(origin: URL, room: String, name: String, color: String, dark: Bool, label: String) -> String {
        let ws = origin.absoluteString.replacing(/\/+$/, with: "").replacing(/^http/, with: "ws")
        let options: [String: Any] = ["url": "\(ws)/yjs", "room": room, "name": name, "color": color, "dark": dark, "label": label]
        let data = (try? JSONSerialization.data(withJSONObject: options)) ?? Data("{}".utf8)
        return String(decoding: data, as: UTF8.self)
    }

    /// The page's side of `window.decoWs` and `window.decoDoc` (the Android page's JavaScript interfaces), over the
    /// web view's message handlers.
    static let shim = """
    window.decoWs = {
      open: (id, url) => webkit.messageHandlers.decoWs.postMessage({ op: "open", id, url }),
      send: (id, data) => webkit.messageHandlers.decoWs.postMessage({ op: "send", id, data }),
      close: (id) => webkit.messageHandlers.decoWs.postMessage({ op: "close", id }),
    };
    window.decoDoc = {
      text: (value, local) => webkit.messageHandlers.decoDoc.postMessage({ op: "text", value, local }),
      status: (value) => webkit.messageHandlers.decoDoc.postMessage({ op: "status", value }),
      sync: (value) => webkit.messageHandlers.decoDoc.postMessage({ op: "sync", value }),
      denied: () => webkit.messageHandlers.decoDoc.postMessage({ op: "denied" }),
    };
    """

    /// The editor page: the bundle (Resources/doc-editor.js, tools/doc-editor) and its mount call.
    static func page(mount: String) -> String? {
        guard let url = Bundle.main.url(forResource: "doc-editor", withExtension: "js"),
              let bundle = try? String(contentsOf: url, encoding: .utf8) else { return nil }
        return "<!doctype html><html><head><meta charset=\"utf-8\">"
            + "<meta name=\"viewport\" content=\"width=device-width,initial-scale=1,maximum-scale=1\">"
            + "<style>html,body{height:100%;margin:0;background:transparent}#editor{height:100%}</style></head>"
            + "<body><div id=\"editor\"></div><script>\(bundle)</script><script>decoEditor.mount(\(mount))</script></body></html>"
    }
}

/// documents.edit: "Editar" opens the web's shared Markdown editor (CodeMirror + Yjs, the same bundle as chat-android's
/// tools/doc-editor) in a web view, live with everyone editing the same doc, their cursors with their names. Its
/// socket to /yjs is the app's, with your Bearer. `onText`: the text as it is now (`local`: typed here); `onStatus` /
/// `onSynced`: the connection; `onDenied`: the room refused it (the plain editor takes over).
struct LiveDocEditor: UIViewRepresentable {
    let api: ChatAPI
    let roomID: String
    let key: String
    let me: String
    let name: String
    var onText: (String, Bool) -> Void
    var onStatus: (LiveDocStatus) -> Void
    var onSynced: (Bool) -> Void
    var onDenied: () -> Void
    @Environment(\.colorScheme) private var scheme

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeUIView(context: Context) -> WKWebView {
        let coordinator = context.coordinator
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .nonPersistent()
        let content = WKUserContentController()
        content.addUserScript(WKUserScript(source: DocSocketBridge.shim, injectionTime: .atDocumentStart, forMainFrameOnly: true))
        content.add(coordinator, name: "decoWs")
        content.add(coordinator, name: "decoDoc")
        config.userContentController = content
        let web = WKWebView(frame: .zero, configuration: config)
        web.isOpaque = false
        web.backgroundColor = .clear
        web.scrollView.backgroundColor = .clear
        web.navigationDelegate = coordinator
        web.accessibilityIdentifier = A11y.Doc.liveEditor
        coordinator.bridge.deliver = { [weak web] js in web?.evaluateJavaScript(js) }
        let mount = DocSocketBridge.mount(origin: api.origin, room: DocSocketBridge.room(roomID, key: key), name: name,
                                          color: DocSocketBridge.color(me), dark: scheme == .dark,
                                          label: String(localized: "Editor do documento"))
        if let page = DocSocketBridge.page(mount: mount) {
            web.loadHTMLString(page, baseURL: nil)
        } else {
            DispatchQueue.main.async { onDenied() }
        }
        return web
    }

    func updateUIView(_ web: WKWebView, context: Context) { context.coordinator.parent = self }

    static func dismantleUIView(_ web: WKWebView, coordinator: Coordinator) {
        web.evaluateJavaScript("window.decoEditor&&decoEditor.destroy()")
        coordinator.bridge.closeAll()
        web.configuration.userContentController.removeAllScriptMessageHandlers()
    }

    @MainActor
    final class Coordinator: NSObject, WKScriptMessageHandler, WKNavigationDelegate {
        var parent: LiveDocEditor
        let bridge: DocSocketBridge

        init(_ parent: LiveDocEditor) {
            self.parent = parent
            bridge = DocSocketBridge(origin: parent.api.origin, token: parent.api.token)
        }

        func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) {
            guard let body = message.body as? [String: Any], let op = body["op"] as? String else { return }
            let id = (body["id"] as? NSNumber)?.intValue ?? 0
            switch (message.name, op) {
            case ("decoWs", "open"): bridge.open(id, url: body["url"] as? String ?? "")
            case ("decoWs", "send"): bridge.send(id, base64: body["data"] as? String ?? "")
            case ("decoWs", "close"): bridge.close(id)
            case ("decoDoc", "text"): parent.onText(body["value"] as? String ?? "", body["local"] as? Bool ?? false)
            case ("decoDoc", "status"):
                let value = body["value"] as? String
                parent.onStatus(value == "connected" ? .connected : value == "disconnected" ? .disconnected : .connecting)
            case ("decoDoc", "sync"): parent.onSynced(body["value"] as? Bool ?? false)
            case ("decoDoc", "denied"): parent.onDenied()
            default: break
            }
        }

        /// The page never navigates: a link in the doc is text here.
        func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction) async -> WKNavigationActionPolicy {
            action.navigationType == .other ? .allow : .cancel
        }
    }
}
