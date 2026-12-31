import SwiftUI

/// The add on its way and what it said. The pane owns it, not the sheet: closing the sheet neither loses the answer nor
/// lets a second tap add the same agent again.
@MainActor
@Observable
final class AddAgentModel {
    struct Target: Equatable { let machine: String; let kind: String }

    var adding: Target?
    /// The computer the last add failed on, and why.
    var failed: (machine: String, text: String)?
    /// The agent just added: the sheet closes on it and the pane reads its list again.
    var added: String?

    /// One tap: that agent on that computer, on in this room, with the next free name.
    func add(_ target: Target, taken: Set<String>, api: ChatAPI, room: String) {
        guard adding == nil else { return }
        adding = target
        failed = nil
        added = nil
        Task {
            do {
                let name = try await AddAgentRules.addWithFreeName(target.kind, taken: taken, isClash: { ($0 as? APIError)?.status == 409 }) { name in
                    if !HomeModel.usesSampleData { _ = try await api.createPersona(machine: target.machine, kind: target.kind, name: name, book: room) }
                }
                adding = nil
                added = name
            } catch {
                adding = nil
                let text = Self.text(error)
                failed = (target.machine, text)
                AccessibilityNotification.Announcement(text).post()
            }
        }
    }

    private static func text(_ error: Error) -> String {
        switch (error as? APIError)?.status {
        case 409: String(localized: "Esse nome já está em uso.")
        case 400: String(localized: "Use letras minúsculas, números e -.")
        default: ErrorText.say(error, String(localized: "Não deu para adicionar o agent."), context: "agents.add")
        }
    }
}

/// agents.add-dialog: "Adicionar agent" (Gimenes, deco.chat thread 0d4fa0f9; web AgentAddWizard.svelte,
/// decocms/chat#1780; chat-android AddAgentWizard.kt), with two ways and one text button at its foot between them.
/// - bring, when one of your computers can open an agent: every computer with each agent it can run. One tap adds it with
///   the next free name and closes the sheet; it shows in "Seus agents" as it opens. The computers that are off are one
///   muted line (folded when there are more).
/// - prompt, when none can: the short prompt for this room, a film of what to do with it (AgentTutorial) and the share
///   sheet. When an agent of yours arrives, the sheet closes on it.
/// `DECO_ADD_AGENT=bringing|failed|noAi|none|off|prompt|sent` (sample data) opens it on a state, for the screenshots.
struct AddAgentSheet: View {
    let model: RoomModel
    let api: ChatAPI
    let room: AgentsRoom?
    let adder: AddAgentModel
    let done: () -> Void

    enum Way { case bring, prompt }
    /// nil until it opens: then your computers when one can open an agent, else the prompt.
    @State private var way: Way?
    @State private var showOff = false
    @State private var sharing = false
    @State private var sent = false
    /// Your agents when the sheet opened: one more in the prompt's way has arrived.
    @State private var known: Set<String> = []
    @State private var sample: [AgentsRoom.Machine]?

    static func kindName(_ kind: String) -> String { kind == "codex" ? "Codex" : "Claude Code" }

    struct Card { let machine: AgentsRoom.Machine; let kinds: [String] }

    /// Web wizardCards: computers (not sandboxes), the ones that can open an agent first.
    private var cards: [Card] {
        let all = (sample ?? room?.machines ?? []).filter { $0.kind != "sandbox" }
            .map { Card(machine: $0, kinds: AddAgentRules.offers(online: $0.online, kinds: $0.kinds)) }
        return all.filter { !$0.kinds.isEmpty } + all.filter { $0.kinds.isEmpty }
    }

    /// Every name of yours here, so the suggestion is free.
    private var taken: Set<String> {
        Set((room?.agents ?? []).filter { $0.email == model.me }.compactMap(\.name) + (room?.personas ?? []).map(\.name)
            + (room?.mine ?? []).compactMap(\.name) + (room?.callable ?? []).filter { $0.email == model.me }.map(\.name))
    }

    private var mineIDs: Set<String> { Set((room?.mine ?? []).map(\.id) + (room?.personas ?? []).map(\.id)) }

    private var origin: String { api.origin.absoluteString }
    private var prompt: String { AddAgentRules.connectPrompt(origin: origin, room: model.book.id) }

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.lg) {
            heading
            ScrollView {
                VStack(alignment: .leading, spacing: Spacing.md) {
                    if way == .prompt { promptWay } else { computers }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .scrollBounceBehavior(.basedOnSize)
            foot
        }
        .padding(.horizontal, Spacing.xl).padding(.top, Spacing.xxl).padding(.bottom, Spacing.md)
        .background(Theme.background)
        // One size for both ways: the button that changes the way stays under the finger.
        .presentationDetents([.fraction(0.7), .large])
        .presentationDragIndicator(.visible)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier(A11y.Agents.wizard)
        .onAppear(perform: open)
        .onChange(of: adder.added) { _, name in if name != nil { done() } }
        .onChange(of: mineIDs) { _, now in if way == .prompt, !now.isSubset(of: known) { done() } }
        .sheet(isPresented: $sharing) {
            ShareText(text: prompt) { completed in
                sharing = false
                if completed { sent = true }
            }
            .presentationDetents([.medium, .large])
        }
    }

    private func open() {
        guard way == nil else { return }
        adder.failed = nil
        adder.added = nil
        known = mineIDs
        gallery()
        if way == nil { way = cards.contains { !$0.kinds.isEmpty } ? .bring : .prompt }
    }

    private func gallery() {
        guard HomeModel.usesSampleData, let state = ProcessInfo.processInfo.environment["DECO_ADD_AGENT"] else { return }
        let first = cards.first?.machine.id ?? ""
        switch state {
        case "bringing": adder.adding = .init(machine: first, kind: "claude")
        case "failed": adder.failed = (first, String(localized: "Não deu para adicionar o agent."))
        case "noAi": sample = [.init(id: "m1", name: "MacBook", kind: "herdr-app", online: true, on: true, kinds: [:])]; way = .bring
        case "none": sample = []; way = .bring
        case "off":
            sample = ["iMac", "Mac Studio"].enumerated().map { .init(id: "o\($0.offset)", name: $0.element, kind: "herdr-app", online: false, on: false, kinds: ["claude": "2"]) }
            way = .bring
            showOff = true
        case "prompt": way = .prompt
        case "sent": way = .prompt; sent = true
        default: break
        }
    }

    // MARK: Parts

    private var heading: some View {
        HStack(alignment: .top, spacing: Spacing.md) {
            VStack(alignment: .leading, spacing: Spacing.xs) {
                Text("Adicionar agent").font(.inter(.headline).weight(.semibold)).accessibilityAddTraits(.isHeader)
                Text(way == .prompt ? "Mande isto pro seu computador e cole no Claude Code ou no Codex."
                    : "Escolha onde ele roda. Um clique traz ele pra esta sala.")
                    .font(.inter(.footnote)).foregroundStyle(Theme.mutedForeground).fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
            Button { done() } label: { Image(systemName: "xmark") }
                .buttonStyle(.decoIcon).accessibilityLabel(Text("Fechar")).accessibilityIdentifier(A11y.Agents.wizardClose)
        }
    }

    @ViewBuilder private var computers: some View {
        let off = cards.filter { !$0.machine.online }
        ForEach(cards.filter(\.machine.online), id: \.machine.id) { computer($0) }
        if cards.isEmpty { noComputer }
        if off.count > 1 {
            Button { withAnimation { showOff.toggle() } } label: {
                HStack(spacing: Spacing.sm) {
                    Image(systemName: showOff ? "chevron.down" : "chevron.right").font(.system(size: 10, weight: .semibold))
                    Text("\(off.count) desligados")
                }
                .font(.inter(.footnote)).foregroundStyle(Theme.mutedForeground)
                .frame(minHeight: 44).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityValue(showOff ? Text("aberto") : Text("fechado"))
            .accessibilityIdentifier(A11y.Agents.wizardOff)
        }
        if showOff || off.count == 1 { ForEach(off, id: \.machine.id) { computer($0) } }
    }

    /// A computer: its name, and each agent it can run as a button that brings it. Off, or with no agent: one line.
    private func computer(_ card: Card) -> some View {
        let machine = card.machine
        return box {
            HStack(spacing: Spacing.md) {
                Image(systemName: "laptopcomputer").font(.system(size: 14)).accessibilityHidden(true)
                Text(verbatim: AddAgentRules.isAddress(machine.name) ? String(localized: "Computador") : machine.name)
                    .font(.inter(.subheadline).weight(.medium)).lineLimit(1)
                Spacer(minLength: Spacing.md)
                if !machine.online {
                    Group {
                        if let seen = machine.seen_at {
                            Text("visto \(Date(timeIntervalSince1970: seen / 1000), format: .relative(presentation: .named))")
                        } else {
                            Text("offline")
                        }
                    }
                    .font(.inter(.caption)).foregroundStyle(Theme.mutedForeground)
                }
            }
            .foregroundStyle(machine.online ? Theme.foreground : Theme.mutedForeground)
            if !card.kinds.isEmpty {
                // Two columns, as the web: one agent takes half.
                HStack(spacing: Spacing.sm) {
                    ForEach(card.kinds, id: \.self) { bringButton(.init(machine: machine.id, kind: $0)) }
                    if card.kinds.count == 1 { Color.clear.frame(maxWidth: .infinity, maxHeight: 1) }
                }
            } else if machine.online {
                Text("Instale o Claude Code ou o Codex nele.").font(.inter(.caption)).foregroundStyle(Theme.mutedForeground)
            }
            if let failed = adder.failed, failed.machine == machine.id {
                Text(verbatim: failed.text).font(.inter(.caption)).foregroundStyle(Theme.destructive)
                    .accessibilityIdentifier(A11y.Agents.wizardError)
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier(A11y.Agents.wizardMachine(machine.id))
    }

    private func bringButton(_ target: AddAgentModel.Target) -> some View {
        Button { adder.add(target, taken: taken, api: api, room: model.book.id) } label: {
            HStack(spacing: Spacing.md) {
                Text(verbatim: Theme.agentMark(target.kind)).font(.system(size: 12, weight: .bold)).foregroundStyle(Theme.agentGlyph(target.kind))
                    .frame(width: 24, height: 24)
                    .background(RoundedRectangle(cornerRadius: Radius.sm).fill(Theme.agentTile(target.kind)))
                    .accessibilityHidden(true)
                Text(verbatim: Self.kindName(target.kind)).lineLimit(1).minimumScaleFactor(0.8)
                Spacer(minLength: 0)
                if adder.adding == target { ProgressView().controlSize(.mini) }
            }
            // The large button's padding is 18; the web's here is 8 (`px-2`).
            .padding(.horizontal, -10)
            .frame(maxWidth: .infinity)
        }
        .buttonStyle(.deco(.outline)).controlSize(.large)
        .disabled(adder.adding != nil)
        .accessibilityIdentifier(A11y.Agents.pick(target.machine, target.kind))
    }

    private var noComputer: some View {
        box {
            VStack(alignment: .leading, spacing: Spacing.xs) {
                Text("Nenhum computador conectado").font(.inter(.subheadline).weight(.medium))
                Text("Abra o app deco.chat no seu computador e ele aparece aqui.").font(.inter(.caption)).foregroundStyle(Theme.mutedForeground)
                Link(destination: api.origin.appending(path: "download")) { linkText(Text("Baixar")) }
                    .accessibilityIdentifier(A11y.Agents.wizardDownload)
            }
        }
    }

    @ViewBuilder private var promptWay: some View {
        AgentTutorial(prompt: prompt)
        Button { sharing = true } label: {
            Text(verbatim: prompt).font(.inter(.caption, design: .monospaced)).lineSpacing(5).multilineTextAlignment(.leading)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, Spacing.lg).padding(.vertical, Spacing.md)
                .background(RoundedRectangle(cornerRadius: Radius.control).fill(Theme.muted))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain).accessibilityIdentifier(A11y.Agents.promptLine)
        Button { sharing = true } label: {
            Label("Mandar pro meu computador", systemImage: "square.and.arrow.up").frame(maxWidth: .infinity)
        }
        .buttonStyle(.deco).accessibilityIdentifier(A11y.Agents.wizardSend)
    }

    private var foot: some View {
        HStack(spacing: Spacing.lg) {
            Button {
                adder.failed = nil
                way = way == .prompt ? .bring : .prompt
            } label: { linkText(way == .prompt ? Text("Usar meus computadores") : Text("Usar um prompt")) }
                .buttonStyle(.plain).disabled(adder.adding != nil)
                .accessibilityIdentifier(A11y.Agents.way(way == .prompt ? "bring" : "prompt"))
            Spacer(minLength: 0)
            if way == .prompt, sent {
                HStack(spacing: Spacing.md) {
                    ProgressView().controlSize(.mini)
                    Text("Esperando seu agent…").font(.inter(.footnote)).foregroundStyle(Theme.mutedForeground)
                }
                .accessibilityElement(children: .combine).accessibilityIdentifier(A11y.Agents.wizardWaiting)
            }
        }
    }

    /// An underlined small link (web `LINK`), with a whole touch target.
    private func linkText(_ text: Text) -> some View {
        text.underline().font(.inter(.footnote)).foregroundStyle(Theme.mutedForeground).frame(minHeight: 44).contentShape(Rectangle())
    }

    private func box(@ViewBuilder _ content: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: Spacing.md) { content() }
            .padding(Spacing.lg).frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: Radius.card).fill(Theme.muted))
    }
}

/// How to use the prompt, as a looping film (web AgentTutorial.svelte): a terminal opens Claude Code, the prompt is
/// typed, then it connects. Dark in both themes, as a terminal is, and always one size. With reduced motion, and in the
/// sample data (a UI test waits for a still screen), it is the last picture.
struct AgentTutorial: View {
    let prompt: String
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var start = Date()

    var body: some View {
        let length = AddAgentRules.filmLength(prompt)
        Group {
            if reduceMotion || HomeModel.usesSampleData {
                picture(AddAgentRules.film(at: length - 1, prompt: prompt))
            } else {
                TimelineView(.periodic(from: start, by: 0.05)) { context in
                    picture(AddAgentRules.film(at: max(0, Int(context.date.timeIntervalSince(start) * 1000)) % length, prompt: prompt))
                }
            }
        }
        .environment(\.colorScheme, .dark)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text("Abra o Claude Code, cole o prompt, aperte Enter e clique em Permitir no navegador."))
        .accessibilityAddTraits(.isImage)
        .accessibilityIdentifier(A11y.Agents.tutorial)
    }

    private func picture(_ frame: AddAgentRules.Frame) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: Spacing.sm) {
                ForEach(0 ..< 3, id: \.self) { _ in Circle().fill(Theme.mutedForeground.opacity(0.4)).frame(width: 8, height: 8) }
                Text(verbatim: frame.opened ? "Claude Code" : "Terminal").foregroundStyle(Theme.mutedForeground)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 10).frame(height: 24).background(Theme.muted)
            VStack(alignment: .leading, spacing: Spacing.xs) {
                if frame.opened {
                    Text(verbatim: "✻ Claude Code").foregroundStyle(Theme.agentName("claude"))
                    typed(">", frame.typed, caret: !frame.sent).lineLimit(4)
                        .padding(.horizontal, Spacing.md).padding(.vertical, Spacing.xs)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(RoundedRectangle(cornerRadius: Radius.sm).fill(frame.sent ? Theme.muted : .clear))
                        .overlay(RoundedRectangle(cornerRadius: Radius.sm).strokeBorder(Theme.border, lineWidth: frame.sent ? 0 : 1))
                    if frame.lines > 0 { Text(verbatim: "✻ \(String(localized: "Conectando ao deco.chat…"))").foregroundStyle(Theme.agentName("claude")) }
                    if frame.lines > 1 { Text(verbatim: "✻ \(String(localized: "Clique em Permitir no navegador"))").foregroundStyle(Theme.agentName("claude")) }
                    if frame.lines > 2 {
                        Label("Conectado. Ouvindo esta sala.", systemImage: "checkmark").foregroundStyle(Theme.brandLime)
                    }
                } else {
                    typed("~ $", frame.command, caret: true)
                }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, Spacing.lg).padding(.vertical, Spacing.md)
        }
        // A drawing: its text does not grow with Dynamic Type, or it would not fit its one size.
        .font(.system(size: 12, design: .monospaced)).lineSpacing(2)
        .frame(maxWidth: .infinity, alignment: .leading).frame(height: 208, alignment: .top)
        .background(Theme.background).clipShape(RoundedRectangle(cornerRadius: Radius.card))
    }

    private func typed(_ mark: String, _ text: String, caret: Bool) -> Text {
        Text(verbatim: mark + " ").foregroundStyle(Theme.mutedForeground)
            + Text(verbatim: text + (caret ? "▍" : "")).foregroundStyle(Theme.foreground)
    }
}

/// The share sheet with a text, saying if it was sent (ShareLink does not say).
private struct ShareText: UIViewControllerRepresentable {
    let text: String
    let finished: (Bool) -> Void

    func makeUIViewController(context _: Context) -> UIActivityViewController {
        let controller = UIActivityViewController(activityItems: [text], applicationActivities: nil)
        controller.completionWithItemsHandler = { _, completed, _, _ in finished(completed) }
        return controller
    }

    func updateUIViewController(_: UIActivityViewController, context _: Context) {}
}
