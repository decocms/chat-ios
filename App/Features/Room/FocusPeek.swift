import SwiftUI

/// room-shell.focus-peek (web room-shell/FocusPeek.svelte; Android features/chat/FocusPeek.kt): while Doc covers the
/// chat, one quiet line over the foot bar says what came back since it opened. That can be a reply, an agent at work
/// (✻ turning beside what it said last), your own message as sent for 4 s, or "Não enviada" until you see it in the
/// chat, where it has "Tentar de novo". A tap puts the chat back.
enum FocusPeek {
    /// Your own message shows as sent this long, then the line goes (an agent or a reply brings it back).
    static let sentFor: Duration = .seconds(4)

    struct Line: Equatable {
        let who: String
        let text: String
        var failed = false
        var working = false
        var sent = false
    }

    /// What it says of a message: its text on one line, else its first file's name.
    static func snippet(_ text: String, files: [String]) -> String {
        let one = text.replacing(/\s+/, with: " ").trimmingCharacters(in: .whitespaces)
        return one.isEmpty ? files.first ?? "" : one
    }

    /// The last message since `since` (ms) with text or files.
    static func reply(_ messages: [Message], since: Double) -> Message? {
        messages.last { $0.ts > since && !$0.deleted && (!$0.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || !$0.files.isEmpty) }
    }

    /// Your agents write with your email: theirs is a reply, not your message.
    static func mine(_ reply: Message?, me: String?) -> Bool { reply.map { $0.author == me && $0.kind != "agent" } ?? false }

    /// web FocusPeek `line`: a failed send first; else the reply (yours until `seenSent` is its id); else the agents at
    /// work (`workers`, their names); else nothing.
    static func line(reply: Message?, me: String?, failed: Outbox.Item?, seenSent: Int?, workers: [String],
                     author: (Message) -> String) -> Line? {
        if let failed {
            return Line(who: String(localized: "Não enviada"), text: snippet(failed.text, files: failed.files.map(\.name)), failed: true)
        }
        let mine = mine(reply, me: me)
        if let reply, !(mine && seenSent == reply.id) {
            return Line(who: mine ? String(localized: "Você") : author(reply), text: snippet(reply.text, files: reply.files.map(\.name)),
                        working: !mine && !workers.isEmpty, sent: mine)
        }
        if !workers.isEmpty {
            return Line(who: workers.joined(separator: ", "),
                        text: workers.count == 1 ? String(localized: "está trabalhando nisso") : String(localized: "estão trabalhando nisso"),
                        working: true)
        }
        return nil
    }
}

/// The pill itself (web FocusPeek.svelte's button): rounded-full, border, background, px-3.5 py-1.5, text-sm muted
/// with the name in foreground; a soft shadow.
struct FocusPeekLine: View {
    let model: RoomModel
    let onOpen: () -> Void
    /// Only what arrived since the pane opened.
    @State private var since = Date().timeIntervalSince1970 * 1000
    @State private var seenSent: Int?
    @State private var turning = false

    var body: some View {
        let reply = FocusPeek.reply(model.messages, since: since)
        let failed = model.outbox.first { $0.thread == model.thread && $0.failed }
        let line = FocusPeek.line(reply: reply, me: model.me, failed: failed, seenSent: seenSent, workers: model.workers,
                                  author: { model.name(of: $0) })
        Group {
            if let line {
                Button(action: onOpen) {
                    HStack(spacing: Spacing.sm) {
                        if line.failed {
                            Image(systemName: "exclamationmark.circle").font(.inter(size: 14)).foregroundStyle(Theme.destructive)
                        }
                        if line.working {
                            Text(verbatim: "✻").foregroundStyle(Theme.agentName(nil))
                                .rotationEffect(.degrees(turning ? 360 : 0))
                                .animation(.linear(duration: 1).repeatForever(autoreverses: false), value: turning)
                                .onAppear { turning = true }
                                .accessibilityHidden(true)
                        }
                        Text(verbatim: line.who).fontWeight(.medium).foregroundStyle(Theme.foreground).layoutPriority(1)
                        Text(verbatim: line.text).foregroundStyle(Theme.mutedForeground).lineLimit(1)
                        if line.sent { Text(verbatim: "✓").font(.inter(size: 12)).foregroundStyle(Theme.mutedForeground).accessibilityHidden(true) }
                    }
                    .font(.inter(size: 14))
                    .lineLimit(1)
                    .padding(.horizontal, 14).padding(.vertical, 6)
                    .background(Capsule().fill(Theme.background))
                    .overlay(Capsule().strokeBorder(Theme.border, lineWidth: 1))
                    .shadow(color: .black.opacity(0.12), radius: 5, y: 2)
                }
                .buttonStyle(.plain)
                .padding(.horizontal, Spacing.screen).padding(.bottom, Spacing.sm)
                .accessibilityIdentifier(A11y.Pane.focusPeek)
            }
        }
        // Your own message: a 4 s receipt, then the line goes.
        .task(id: FocusPeek.mine(reply, me: model.me) ? reply?.id : nil) {
            guard let id = FocusPeek.mine(reply, me: model.me) ? reply?.id : nil else { return }
            try? await Task.sleep(for: FocusPeek.sentFor)
            if !Task.isCancelled { seenSent = id }
        }
    }
}
