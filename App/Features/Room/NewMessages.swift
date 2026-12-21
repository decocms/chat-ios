import SwiftUI

/// New messages as in WhatsApp (web chat#1498, decision "wa-new-messages"; web features/chat-viewport/controller.ts):
/// the ↓ button over the composer (chat.new-messages-pill), the @ button over it, and the "N mensagens não lidas" line
/// (chat.unread-divider). The pure part, so the room view only asks.
enum NewMessages {
    /// web controller.ts FAR_SCREENS: more than this many chat heights above the newest message is "far": ↓ shows with
    /// no new message.
    static let farScreens: CGFloat = 1
    /// Within this of the newest message counts as at the bottom (the chat follows new messages).
    static let bottomSlack: CGFloat = 80
    /// web surface.ts `end`: from more than this many chat heights above the newest message, ↓ first jumps at once to
    /// one chat height above it, then glides the rest (web chat#1500, as WhatsApp).
    static let glideScreens: CGFloat = 2
    /// web controller.ts UNREAD_TOP: the "N mensagens não lidas" line lands this far down from the top of the chat.
    static let dividerTop: CGFloat = 48

    /// web controller.ts `pin` / `unpin`: within `bottomSlack` of the newest message is at the bottom. `below`: how far
    /// the end of the chat is under the bottom of what you see.
    static func atBottom(below: CGFloat) -> Bool { below <= bottomSlack }

    /// web controller.ts FAR_SCREENS: more than a chat height above the newest message.
    static func far(below: CGFloat, viewport: CGFloat) -> Bool { viewport > 0 && below > viewport * farScreens }

    /// web surface.ts `end`: ↓ jumps first (no animation) when the end is more than two chat heights down.
    static func jumpsFirst(below: CGFloat, viewport: CGFloat) -> Bool { viewport > 0 && below > viewport * glideScreens }

    /// web controller.ts `mine`: your own line (an agent's line in your name is not yours).
    static func mine(_ message: Message, me: String?) -> Bool {
        guard let me else { return false }
        return message.author == me && !message.isAgent
    }

    /// The read point of a thread when it opens: the room's `read_id` from /api/me as it was when the room opened,
    /// raised by the newest message you saw in this thread earlier in this visit. Nil (unknown): open at the newest.
    static func readPoint(room: Int?, seen: Int?) -> Int? {
        guard let room else { return nil }
        return max(room, seen ?? 0)
    }

    /// web controller.ts `firstUnread`: the first message after `point` that is not yours.
    static func firstUnread(_ messages: [Message], after point: Int?, me: String?) -> Int? {
        guard let point else { return nil }
        return messages.first { $0.id > point && !mine($0, me: me) }?.id
    }

    /// web controller.ts `unreadLine`: how many messages from the line's message on are not yours (nil: it is gone).
    static func unreadCount(_ messages: [Message], from id: Int, me: String?) -> Int? {
        guard let index = messages.firstIndex(where: { $0.id >= id }) else { return nil }
        return messages[index...].filter { !mine($0, me: me) }.count
    }

    /// web controller.ts `report`: the ↓ badge, the messages after the newest one when you left the bottom that are not
    /// yours.
    static func countBelow(_ messages: [Message], leftAt: Int?, me: String?) -> Int {
        guard let leftAt else { return 0 }
        return messages.filter { $0.id > leftAt && !mine($0, me: me) }.count
    }

    /// web controller.ts `report`: ↓ shows away from the newest message when new ones came or you are far above it.
    static func showsLatest(atBottom: Bool, count: Int, far: Bool) -> Bool { !atBottom && (count > 0 || far) }

    /// web controller.ts `mentionIds`: your mentions after `from` in the thread on screen, oldest first, less the ones
    /// you saw or jumped to.
    static func mentions(_ messages: [Message], from: Int?, passed: Set<Int>, me: String?,
                         mentionsYou: (Message) -> Bool) -> [Int] {
        guard let from else { return [] }
        return messages.filter { $0.id > from && !passed.contains($0.id) && !mine($0, me: me) && mentionsYou($0) }
            .map(\.id)
    }

    /// web JumpToLatest.svelte: "99+" past 99.
    static func badge(_ count: Int) -> String { count > 99 ? "99+" : "\(count)" }

    static func latestLabel(_ count: Int) -> String {
        switch count {
        case 0: String(localized: "Ir para a mensagem mais recente")
        case 1: String(localized: "1 mensagem nova. Ir para a mais recente")
        default: String(localized: "\(count) mensagens novas. Ir para a mais recente")
        }
    }

    static func mentionLabel(_ count: Int) -> String {
        count == 1 ? String(localized: "1 menção a você. Ir para ela")
            : String(localized: "\(count) menções a você. Ir para a próxima")
    }

    static func dividerLabel(_ count: Int) -> String {
        count == 1 ? String(localized: "1 mensagem não lida") : String(localized: "\(count) mensagens não lidas")
    }
}

/// web UnreadDivider.svelte: "N mensagens não lidas" over the first unread message of a thread when it opened.
struct UnreadDivider: View {
    let count: Int

    var body: some View {
        HStack(spacing: 12) {
            Rectangle().fill(Theme.unread.opacity(0.4)).frame(height: 1)
            Text(verbatim: NewMessages.dividerLabel(count))
                .font(.inter(.caption).weight(.semibold))
                .foregroundStyle(Theme.foreground)
                .padding(.horizontal, 12).padding(.vertical, 4)
                .background(Capsule().fill(Theme.card))
                .overlay(Capsule().stroke(Theme.border))
                .fixedSize()
            Rectangle().fill(Theme.unread.opacity(0.4)).frame(height: 1)
        }
        .padding(.horizontal, 12).padding(.top, 16).padding(.bottom, 12)
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
        .accessibilityIdentifier(A11y.Room.unreadDivider)
    }
}

/// web JumpToLatest.svelte: the round buttons over the composer, bottom right: @ over ↓.
struct JumpButtons: View {
    let showLatest: Bool
    let count: Int
    let mentions: Int
    let latest: () -> Void
    let mention: () -> Void

    var body: some View {
        VStack(spacing: 8) {
            if mentions > 0 {
                round(label: NewMessages.mentionLabel(mentions), id: A11y.Room.mentionNext, action: mention) {
                    Text(verbatim: "@").font(.inter(.body).weight(.semibold))
                }
            }
            if showLatest {
                round(label: NewMessages.latestLabel(count), id: A11y.Room.latest, action: latest) {
                    Image(systemName: "arrow.down").font(.inter(.body).weight(.semibold))
                }
                .overlay(alignment: .topTrailing) {
                    if count > 0 {
                        Text(verbatim: NewMessages.badge(count))
                            .font(.inter(size: 11, weight: .semibold).monospacedDigit())
                            .foregroundStyle(.white)
                            .padding(.horizontal, 4)
                            .frame(minWidth: 18, minHeight: 18)
                            .background(Capsule().fill(Theme.unread))
                            .overlay(Capsule().stroke(Theme.background, lineWidth: 2))
                            .offset(x: 6, y: -6)
                            .accessibilityHidden(true)
                    }
                }
            }
        }
        .padding(.trailing, 12).padding(.bottom, 12)
    }

    private func round(label: String, id: String, action: @escaping () -> Void,
                       @ViewBuilder icon: () -> some View) -> some View {
        Button(action: action) {
            icon()
                .foregroundStyle(Theme.foreground)
                .frame(width: 40, height: 40)
                .background(Circle().fill(Theme.card))
                .overlay(Circle().stroke(Theme.border))
                .shadow(color: .black.opacity(0.15), radius: 4, y: 2)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
        .accessibilityIdentifier(id)
        .transition(.scale(scale: 0.9).combined(with: .opacity))
    }
}
