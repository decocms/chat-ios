import SwiftUI

/// composer.wait-done (web waits/doneAction.ts): what "done" is for each wait of the thread on you, in the one bar over
/// the composer. Your Claude's questions (a) are ComposerAsks; this is the rest the bar handles:
///   m  a message for you:   Responder (your reply resolves it) · ✓ Feito (resolves it, with Desfazer)
///   b  your agent stuck:    Responder · ✓ Feito
/// A task of yours in review (t) has no card: its chip (ReviewChip) goes to the agent's message that asks for the ok
/// (web waits/doneAction.ts reviewJumps, decocms/chat#1660; Pamela, deco.chat thread 3bf05c29).
enum DoneWaits {
    /// The kinds, in the order the bar shows them (web DONE_ORDER b › a › m › t › e).
    static let order: [Character] = ["b", "a", "m", "t", "e"]
    /// The kinds the composer's bar takes (web Composer.svelte `firstDone(waits, ["b", "m"])`).
    static let composerKinds: [Character] = ["b", "m"]

    /// This thread's waits on you that the bar handles (web room-scope `wait.thread === writesTo`).
    static func here(_ waits: [Me.Wait], room: String, thread: String) -> [Me.Wait] {
        waits.filter { $0.book_id == room && ($0.thread ?? RoomModel.main) == thread && $0.ref.first.map(composerKinds.contains) == true }
    }

    /// The wait the bar shows first: the highest kind, then the oldest (web firstDone).
    static func first(_ waits: [Me.Wait]) -> Me.Wait? {
        waits.filter { $0.ref.first.map(composerKinds.contains) == true }
            .min { a, b in
                let ka = order.firstIndex(of: a.ref.first!) ?? 9, kb = order.firstIndex(of: b.ref.first!) ?? 9
                return ka != kb ? ka < kb : a.ts < b.ts
            }
    }

    /// The bar's title (web doneTitle).
    static func title(_ wait: Me.Wait) -> String {
        switch wait.ref.first {
        case "b": String(localized: "Seu agent espera você no terminal")
        case "m": String(localized: "Uma mensagem pra você")
        default: ""
        }
    }

    /// The badge's icon of a kind (web waits/badge.ts BADGE_ICON).
    static func icon(_ wait: Me.Wait) -> String {
        switch wait.ref.first {
        case "b": "exclamationmark.circle"
        case "m": "at"
        case "t": "checkmark"
        default: "clock"
        }
    }

    enum Effect: Equatable { case compose, resolve }
    struct Action: Equatable {
        let label: String
        let effect: Effect
        var primary = false
        var check = false
    }

    /// The actions of a wait, the main one first; "Outra coisa…" last when none hands over to the composer (web
    /// doneActions + ComposerAsk `waitActions`).
    static func actions(_ wait: Me.Wait) -> [Action] {
        switch wait.ref.first {
        case "m", "b":
            [Action(label: String(localized: "Responder"), effect: .compose, primary: true),
             Action(label: String(localized: "Feito"), effect: .resolve, check: true)]
        default: []
        }
    }
}

/// The thread's tasks of yours in review with an ask to go to (App/Core/ReviewAsk.swift `ReviewJumps`).
extension ReviewJumps {
    static func of(_ waits: [Me.Wait], room: String, thread: String) -> [Jump<Me.Wait>] {
        order(waits.filter { $0.book_id == room && ($0.thread ?? RoomModel.main) == thread }, ref: \.ref, about: \.about)
    }

    static func label(_ jumps: [Jump<Me.Wait>]) -> String {
        label(count: jumps.count, about: jumps.first?.item.about, title: jumps.first?.item.text ?? "")
    }
}

/// The chip over the composer for the thread's tasks of yours in review (web Composer.svelte data-review-chip): a tap
/// goes to the agent's message that asks for the ok, scrolled to and lit; with several, each tap goes to the next one.
/// You answer there, in the conversation, and the room takes the task out of review.
struct ReviewChip: View {
    let jumps: [ReviewJumps.Jump<Me.Wait>]
    /// The ask the next tap goes to: past the first, the hint says "Próximo" (web `jumpAt > 0`).
    let at: Int
    let jump: () -> Void

    var body: some View {
        Button(action: jump) {
            HStack(spacing: 6) {
                Image(systemName: "checkmark").imageScale(.small)
                Text(ReviewJumps.label(jumps)).lineLimit(1).truncationMode(.tail)
                Text(ReviewJumps.hint(count: jumps.count, at: at))
                    .foregroundStyle(Theme.mutedForeground)
            }
            .font(.inter(.caption).weight(.medium)).foregroundStyle(Theme.foreground)
            .padding(.horizontal, 10).frame(height: 28)
            .background(Capsule().fill(Theme.muted))
            .overlay(Capsule().strokeBorder(Theme.border))
        }
        .buttonStyle(.plain)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 12).padding(.top, 8)
        .accessibilityIdentifier(A11y.Room.reviewChip)
    }
}

/// The thread's wait, folded to a pill over the composer until a tap opens it (web Composer.svelte `folded`, data-ask-pill).
struct WaitPill: View {
    let wait: Me.Wait
    let open: () -> Void

    var body: some View {
        Button(action: open) {
            HStack(spacing: 6) {
                Image(systemName: DoneWaits.icon(wait)).imageScale(.small)
                Text(DoneWaits.title(wait)).lineLimit(1).truncationMode(.tail)
                Text("Responder").foregroundStyle(Theme.mutedForeground)
            }
            .font(.inter(.caption).weight(.medium)).foregroundStyle(Theme.foreground)
            .padding(.horizontal, 10).frame(height: 28)
            .background(Capsule().fill(Theme.muted))
            .overlay(Capsule().strokeBorder(Theme.border))
        }
        .buttonStyle(.plain)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 12).padding(.top, 8)
        .accessibilityIdentifier(A11y.Room.waitPill)
    }
}

/// The thread's wait opened in the composer's place (web ComposerAsk.svelte `waitNow`): its title, its text and its
/// actions; × folds it back to the pill.
struct WaitCard: View {
    let wait: Me.Wait
    let busy: Bool
    let run: (DoneWaits.Action) -> Void
    let close: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .top, spacing: 8) {
                Image(systemName: DoneWaits.icon(wait)).font(.inter(.footnote))
                    .foregroundStyle(wait.ref.hasPrefix("b") ? Theme.destructive : Theme.brandPurpleText)
                    .frame(width: 24, height: 24)
                    .background(RoundedRectangle(cornerRadius: 6).fill(Theme.background))
                VStack(alignment: .leading, spacing: 2) {
                    Text(DoneWaits.title(wait)).font(.inter(.subheadline).weight(.medium))
                    if let text = wait.text, !text.isEmpty {
                        Text(String.strippingMarkdownForPreview(text)).font(.inter(.subheadline))
                            .foregroundStyle(Theme.mutedForeground).lineLimit(3)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                Button(action: close) { DecoIcon("x", size: 16).font(.inter(.footnote)) }
                    .buttonStyle(.plain).foregroundStyle(Theme.mutedForeground)
                    .frame(width: 28, height: 28)
                    .keyboardShortcut(.escape, modifiers: [])
                    .disabled(busy)
                    .accessibilityLabel(Text("Fechar"))
                    .accessibilityIdentifier(A11y.Room.waitClose)
            }
            .accessibilityElement(children: .combine)
            VStack(spacing: 4) {
                ForEach(Array(DoneWaits.actions(wait).enumerated()), id: \.offset) { index, action in
                    Button { run(action) } label: {
                        HStack(spacing: 8) {
                            Group {
                                if action.check { Image(systemName: "checkmark") } else { Text("\(index + 1)") }
                            }
                            .font(.inter(.caption).weight(.medium)).frame(width: 20, height: 20)
                            .background(RoundedRectangle(cornerRadius: 5).fill(Theme.muted))
                            Text(action.label)
                                .foregroundStyle(action.primary || action.effect == .compose ? Theme.foreground : Theme.mutedForeground)
                            Spacer(minLength: 0)
                        }
                        .font(.inter(.subheadline))
                        .padding(.horizontal, 10).padding(.vertical, 8)
                        .background(RoundedRectangle(cornerRadius: 8).fill(Theme.background))
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .keyboardShortcut(KeyEquivalent(Character(String(index + 1))), modifiers: [])
                    .disabled(busy)
                    .accessibilityIdentifier(A11y.Room.waitAction(index))
                }
            }
        }
        .padding(12)
        .background(RoundedRectangle(cornerRadius: 16).fill(Theme.muted))
        .padding(.horizontal, 12).padding(.vertical, 8)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(Text(DoneWaits.title(wait)))
        .accessibilityIdentifier(A11y.Room.waitCard(wait.ref))
    }
}

/// "✓ Feito · Desfazer" over the composer for 5 s after ✓ Feito (web Composer.svelte `undo`, data-done-undo).
struct WaitUndoRow: View {
    let undo: () -> Void

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: "checkmark").imageScale(.small)
            Text("Feito")
            Button("Desfazer", action: undo)
                .buttonStyle(.plain).fontWeight(.medium).foregroundStyle(Theme.foreground)
                .accessibilityIdentifier(A11y.Room.waitUndo)
            Spacer(minLength: 0)
        }
        .font(.inter(.caption)).foregroundStyle(Theme.mutedForeground)
        .padding(.horizontal, 12).padding(.top, 8)
        .accessibilityElement(children: .contain)
    }
}
