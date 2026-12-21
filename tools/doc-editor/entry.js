// documents.edit: the web's collaborative doc editor (web/features/documents/editor.ts) for the Android and iOS
// WebView. Same pieces: CodeMirror + Yjs over y-websocket at /yjs/<room>[~<epic>], awareness = name + color, so
// people editing at the same time see each other's cursors. The page can't put the person's Bearer on a
// WebSocket, so the socket is the app's (decoWs, OkHttp with the Bearer); this file only speaks Yjs.
// No Markdown highlighting (lang-markdown pulls HTML/CSS/JS grammars: +600 KB); the text is the same Markdown.
// Build: ./build.sh (bun) → app/src/main/assets/doc-editor.js
import { EditorView, minimalSetup } from "codemirror";
import { keymap } from "@codemirror/view";
import { yCollab, yUndoManagerKeymap } from "y-codemirror.next";
import { WebsocketProvider } from "y-websocket";
import * as Y from "yjs";

const sockets = new Map();
let next = 1;
const b64 = {
  encode(bytes) {
    let s = "";
    for (let i = 0; i < bytes.length; i += 0x8000) s += String.fromCharCode.apply(null, bytes.subarray(i, i + 0x8000));
    return btoa(s);
  },
  decode(text) {
    const s = atob(text), out = new Uint8Array(s.length);
    for (let i = 0; i < s.length; i++) out[i] = s.charCodeAt(i);
    return out;
  },
};

/** A WebSocket whose bytes go through the app (window.decoWs), for y-websocket's WebSocketPolyfill. */
class AppSocket {
  static CONNECTING = 0;
  static OPEN = 1;
  static CLOSING = 2;
  static CLOSED = 3;
  CONNECTING = 0;
  OPEN = 1;
  CLOSING = 2;
  CLOSED = 3;
  constructor(url) {
    this.id = next++;
    this.url = url;
    this.readyState = 0;
    this.binaryType = "arraybuffer";
    this.onopen = this.onmessage = this.onclose = this.onerror = null;
    sockets.set(this.id, this);
    window.decoWs.open(this.id, url);
  }
  send(data) {
    if (this.readyState !== 1) return;
    window.decoWs.send(this.id, b64.encode(data instanceof Uint8Array ? data : new Uint8Array(data)));
  }
  close() {
    if (this.readyState >= 2) return;
    this.readyState = 2;
    window.decoWs.close(this.id);
  }
}

window.__decoWs = {
  open(id) {
    const s = sockets.get(id);
    if (!s) return;
    s.readyState = 1;
    s.onopen && s.onopen({});
  },
  message(id, data) {
    const s = sockets.get(id);
    if (s && s.readyState === 1) s.onmessage && s.onmessage({ data: b64.decode(data).buffer });
  },
  close(id, code) {
    const s = sockets.get(id);
    if (!s) return;
    sockets.delete(id);
    s.readyState = 3;
    if (code >= 4000 || code === 1006) s.onerror && s.onerror({});
    s.onclose && s.onclose({ code, reason: "" });
  },
};

const safeName = (n) => String(n || "").replace(/[\u0000-\u001f\u007f]/g, "").slice(0, 80) || "Anonymous";
const safeColor = (c) => (/^#[0-9a-f]{6}$/i.test(c || "") ? c : "#30bced");

let editor = null;

window.decoEditor = {
  /** Opens the editor on the doc: { url, room, name, color, dark, label }. */
  mount(o) {
    if (editor) editor.destroy();
    const doc = new Y.Doc();
    const provider = new WebsocketProvider(o.url, o.room, doc, {
      connect: false,
      disableBc: true,
      WebSocketPolyfill: AppSocket,
      shouldReconnect: (event) => event.code !== 4003 && !(event.code >= 4400 && event.code < 4500),
    });
    const color = safeColor(o.color);
    provider.awareness.setLocalStateField("user", { name: safeName(o.name), color, colorLight: `${color}33` });
    const text = doc.getText("md");
    const undoManager = new Y.UndoManager(text);
    const host = window.decoDoc;
    provider.on("status", ({ status }) => host.status(status));
    provider.on("sync", (synced) => host.sync(!!synced));
    provider.on("connection-close", (event) => {
      if (event && [4003, 4401, 4403].includes(event.code)) host.denied();
    });
    text.observe((_e, tr) => host.text(text.toString(), !!tr.local));
    const theme = EditorView.theme(
      {
        "&": { color: o.dark ? "#e8e8e8" : "#1a2130", backgroundColor: "transparent", fontSize: "15px", height: "100%" },
        ".cm-content": { caretColor: o.dark ? "#fff" : "#000", fontFamily: "system-ui, sans-serif", padding: "12px 0" },
        ".cm-scroller": { overflow: "auto" },
        "&.cm-focused": { outline: "none" },
        ".cm-ySelectionInfo": { fontFamily: "system-ui, sans-serif", fontSize: "11px", opacity: "1", padding: "1px 4px" },
      },
      { dark: !!o.dark },
    );
    const view = new EditorView({
      parent: document.getElementById("editor"),
      extensions: [
        keymap.of(yUndoManagerKeymap),
        minimalSetup,
        EditorView.lineWrapping,
        theme,
        EditorView.contentAttributes.of({ "aria-label": o.label || "Doc", spellcheck: "true", autocapitalize: "sentences" }),
        yCollab(text, provider.awareness, { undoManager }),
      ],
    });
    provider.connect();
    editor = {
      destroy() {
        view.destroy();
        provider.destroy();
        undoManager.destroy();
        doc.destroy();
        editor = null;
      },
      text: () => text.toString(),
      focus: () => view.focus(),
      replace(value) {
        doc.transact(() => {
          text.delete(0, text.length);
          text.insert(0, value);
        });
      },
    };
  },
  text: () => (editor ? editor.text() : ""),
  focus: () => editor && editor.focus(),
  replace: (value) => editor && editor.replace(value),
  destroy: () => editor && editor.destroy(),
};
