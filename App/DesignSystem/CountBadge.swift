import SwiftUI

/// The red number of conversations unread for you (inbox.wait-badges, web StateBadge.svelte); nothing at 0.
/// A thread's row passes its `mention` and your notification `level` (decocms/chat#1401, #1409): the same red badge
/// holds an `@` when someone mentioned you there, else the number; at "mentions" (Só menções) only the `@`.
/// Left out (a room, a folder, the tray): the number. Mono, so the `@` has the size and baseline of the digits.
struct CountBadge: View {
    let count: Int
    var mention = false
    var level: String?

    /// What the slot shows: "@", the number, or nothing (web waits/badge.ts stateBadge).
    nonisolated static func slot(count: Int, mention: Bool, level: String?) -> String? {
        if level != nil, mention { return "@" }
        if level == "mentions" || count <= 0 { return nil }
        return count > 99 ? "99+" : "\(count)"
    }

    var body: some View {
        if let slot = Self.slot(count: count, mention: mention, level: level) {
            Text(verbatim: slot)
                .font(.system(size: 12, weight: .semibold, design: .monospaced)).monospacedDigit()
                .foregroundStyle(.white)
                .padding(.horizontal, 4).frame(minWidth: 18, minHeight: 18)
                .background(Capsule().fill(Theme.destructive))
                .accessibilityLabel(slot == "@" ? Text("menção pra você")
                    : count == 1 ? Text("1 conversa não lida pra você") : Text("\(count) conversas não lidas pra você"))
        }
    }
}

/// An agent without a picture of its own: ✻ on its model's colour (web AgentMark.svelte).
struct AgentTile: View {
    let via: String?
    let size: CGFloat

    var body: some View {
        RoundedRectangle(cornerRadius: size < 40 ? 10 : 14).fill(Theme.agentTile(via))
            .overlay { Text("✻").font(.system(size: size / 2, weight: .bold)).foregroundStyle(Theme.agentGlyph(via)) }
            .frame(width: size, height: size)
            .accessibilityHidden(true)
    }
}
