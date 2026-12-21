import PhotosUI
import SwiftUI
import UniformTypeIdentifiers

/// The room's composer (web composer/Composer.svelte with its ChatField): the app's quotes, the @ list, the edit and
/// reply bars, the typing line, the error, the attachments, the field with its + (Fotos, Arquivos, Nova votação),
/// emoji and dictation, and the drafts of threads that are gone. RoomView draws it under the chat, and "Nova thread"
/// (NewThreadLauncherSheet, decocms/chat#1572) draws the same one, fed by the picked room's model, so @ and files work
/// there as in the room.
struct RoomComposer: View {
    @Bindable var model: RoomModel
    let api: ChatAPI
    var focused: FocusState<Bool>.Binding
    /// The thread a send is going to (RoomView's timeline shows it as sending).
    @Binding var sendingThread: String?
    let placeholder: String
    let onEmoji: () -> Void
    /// What the send does in place of `model.send()` ("Nova thread": make the thread, then send in it).
    var send: (() async -> Void)? = nil
    /// "Nova votação" on the +: off in "Nova thread", whose thread does not exist yet.
    var polls = true

    @State private var sending = false
    @State private var showPhotos = false
    @State private var showFiles = false
    @State private var photoItems: [PhotosPickerItem] = []
    @State private var showPoll = false
    @State private var dictation = Dictation()

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            if !model.threadQuotes.isEmpty {
                // composer.app-reference: what an app quoted, sent before your text.
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        ForEach(model.threadQuotes) { quote in
                            HStack(spacing: 6) {
                                Image(systemName: "text.quote").font(.inter(.caption))
                                Text(quote.label).font(.inter(.caption).weight(.medium)).lineLimit(1)
                                Button { model.threadQuotes.removeAll { $0.id == quote.id } } label: {
                                    DecoIcon("x", size: 12).font(.inter(.caption2).weight(.bold))
                                }
                                .accessibilityLabel("Remover trecho")
                            }
                            .chip()
                            .accessibilityElement(children: .contain)
                            .accessibilityIdentifier(A11y.Room.quote(quote.label))
                        }
                    }
                }
            }
            MentionSuggestions(model: model)
            if model.madeThread != nil {
                HStack {
                    Text("Thread criada").font(.inter(.caption).weight(.medium))
                    Spacer()
                    Button("Desfazer") { Task { await model.undoThread() } }.font(.inter(.caption).weight(.semibold))
                        .accessibilityIdentifier(A11y.Room.undoThread)
                }
            }
            if let epic = model.epic, epic.isDone {
                // chat.thread-end: writing here reopens it.
                Label("Thread feita. Escreva aqui pra continuar.", image: "Icon-check-circle")
                    .font(.inter(.caption)).foregroundStyle(Theme.mutedForeground)
                    .accessibilityIdentifier(A11y.Room.threadEnd)
            }
            if let editing = model.editing {
                HStack(spacing: 8) {
                    Rectangle().fill(Theme.link).frame(width: 3)
                    VStack(alignment: .leading, spacing: 1) {
                        Text("Editando mensagem").font(.inter(.caption).weight(.semibold))
                        Text(String.strippingMarkdownForPreview(editing.text)).font(.inter(.caption)).lineLimit(1)
                            .foregroundStyle(Theme.mutedForeground)
                    }
                    Spacer()
                    Button { model.cancelEditing() } label: { Image(systemName: "xmark.circle.fill") }
                        .foregroundStyle(Theme.mutedForeground).accessibilityLabel("Cancelar edição")
                }
                .frame(height: 34)
                .accessibilityIdentifier(A11y.Room.editBar)
            }
            if let reply = model.replyingTo {
                HStack(spacing: 8) {
                    Rectangle().fill(Theme.brandGreen).frame(width: 3)
                    VStack(alignment: .leading, spacing: 1) {
                        Text("Respondendo a \(model.name(of: reply))").font(.inter(.caption).weight(.semibold))
                        Text(String.quotePreview(reply.text)).font(.inter(.caption)).lineLimit(1)
                            .foregroundStyle(Theme.mutedForeground)
                    }
                    Spacer()
                    Button { model.replyingTo = nil } label: { Image(systemName: "xmark.circle.fill") }
                        .foregroundStyle(Theme.mutedForeground)
                        .accessibilityLabel("Cancelar resposta")
                }
                .frame(height: 34)
                .accessibilityIdentifier(A11y.Room.replyBar)
            }
            if let typing = model.typingLine {
                Text(typing).font(.inter(.caption)).foregroundStyle(Theme.mutedForeground).lineLimit(1)
                    .frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 12)
                    .accessibilityIdentifier(A11y.Room.typing)
            }
            if let error = model.sendError ?? dictation.error {
                Text(error).font(.inter(.caption)).foregroundStyle(Theme.destructive)
                    .accessibilityIdentifier(A11y.Room.sendError)
            }
            if !model.attachments.isEmpty || model.uploading > 0 {
                // composer.attachments: removable cards before sending.
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(model.attachments) { file in
                            HStack(spacing: 6) {
                                Image(systemName: file.type.hasPrefix("image/") ? "photo" : "doc")
                                Text(file.name).font(.inter(.caption)).lineLimit(1).frame(maxWidth: 120)
                                Button { model.detach(file) } label: { Image(systemName: "xmark.circle.fill") }
                                    .foregroundStyle(Theme.mutedForeground).accessibilityLabel("Remover \(file.name)")
                            }
                            .padding(.horizontal, 10).padding(.vertical, 6)
                            .background(Capsule().fill(Theme.muted))
                            .accessibilityElement(children: .contain)
                            .accessibilityIdentifier(A11y.Room.attachment(file.id))
                        }
                        if model.uploading > 0 { Spinner() }
                    }
                }
            }
            // WhatsApp's composer (ChatField, as "Nova thread"'s): "+" on the left, a round field holding the text and
            // the emoji, the mic on the right; send takes the mic's place once there's something to send.
            ChatField(text: $model.draft, placeholder: placeholder, focused: focused, dictation: dictation,
                      canSend: canSend, editing: model.editing != nil, onEmoji: onEmoji, onSend: {
                Task {
                    dictation.stop()
                    sending = true
                    let wasEditing = model.editing != nil
                    sendingThread = wasEditing ? nil : model.thread
                    if let send { await send() } else { await model.send() }
                    sendingThread = nil
                    sending = false
                    // An edit is a one-off: put the keyboard away when it's saved.
                    if wasEditing, model.editing == nil { focused.wrappedValue = false }
                }
            }) {
                StillMenu(key: []) {
                    Button { showPhotos = true } label: { Label("Fotos", image: "Icon-image-01") }
                    Button { showFiles = true } label: { Label("Arquivos", image: "Icon-folder") }
                    if polls {
                        Button { showPoll = true } label: { Label("Nova votação", image: "Icon-bar-chart-square-02") }
                            .accessibilityIdentifier(A11y.Interactive.pollCreate)
                    }
                } label: {
                    DecoIcon("plus", size: 24).font(.inter(size: 22, weight: .regular))
                        .frame(width: 36, height: 36).contentShape(Circle())
                }
                .foregroundStyle(Theme.foreground)
                .accessibilityLabel("Anexar")
                .accessibilityIdentifier(A11y.Room.attach)
            }
            // chat.typing-indicator: leaving the field is a stop (web composer/typing.ts, on blur).
            .onChange(of: focused.wrappedValue) { _, now in if !now { model.typingStopped() } }
            // composer.drafts: under the field, as the web's (ComposerForm's last child, OrphanDrafts.svelte).
            OrphanDrafts(model: model)
        }
        .padding(.horizontal, 8).padding(.top, 6).padding(.bottom, 8)
        .background(Theme.background)
        .sheet(isPresented: $showPoll) { PollCreateSheet(model: model) }
        .photosPicker(isPresented: $showPhotos, selection: $photoItems, maxSelectionCount: RoomModel.maxFiles, matching: .images)
        .onChange(of: photoItems) { _, items in
            guard !items.isEmpty else { return }
            photoItems = []
            Task {
                for (i, item) in items.enumerated() {
                    guard let data = try? await item.loadTransferable(type: Data.self) else { continue }
                    let jpeg = UIImage(data: data)?.jpegData(compressionQuality: 0.85) ?? data
                    await model.attach(data: jpeg, name: "foto-\(i + 1).jpg", type: "image/jpeg", api: api)
                }
            }
        }
        .fileImporter(isPresented: $showFiles, allowedContentTypes: [.item], allowsMultipleSelection: true) { result in
            guard case let .success(urls) = result else { return }
            Task {
                for url in urls {
                    let scoped = url.startAccessingSecurityScopedResource()
                    defer { if scoped { url.stopAccessingSecurityScopedResource() } }
                    guard let data = try? Data(contentsOf: url) else { continue }
                    let type = UTType(filenameExtension: url.pathExtension)?.preferredMIMEType ?? "application/octet-stream"
                    await model.attach(data: data, name: url.lastPathComponent, type: type, api: api)
                }
            }
        }
    }

    private var canSend: Bool {
        !sending && model.uploading == 0
            && (!model.draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                || (model.editing == nil && (!model.attachments.isEmpty || !model.threadQuotes.isEmpty)))
    }
}
