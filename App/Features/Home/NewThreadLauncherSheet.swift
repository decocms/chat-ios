import SwiftUI

extension NewThreadLauncher {
    /// A thread made with ⌘↩ (you stay where you are): the toast's room and its Abrir.
    struct Made: Equatable {
        let room: String
        let title: String
        let thread: String
    }
}

/// "Nova thread" (web app-navigation/NewThreadLauncher.svelte, decocms/chat#1572; Viktor's mock v2, deco.chat
/// b1e9be13fb69): on a phone the web's bottom drawer, here a sheet from the bottom. Its composer is the room's own
/// (RoomComposer), fed by the picked room's model (RoomModel `detach`: no socket, the room's commands over the content
/// API), so @, files, emoji and dictation work as in the room. From the Inbox's + the room is a picker at the header's
/// right ("em <sala> ⌄"): the room you opened last, then search, Recentes (⌘1…⌘9) and Outras salas. From a room's +
/// the room is fixed: "Nova thread em <sala>". Send makes the thread with the composer as its first message (RoomModel
/// `startThread`) and opens it; ⌘↩ makes it and keeps you where you are. Closing keeps the draft (one per room, the
/// Inbox's with its room) while the app lives.
struct NewThreadLauncherSheet: View {
    let target: NewThreadLauncher.Target
    /// Your rooms in `threadRooms`' order (the Inbox's picker); empty from a room.
    var rooms: [NewThreadLauncher.Room] = []
    /// The rooms as the list has them (their icons, members); from a room, that room.
    var books: [String: Book] = [:]
    /// The room on screen, if any: the picker starts on it.
    var onScreen: String? = nil
    let api: ChatAPI
    let me: String?
    /// The thread was made. `open`: open it (send); else you stay (⌘↩) and the caller shows the toast.
    let made: (_ made: NewThreadLauncher.Made, _ open: Bool) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var room: String?
    /// The picked room's model: the composer's draft, files and @.
    @State private var model: RoomModel?
    /// The room the launcher opened on: the picker marks it "atual".
    @State private var initial: String?
    @State private var busy = false
    @State private var failed = false
    @State private var picking = false
    @State private var switched: String?
    @State private var finished = false
    @State private var showEmoji = false
    @State private var sendingThread: String?
    @FocusState private var focused: Bool

    private var key: String { NewThreadLauncher.draftKey(target) }
    private var fixed: (id: String, title: String)? {
        if case let .room(id, title) = target { return (id, title) }
        return nil
    }
    private var groups: (recent: [NewThreadLauncher.Room], others: [NewThreadLauncher.Room]) {
        NewThreadLauncher.pickerGroups(rooms)
    }
    private var order: [String] { (groups.recent + groups.others).map(\.id) }
    private var roomTitle: String { fixed?.title ?? rooms.first { $0.id == room }?.title ?? "" }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            header
            if let model {
                RoomComposer(model: model, api: api, focused: $focused, sendingThread: $sendingThread,
                             placeholder: String(localized: "Escreva a primeira mensagem…"), onEmoji: { showEmoji = true },
                             send: { await create(stay: false) }, polls: false)
                    .id(model.book.id)
                    .disabled(busy)
                    .onChange(of: model.draft) { _, _ in failed = false }
            }
            if failed {
                Text("Não deu pra criar a thread.").font(.inter(.caption)).foregroundStyle(Theme.destructive)
                    .padding(.horizontal, 16)
                    .accessibilityIdentifier(A11y.Room.newThreadError)
            }
            Spacer(minLength: 0)
        }
        .padding(.top, 20)
        .background { keys }
        .presentationDetents([.height(220), .medium, .large])
        .presentationDragIndicator(.visible)
        .accessibilityIdentifier(A11y.Room.newThreadLauncher)
        .onAppear(perform: begin)
        .onDisappear {
            // Closing keeps the draft (web Esc: "fecha e guarda"); a made thread dropped it.
            if !finished, let model { NewThreadLauncher.Drafts.shared.keep(key, .init(text: model.draft, room: room)) }
        }
        .sheet(isPresented: $showEmoji) { EmojiPicker { model?.draft += $0 } }
        .sheet(isPresented: $picking) { picker }
    }

    /// "Nova thread em <sala>" from a room; else "Nova thread", then "em <sala ⌄>" at the right.
    private var header: some View {
        HStack(spacing: 8) {
            if let fixed {
                Text("Nova thread em").font(.inter(.headline))
                mark(fixed.id, fixed.title)
                Text(fixed.title).font(.inter(.headline)).lineLimit(1)
                    .accessibilityIdentifier(A11y.Room.newThreadFixed)
                Spacer(minLength: 0)
            } else {
                Text("Nova thread").font(.inter(.headline))
                Spacer(minLength: 0)
                if let switched {
                    Label(String(localized: "Agora em \(switched)"), systemImage: "checkmark")
                        .font(.inter(.caption).weight(.medium)).foregroundStyle(Theme.unread)
                        .lineLimit(1)
                }
                Text("em").font(.inter(.subheadline)).foregroundStyle(Theme.mutedForeground)
                Button { picking = true } label: {
                    HStack(spacing: 6) {
                        if let room { mark(room, roomTitle) }
                        Text(roomTitle).font(.inter(.subheadline).weight(.medium)).lineLimit(1)
                        DecoIcon("chevron-down", size: 14).foregroundStyle(Theme.mutedForeground)
                    }
                    .padding(.leading, 6).padding(.trailing, 8).frame(height: 32)
                    .background(Capsule().strokeBorder(Theme.border))
                    .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Trocar a sala da thread")
                .accessibilityValue(roomTitle)
                .accessibilityIdentifier(A11y.Room.newThreadRoom)
            }
        }
        .padding(.horizontal, 8)
    }

    @ViewBuilder private func mark(_ id: String, _ title: String) -> some View {
        RoomIcon(book: books[id] ?? Book(id: id, title: title, updatedAt: 0), size: 18)
    }

    /// The room picker (web `picker()`): search, Recentes with ⌘1…⌘9, Outras salas by name; "atual" on the room it
    /// opened on, a check on the picked one.
    private var picker: some View {
        RoomPicker(groups: groups, current: room, initial: initial, books: books) { pick($0, how: nil) }
    }

    /// Hardware keyboard (web `launcherKey`): ⌘↩ makes it and keeps you here; from the Inbox, ⌘↑ / ⌘↓ step through
    /// the rooms and ⌘1…⌘9 pick a recent one.
    private var keys: some View {
        ZStack {
            Button("") { Task { await create(stay: true) } }.keyboardShortcut(.return, modifiers: .command)
            if fixed == nil {
                Button("") { cycle(-1) }.keyboardShortcut(.upArrow, modifiers: .command)
                Button("") { cycle(1) }.keyboardShortcut(.downArrow, modifiers: .command)
                ForEach(Array(groups.recent.enumerated()), id: \.element.id) { index, one in
                    Button("") { pick(one.id, how: "⌘\(index + 1)") }
                        .keyboardShortcut(KeyEquivalent(Character("\(index + 1)")), modifiers: .command)
                }
            }
        }
        .opacity(0).accessibilityHidden(true)
    }

    // Opening: the draft of this launcher (closing kept it), else an empty one on the room on screen.
    private func begin() {
        let kept = NewThreadLauncher.Drafts.shared.read(key)
        if let fixed {
            initial = fixed.id
            room = fixed.id
        } else {
            initial = NewThreadLauncher.defaultRoom(rooms, onScreen: onScreen)
            room = kept?.room.flatMap { id in rooms.contains { $0.id == id } ? id : nil } ?? initial
        }
        load(text: kept?.text ?? "")
        focused = true
    }

    /// The picked room's composer: a model of that room, detached (no socket), on a new thread's id. The text goes
    /// with you to another room; files were uploaded to the room you left and stay there.
    private func load(text: String) {
        guard let room else { model = nil; return }
        let book = books[room] ?? Book(id: room, title: roomTitle, updatedAt: 0)
        let next = RoomModel(book: book, thread: RoomModel.newThreadID())
        next.detach(api: api, me: me)
        next.draft = text
        model = next
    }

    private func cycle(_ step: Int) {
        guard let next = NewThreadLauncher.cycleRoom(order, current: room, step: step) else { return }
        pick(next, how: step == 1 ? "⌘↓" : "⌘↑")
    }

    private func pick(_ id: String, how: String?) {
        picking = false
        if id != room {
            let text = model?.draft ?? ""
            room = id
            load(text: text)
        }
        let title = rooms.first { $0.id == id }?.title ?? ""
        switched = title
        Task {
            try? await Task.sleep(nanoseconds: 1_600_000_000)
            if switched == title { switched = nil }
        }
        focused = true
    }

    private func create(stay: Bool) async {
        guard !busy, let model, let where_ = room else { return }
        busy = true
        failed = false
        defer { busy = false }
        do {
            let thread = try await model.startThread(via: fixed == nil ? "inbox" : nil)
            NewThreadLauncher.Drafts.shared.drop(key)
            finished = true
            dismiss()
            made(.init(room: where_, title: roomTitle, thread: thread), !stay)
        } catch {
            failed = true
        }
    }
}

/// The launcher's room picker (web NewThreadLauncher `picker()`, a Command list in a popover; here a sheet).
private struct RoomPicker: View {
    let groups: (recent: [NewThreadLauncher.Room], others: [NewThreadLauncher.Room])
    let current: String?
    let initial: String?
    let books: [String: Book]
    let pick: (String) -> Void
    @State private var query = ""
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        let recent = NewThreadLauncher.matching(groups.recent, query)
        let others = NewThreadLauncher.matching(groups.others, query)
        NavigationStack {
            List {
                if recent.isEmpty && others.isEmpty {
                    Text("Nenhuma sala com esse nome.").font(.inter(.subheadline)).foregroundStyle(Theme.mutedForeground)
                }
                if !recent.isEmpty {
                    Section("Recentes") {
                        ForEach(recent) { one in
                            row(one, digit: groups.recent.firstIndex(of: one).map { $0 + 1 })
                        }
                    }
                }
                if !others.isEmpty {
                    Section("Outras salas") { ForEach(others) { row($0, digit: nil) } }
                }
            }
            .listStyle(.plain)
            .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always), prompt: Text("Buscar sala…"))
            .navigationTitle("Trocar a sala da thread").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Fechar") { dismiss() } } }
        }
        .presentationDetents([.medium, .large])
    }

    private func row(_ one: NewThreadLauncher.Room, digit: Int?) -> some View {
        Button { pick(one.id) } label: {
            HStack(spacing: 10) {
                RoomIcon(book: books[one.id] ?? Book(id: one.id, title: one.title, updatedAt: 0), size: 24)
                Text(one.title).font(.inter(.body)).lineLimit(1)
                Spacer(minLength: 0)
                if one.id == initial {
                    Text("atual").font(.inter(.caption)).foregroundStyle(Theme.mutedForeground)
                }
                if one.id == current { DecoIcon("check", size: 14) }
                if let digit, digit <= NewThreadLauncher.recentSlots {
                    Text(verbatim: "⌘\(digit)").font(.inter(.caption)).foregroundStyle(Theme.mutedForeground)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(one.id == current ? .isSelected : [])
        .accessibilityIdentifier(A11y.Room.newThreadRoomOption(one.id))
    }
}

/// After ⌘↩ (web NewThreadLauncher `made`): "Thread criada em <sala> · Abrir", for 8 s.
struct NewThreadMadeToast: View {
    let made: NewThreadLauncher.Made
    let open: () -> Void
    let close: () -> Void

    var body: some View {
        HStack(spacing: 10) {
            DecoIcon("check", size: 16)
            Text("Thread criada em \(made.title)").font(.inter(.footnote).weight(.medium)).lineLimit(1)
            Button("Abrir", action: open).font(.inter(.footnote).weight(.semibold)).foregroundStyle(Theme.link)
                .accessibilityIdentifier(A11y.Room.newThreadMadeOpen)
            Button(action: close) { DecoIcon("x", size: 14) }.accessibilityLabel("Fechar")
        }
        .padding(.horizontal, 14).padding(.vertical, 8)
        .background(Capsule().fill(.bar))
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier(A11y.Room.newThreadMade)
        .task(id: made.thread) {
            try? await Task.sleep(nanoseconds: 8_000_000_000)
            close()
        }
    }
}
