import SwiftUI

/// documents.versions as the web's (decocms/chat web/features/documents/DocumentVersions.svelte) and the desktop's
/// (chat-desktop #245): a pill that says "Ao vivo" or "v3" opens the list ("Atual (ao vivo)", then "vN · data · quem");
/// an old version shows read-only above the live doc with "Ver na conversa", "Restaurar" (asks first) and
/// "Voltar ao atual".
enum DocVersionText {
    /// vN: the newest is the highest (the list is newest first, as the server sends it).
    static func number(of id: Int, in list: [DocVersion]) -> Int? {
        list.firstIndex { $0.id == id }.map { list.count - $0 }
    }

    /// Who wrote it: Claude for an agent, the live editor, the tasks, else the person's name.
    static func who(_ by: [String], name: (String) -> String) -> String {
        by.map { who in
            switch who {
            case "agent": "Claude"
            case "yjs": String(localized: "editor ao vivo")
            case "tasks": String(localized: "tarefas")
            default: name(who)
            }
        }
        .joined(separator: ", ")
    }

    /// "12/12, 14:05", as the web's toLocaleString(day, month, hour, minute).
    static func when(_ ts: Double) -> String {
        Date(timeIntervalSince1970: ts / 1000)
            .formatted(.dateTime.day(.twoDigits).month(.twoDigits).hour(.twoDigits(amPM: .abbreviated)).minute(.twoDigits))
    }

    /// One row of the list: "v3 · 12/12, 14:05 · Gui".
    static func label(_ version: DocVersion, in list: [DocVersion], name: (String) -> String) -> String {
        let n = number(of: version.id, in: list) ?? 0
        return "v\(n) · \(when(version.ts)) · \(who(version.by, name: name))"
    }

    /// "Ver na conversa": the newest message of the doc's thread up to the version's message, else that message.
    static func chatMessage(for old: OldDoc, in thread: [Message]) -> Int? {
        guard let msg = old.msgID else { return nil }
        return thread.filter { $0.id <= msg }.map(\.id).max() ?? msg
    }

    /// The doc's thread ("" = the room's doc, read in the main conversation).
    static func thread(of old: OldDoc) -> String { old.epic.isEmpty ? RoomModel.main : old.epic }
}

/// The pill in the doc's top bar: "Ao vivo" or "vN"; a tap lists the versions (only when there are some, as the web).
struct DocVersionPill: View {
    let model: RoomModel

    /// "Ao vivo", or "v3" while an old version is open.
    private var shown: String {
        model.oldDoc.flatMap { DocVersionText.number(of: $0.id, in: model.docVersions) }.map { "v\($0)" } ?? String(localized: "Ao vivo")
    }

    var body: some View {
        let list = model.docVersions
        Menu {
            Button { model.closeOldDoc() } label: {
                if model.oldDoc == nil { Label("Atual (ao vivo)", systemImage: "checkmark") } else { Text("Atual (ao vivo)") }
            }
            .accessibilityIdentifier(A11y.Doc.live)
            ForEach(list) { version in
                Button { Task { await model.openDocVersion(version) } } label: {
                    let text = DocVersionText.label(version, in: list, name: model.displayName)
                    if model.oldDoc?.id == version.id { Label(text, systemImage: "checkmark") } else { Text(text) }
                }
                .accessibilityIdentifier(A11y.Doc.version(version.id))
            }
        } label: {
            Text(shown)
                .font(.caption.weight(.medium))
                .padding(.horizontal, 10).frame(height: 26)
                .background(Capsule().fill(Theme.muted))
                .foregroundStyle(Theme.foreground)
        }
        .accessibilityLabel("Versões do doc")
        .accessibilityValue(shown)
        .accessibilityIdentifier(A11y.Doc.versions)
    }
}

/// An old version, read-only, above the live doc.
struct OldDocView: View {
    let old: OldDoc
    let model: RoomModel
    let openThread: (String, Int?) -> Void
    @State private var restoring = false

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            let n = DocVersionText.number(of: old.id, in: model.docVersions)
            Text("Versão \(n.map(String.init) ?? "") · \(DocVersionText.when(old.ts)) · \(DocVersionText.who(old.by, name: model.displayName))")
                .font(.subheadline.weight(.semibold))
                .accessibilityIdentifier(A11y.Doc.oldVersionTitle)
            HStack(spacing: 8) {
                let thread = DocVersionText.thread(of: old)
                if let message = DocVersionText.chatMessage(for: old, in: model.messages(in: thread)) {
                    Button("Ver na conversa") { openThread(thread, message) }
                        .buttonStyle(.bordered)
                        .accessibilityIdentifier(A11y.Doc.oldVersionChat)
                }
                Button("Restaurar") { restoring = true }
                    .buttonStyle(.borderedProminent)
                    .accessibilityIdentifier(A11y.Doc.restore)
                Button("Voltar ao atual") { model.closeOldDoc() }
                    .buttonStyle(.bordered)
                    .accessibilityIdentifier(A11y.Doc.backToLive)
            }
            .font(.subheadline)
            .controlSize(.small)
            MarkdownText(text: old.text)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(12)
        .background(RoundedRectangle(cornerRadius: 12).fill(Theme.muted))
        .overlay(RoundedRectangle(cornerRadius: 12).stroke(Theme.border))
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier(A11y.Doc.oldVersion)
        .alert("Restaurar esta versão?", isPresented: $restoring) {
            Button("Cancelar", role: .cancel) {}
            Button("Restaurar") { Task { await model.restoreOldDoc() } }
                .accessibilityIdentifier(A11y.Doc.confirmRestore)
        } message: {
            Text("O doc atual vira uma versão também, nada se perde.")
        }
    }
}
