import Foundation

/// chat.doc-canvas: the canvas tab's page in a web view. The board is decocms/chat's own editor
/// (web/features/canvas/bundle.ts → Resources/canvas-editor.js, tools/canvas-editor); the app draws the tools and
/// passes the socket, as with doc-editor.js (LiveDoc.swift). Pure, so the UI test target's unit tests read it.
enum CanvasPage {
    /// The board's tools, in the web's order (CanvasPane.svelte `tools`): (tool, label, SF Symbol).
    static let tools: [(id: String, label: String, icon: String)] = [
        ("hand", "Mover o quadro", "hand.raised"),
        ("select", "Selecionar", "cursorarrow"),
        ("rect", "Caixa", "square"),
        ("ellipse", "Círculo", "circle"),
        ("arrow", "Seta", "arrow.up.right"),
        ("text", "Texto", "textformat"),
    ]

    /// `window.decoCanvas.mount`'s options: the doc's live socket (`/yjs`, room `<room>` or `<room>~<thread>`, the same
    /// y-room as the doc's text) and who draws. The socket class and the callbacks are added by the page.
    static func mount(origin: URL, room: String, by: String, name: String, color: String) -> String {
        let ws = origin.absoluteString.replacing(/\/+$/, with: "").replacing(/^http/, with: "ws")
        let options: [String: Any] = ["url": "\(ws)/yjs", "room": room, "by": by, "name": name, "color": color, "label": "Canvas"]
        let data = (try? JSONSerialization.data(withJSONObject: options, options: .sortedKeys)) ?? Data("{}".utf8)
        return String(decoding: data, as: UTF8.self)
    }

    /// The editor's colors are the web's `--vb-*` tokens (web/styles/tailwind.css), light or dark.
    static func css(dark: Bool) -> String {
        let vars = dark
            ? "--vb-foreground:oklch(96% 0 0);--vb-muted-foreground:oklch(62% 0 0);--vb-card:oklch(21% 0 0);--vb-border:oklch(26% 0 0);"
                + "--vb-link:#739eff;--vb-special:oklch(60% 0.16 290);--vb-success:oklch(45% 0.15 149);"
                + "--vb-warning:oklch(65% 0.15 70);--vb-destructive:oklch(62% 0.22 27);"
            : "--vb-foreground:#0a0a09;--vb-muted-foreground:#676664;--vb-card:#fffffd;--vb-border:#edecea;"
                + "--vb-link:#216bf2;--vb-special:#6f5fe0;--vb-success:#009a41;--vb-warning:#c56e00;--vb-destructive:#df2225;"
        // The bundle writes no CSS (it uses the web's Tailwind classes): the few its board and its text box need.
        return ":root{\(vars)--vb-team-2:oklch(60% 0.118 184.704);color-scheme:\(dark ? "dark" : "light")}"
            + "html,body{height:100%;margin:0;background:transparent;overflow:hidden;-webkit-user-select:none;"
            + "font-family:-apple-system,system-ui,sans-serif;color:var(--vb-foreground)}#canvas{position:fixed;inset:0}"
            + "svg[data-canvas-board]{display:block;width:100%;height:100%;touch-action:none;outline:none}"
            + "textarea{display:block;box-sizing:border-box;width:100%;height:100%;resize:none;border:0;outline:none;"
            + "background:transparent;color:var(--vb-foreground);font:500 14px -apple-system,system-ui,sans-serif;padding:0}"
            + "textarea.text-center{text-align:center;padding:20px 12px 0}"
    }

    /// The page's socket: y-websocket's `WebSocketPolyfill`, whose bytes go through the app (window.decoWs, the
    /// DocSocketBridge in LiveDoc.swift), as tools/doc-editor/entry.js's `AppSocket` (kept inside that bundle, so
    /// written again here). The board's state goes to the app (decoCanvas handler).
    static let host = """
    (() => {
      const sockets = new Map(); let next = 1;
      const enc = (b) => { let s = ""; for (let i = 0; i < b.length; i += 0x8000) s += String.fromCharCode.apply(null, b.subarray(i, i + 0x8000)); return btoa(s); };
      const dec = (t) => { const s = atob(t), o = new Uint8Array(s.length); for (let i = 0; i < s.length; i++) o[i] = s.charCodeAt(i); return o; };
      class AppSocket {
        constructor(url) {
          this.id = next++; this.url = url; this.readyState = 0; this.binaryType = "arraybuffer";
          this.onopen = this.onmessage = this.onclose = this.onerror = null;
          sockets.set(this.id, this); window.decoWs.open(this.id, url);
        }
        send(d) { if (this.readyState === 1) window.decoWs.send(this.id, enc(d instanceof Uint8Array ? d : new Uint8Array(d))); }
        close() { if (this.readyState >= 2) return; this.readyState = 2; window.decoWs.close(this.id); }
      }
      for (const [k, v] of [["CONNECTING", 0], ["OPEN", 1], ["CLOSING", 2], ["CLOSED", 3]]) { AppSocket[k] = v; AppSocket.prototype[k] = v; }
      window.__decoWs = {
        open(id) { const s = sockets.get(id); if (!s) return; s.readyState = 1; s.onopen && s.onopen({}); },
        message(id, d) { const s = sockets.get(id); if (s && s.readyState === 1) s.onmessage && s.onmessage({ data: dec(d).buffer }); },
        close(id, code) {
          const s = sockets.get(id); if (!s) return; sockets.delete(id); s.readyState = 3;
          if (code >= 4000 || code === 1006) s.onerror && s.onerror({});
          s.onclose && s.onclose({ code, reason: "" });
        },
      };
      const post = (m) => webkit.messageHandlers.decoCanvas.postMessage(m);
      window.decoCanvasHost = (o) => {
        try {
          window.board = decoCanvas.mount(Object.assign(o, {
            WebSocketPolyfill: AppSocket,
            onState: (s) => post({ op: "state", value: s }),
            onStatus: (s) => post({ op: "status", value: s }),
            onDenied: () => post({ op: "denied" }),
          }));
          post({ op: "state", value: board.state() });
        } catch (e) { post({ op: "error", value: String(e) }); }
      };
    })();
    """

    /// The whole page: tokens, the bundle, the host and its mount call. nil without the bundle.
    static func page(mount: String, dark: Bool, bundle: Bundle = .main) -> String? {
        guard let url = bundle.url(forResource: "canvas-editor", withExtension: "js"),
              let editor = try? String(contentsOf: url, encoding: .utf8) else { return nil }
        return "<!doctype html><html><head><meta charset=\"utf-8\">"
            + "<meta name=\"viewport\" content=\"width=device-width,initial-scale=1,maximum-scale=1,user-scalable=no\">"
            + "<style>\(css(dark: dark))</style></head><body><div id=\"canvas\"></div>"
            + "<script>\(editor)</script><script>\(host)</script><script>decoCanvasHost(\(mount))</script></body></html>"
    }

    /// A call on the mounted board (`setTool("rect")`, `undo()`…) as a line of JS; the word is letters only.
    static func call(_ method: String, _ word: String? = nil) -> String {
        let arg = word.map { "\"\($0.filter { $0.isLetter })\"" } ?? ""
        return "window.board&&board.\(method)(\(arg))"
    }

    /// `zoomBy(1.2)`.
    static func call(_ method: String, number: Double) -> String { "window.board&&board.\(method)(\(number))" }

    /// The board's state (editor.ts CanvasEditorState), from the page.
    struct State: Equatable {
        var tool = "select"
        var zoom = 1.0
        var selected = 0
        var count = 0
        var canUndo = false
        var canRedo = false

        init() {}
        init(_ value: [String: Any]) {
            tool = value["tool"] as? String ?? "select"
            zoom = (value["zoom"] as? NSNumber)?.doubleValue ?? 1
            selected = (value["selected"] as? NSNumber)?.intValue ?? 0
            count = (value["count"] as? NSNumber)?.intValue ?? 0
            canUndo = value["canUndo"] as? Bool ?? false
            canRedo = value["canRedo"] as? Bool ?? false
        }
    }

    /// An agent's open_doc / open_canvas for you (shared/events.ts `openDoc`: `epic` = the thread, "" the room's doc;
    /// `pane: "canvas"` = the Canvas tab): (thread, canvas). nil for a frame that isn't one.
    static func openDoc(_ params: [String: Any]) -> (thread: String, canvas: Bool)? {
        guard let epic = params["epic"] as? String else { return nil }
        return (epic.isEmpty ? "main" : epic, params["pane"] as? String == "canvas")
    }
}
