import SwiftUI
import WebKit

/// chat.doc-canvas: the Canvas tab, the drawing of the doc on screen (the room's on main, else the thread's), live with
/// everyone on it. The board is the web's editor (Resources/canvas-editor.js) in a web view over the doc's /yjs socket,
/// which is the app's with your Bearer (DocSocketBridge); the tools and zoom are drawn here, as on the web's phone
/// (CanvasPane.svelte `phone`: tools at the bottom, zoom at the top left).
struct CanvasPane: View {
    let model: RoomModel
    let api: ChatAPI
    @State private var state = CanvasPage.State()
    @State private var status = LiveDocStatus.connecting
    @State private var denied = false
    @State private var web: WKWebView?

    private func run(_ method: String, _ word: String? = nil) {
        web?.evaluateJavaScript(CanvasPage.call(method, word))
    }

    var body: some View {
        Group {
            if denied {
                EmptyState(title: Text("Sem acesso ao canvas"), description: Text("A sala recusou a conexão com este doc."),
                           icon: "lock")
            } else {
                CanvasBoard(api: api, room: DocSocketBridge.room(model.book.id, key: model.docKey), me: model.me ?? "",
                            name: model.displayName(model.me ?? ""), web: $web,
                            onState: { state = $0 }, onStatus: { status = $0 }, onDenied: { denied = true })
                    // A new doc (another thread), a new board.
                    .id(model.docKey)
                    .ignoresSafeArea(.container, edges: .bottom)
                    .overlay(alignment: .topLeading) { zoom.padding(12) }
                    .overlay(alignment: .topTrailing) {
                        if status != .connected && !HomeModel.usesSampleData {
                            Text(status == .disconnected ? "Sem conexão" : "Conectando…")
                                .font(.inter(.caption)).foregroundStyle(Theme.mutedForeground)
                                .padding(12)
                                .accessibilityIdentifier(A11y.Canvas.status)
                        }
                    }
                    .safeAreaInset(edge: .bottom) { tools.padding(.bottom, 12) }
            }
        }
        .toolbar {
            ToolbarItemGroup(placement: .topBarTrailing) {
                Button { run("undo") } label: { Image(systemName: "arrow.uturn.backward") }
                    .disabled(!state.canUndo)
                    .accessibilityLabel("Desfazer")
                    .accessibilityIdentifier(A11y.Canvas.undo)
                Button { run("redo") } label: { Image(systemName: "arrow.uturn.forward") }
                    .disabled(!state.canRedo)
                    .accessibilityLabel("Refazer")
                    .accessibilityIdentifier(A11y.Canvas.redo)
                Button(role: .destructive) { run("deleteSelection") } label: { Image(systemName: "trash") }
                    .disabled(state.selected == 0)
                    .accessibilityLabel("Apagar seleção")
                    .accessibilityIdentifier(A11y.Canvas.delete)
            }
        }
    }

    private var tools: some View {
        HStack(spacing: 2) {
            ForEach(CanvasPage.tools, id: \.id) { tool in
                if tool.id == "rect" { Divider().frame(height: 20).padding(.horizontal, 2) }
                let on = state.tool == tool.id
                Button { run("setTool", tool.id) } label: {
                    Image(systemName: tool.icon).font(.system(size: 16, weight: .medium))
                        .frame(width: 40, height: 40)
                        .foregroundStyle(on ? Theme.background : Theme.foreground)
                        .background(RoundedRectangle(cornerRadius: 10).fill(on ? Theme.foreground : .clear))
                }
                .buttonStyle(.plain)
                .accessibilityLabel(Text(LocalizedStringKey(tool.label)))
                .accessibilityAddTraits(on ? .isSelected : [])
                .accessibilityIdentifier(A11y.Canvas.tool(tool.id))
            }
        }
        .padding(4)
        .background(RoundedRectangle(cornerRadius: 14).fill(Theme.card).shadow(color: .black.opacity(0.12), radius: 6, y: 2))
        .overlay(RoundedRectangle(cornerRadius: 14).stroke(Theme.border))
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Ferramentas do canvas")
    }

    private var zoom: some View {
        HStack(spacing: 0) {
            Button { web?.evaluateJavaScript(CanvasPage.call("zoomBy", number: 1 / 1.2)) } label: { Image(systemName: "minus").frame(width: 32, height: 32) }
                .accessibilityLabel("Diminuir")
                .accessibilityIdentifier(A11y.Canvas.zoomOut)
            Button { run("fit") } label: {
                Text(verbatim: "\(Int((state.zoom * 100).rounded()))%").monospacedDigit().frame(minWidth: 44)
            }
            .accessibilityHint(Text("Ajustar à tela"))
            .accessibilityIdentifier(A11y.Canvas.zoom)
            Button { web?.evaluateJavaScript(CanvasPage.call("zoomBy", number: 1.2)) } label: { Image(systemName: "plus").frame(width: 32, height: 32) }
                .accessibilityLabel("Aumentar")
                .accessibilityIdentifier(A11y.Canvas.zoomIn)
        }
        .font(.inter(.caption)).foregroundStyle(Theme.mutedForeground)
        .buttonStyle(.plain)
        .padding(2)
        .background(RoundedRectangle(cornerRadius: 12).fill(Theme.card))
        .overlay(RoundedRectangle(cornerRadius: 12).stroke(Theme.border))
    }
}

/// The board's web view: canvas-editor.js mounted on the doc's y-room, its socket the app's (DocSocketBridge, the same
/// one LiveDocEditor uses, which only reaches /yjs/<room>[~<thread>] on our server).
struct CanvasBoard: UIViewRepresentable {
    let api: ChatAPI
    let room: String
    let me: String
    let name: String
    @Binding var web: WKWebView?
    var onState: (CanvasPage.State) -> Void
    var onStatus: (LiveDocStatus) -> Void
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
        content.add(coordinator, name: "decoCanvas")
        config.userContentController = content
        let web = WKWebView(frame: .zero, configuration: config)
        web.isOpaque = false
        web.backgroundColor = .clear
        web.scrollView.backgroundColor = .clear
        web.scrollView.isScrollEnabled = false
        web.scrollView.contentInsetAdjustmentBehavior = .never
        web.navigationDelegate = coordinator
        web.accessibilityIdentifier = A11y.Canvas.board
        coordinator.bridge.deliver = { [weak web] js in web?.evaluateJavaScript(js) }
        load(web, dark: scheme == .dark)
        coordinator.dark = scheme == .dark
        DispatchQueue.main.async { self.web = web }
        return web
    }

    private func load(_ web: WKWebView, dark: Bool) {
        let mount = CanvasPage.mount(origin: api.origin, room: room, by: me, name: name, color: DocSocketBridge.color(me))
        if let page = CanvasPage.page(mount: mount, dark: dark) {
            web.loadHTMLString(page, baseURL: nil)
        } else {
            DispatchQueue.main.async { onDenied() }
        }
    }

    func updateUIView(_ web: WKWebView, context: Context) {
        context.coordinator.parent = self
        // Light ↔ dark: the page again with the other tokens (the drawing is in the room, so nothing is lost).
        let dark = scheme == .dark
        if context.coordinator.dark != dark {
            context.coordinator.dark = dark
            context.coordinator.bridge.closeAll()
            load(web, dark: dark)
        }
    }

    static func dismantleUIView(_ web: WKWebView, coordinator: Coordinator) {
        web.evaluateJavaScript("window.decoCanvas&&decoCanvas.destroy()")
        coordinator.bridge.closeAll()
        web.configuration.userContentController.removeAllScriptMessageHandlers()
    }

    @MainActor
    final class Coordinator: NSObject, WKScriptMessageHandler, WKNavigationDelegate {
        var parent: CanvasBoard
        var dark = false
        let bridge: DocSocketBridge

        init(_ parent: CanvasBoard) {
            self.parent = parent
            bridge = DocSocketBridge(origin: parent.api.origin, token: parent.api.token)
        }

        func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) {
            guard let body = message.body as? [String: Any], let op = body["op"] as? String else { return }
            let id = (body["id"] as? NSNumber)?.intValue ?? 0
            switch (message.name, op) {
            // On sample data the board is local only: no socket to the server.
            case ("decoWs", "open"): if !HomeModel.usesSampleData { bridge.open(id, url: body["url"] as? String ?? "") }
            case ("decoWs", "send"): bridge.send(id, base64: body["data"] as? String ?? "")
            case ("decoWs", "close"): bridge.close(id)
            case ("decoCanvas", "state"): parent.onState(CanvasPage.State(body["value"] as? [String: Any] ?? [:]))
            case ("decoCanvas", "status"):
                let value = body["value"] as? String
                parent.onStatus(value == "connected" ? .connected : value == "disconnected" ? .disconnected : .connecting)
            case ("decoCanvas", "denied"): parent.onDenied()
            case ("decoCanvas", "error"): Snack.log.error("canvas: \(body["value"] as? String ?? "", privacy: .public)")
            default: break
            }
        }

        /// The page never navigates.
        func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction) async -> WKNavigationActionPolicy {
            action.navigationType == .other ? .allow : .cancel
        }
    }
}
