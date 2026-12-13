import SwiftUI

/// The red number of conversations unread for you (inbox.wait-badges, web StateBadge.svelte); nothing at 0.
struct CountBadge: View {
    let count: Int

    var body: some View {
        if count > 0 {
            Text(verbatim: count > 99 ? "99+" : "\(count)")
                .font(.system(size: 12, weight: .medium)).monospacedDigit()
                .foregroundStyle(.white)
                .padding(.horizontal, 4).frame(minWidth: 18, minHeight: 18)
                .background(Capsule().fill(Theme.destructive))
                .accessibilityLabel(count == 1 ? Text("1 conversa não lida pra você") : Text("\(count) conversas não lidas pra você"))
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
