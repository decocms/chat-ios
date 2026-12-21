import SwiftUI

/// The red number of conversations unread for you (inbox.wait-badges, web StateBadge.svelte); nothing at 0.
/// A thread's row passes its `mention` and your notification `level` (decocms/chat#1401, #1409): the same red badge
/// holds an `@` when someone mentioned you there, else the number, at every level (StateBadge, decocms/chat#1545).
/// Left out (a room, a folder, the tray): the number. Mono, so the `@` has the size and baseline of the digits.
struct CountBadge: View {
    let count: Int
    var mention = false
    var level: String?

    var body: some View {
        if let slot = StateBadge.slot(count: count, mention: mention, level: level) {
            Text(verbatim: slot)
                .font(.inter(size: 12, weight: .semibold, design: .monospaced)).monospacedDigit()
                .foregroundStyle(.white)
                .padding(.horizontal, 4).frame(minWidth: 18, minHeight: 18)
                .background(Capsule().fill(Theme.destructive))
                .accessibilityLabel(slot == "@" ? Text("menção pra você")
                    : count == 1 ? Text("1 conversa não lida pra você") : Text("\(count) conversas não lidas pra você"))
        }
    }
}

/// An agent without a picture of its own: its kind's glyph (✻ Claude, ◎ Codex, ✦ Gemini…) on its colour (web Avatar.svelte
/// agent fallback, agent.ts AGENT_MARKS and AGENT_TILES).
struct AgentTile: View {
    let via: String?
    let size: CGFloat

    var body: some View {
        RoundedRectangle(cornerRadius: size < 40 ? 10 : 14).fill(Theme.agentTile(via))
            .overlay { Text(verbatim: Theme.agentMark(via)).font(.inter(size: size / 2, weight: .bold)).foregroundStyle(Theme.agentGlyph(via)) }
            .frame(width: size, height: size)
            .accessibilityHidden(true)
    }
}
