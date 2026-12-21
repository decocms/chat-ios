import SwiftUI

/// files.side-panel + files.source-toggle: an HTML, Markdown or text file read in the app (web file-viewer
/// SideFilePanel.svelte / FileViewer.svelte; on the phone the panel covers the chat). A Markdown file has
/// "Renderizado | Código" in its title bar (web SourceToggle.svelte), and the last choice holds for the session.
struct FileTextView: View {
    struct Opened: Identifiable, Equatable {
        let name: String
        let body: String
        let type: String
        var id: String { name + type }

        /// Only Markdown has two views (web sourceMode.ts hasSourceView).
        var isMarkdown: Bool { name.lowercased().hasSuffix(".md") || type == "text/markdown" }
        var isHTML: Bool { type == "text/html" || name.lowercased().hasSuffix(".html") }
    }

    /// web sourceMode.ts: "rendered" or "code".
    enum SourceMode: String { case rendered, code }

    /// The last choice, for this app session (web keeps it in sessionStorage): the next Markdown file opens the same way.
    @MainActor static var lastMode = SourceMode.rendered

    let file: Opened
    let room: String
    let api: ChatAPI
    @State private var mode = FileTextView.lastMode

    var body: some View {
        ScrollView {
            Group {
                if file.isHTML {
                    WebHTML(html: file.body).frame(height: 600)
                } else if file.isMarkdown, mode == .rendered {
                    MarkdownText(text: file.body)
                } else {
                    Text(file.body).font(.system(.footnote, design: .monospaced)).textSelection(.enabled)
                }
            }
            .padding(16).frame(maxWidth: .infinity, alignment: .leading)
        }
        .navigationTitle((file.name as NSString).lastPathComponent).navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if file.isMarkdown {
                ToolbarItem(placement: .principal) {
                    Picker("Visualização do arquivo", selection: Binding(get: { mode }, set: choose)) {
                        Text("Renderizado").tag(SourceMode.rendered)
                        Text("Código").tag(SourceMode.code)
                    }
                    .pickerStyle(.segmented)
                    .fixedSize()
                    .accessibilityIdentifier(A11y.Files.sourceToggle)
                }
            }
        }
        .accessibilityIdentifier(A11y.Files.text)
    }

    /// A tap on the chosen option keeps it; a new choice is the session's and goes to the room's `file_source_mode`.
    private func choose(_ next: SourceMode) {
        guard next != mode else { return }
        mode = next
        Self.lastMode = next
        guard !HomeModel.usesSampleData else { return }
        Task { try? await api.reportSourceMode(room, mode: next.rawValue) }
    }

    /// The file's text, for a file that opens here (Markdown, text, HTML); nil for the rest, which open in the viewer.
    static func load(_ file: Message.File, room: String, api: ChatAPI) async -> Opened? {
        let opened = Opened(name: file.name, body: "", type: file.type)
        guard opened.isHTML || opened.isMarkdown || file.type == "text/plain" || file.type == "text/csv" else { return nil }
        let data = HomeModel.usesSampleData ? Data("# \(file.name)\n\nconteúdo".utf8) : ((try? await api.file(room, file.id)) ?? Data())
        return Opened(name: file.name, body: String(decoding: data, as: UTF8.self), type: file.type)
    }
}
