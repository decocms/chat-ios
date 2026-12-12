import SwiftUI

/// The red number of conversations unread for you (inbox.wait-badges, web StateBadge.svelte); nothing at 0.
struct CountBadge: View {
    let count: Int

    var body: some View {
        if count > 0 {
            Text(verbatim: count > 99 ? "99+" : "\(count)")
                .font(.caption2.weight(.bold)).monospacedDigit()
                .foregroundStyle(.white)
                .padding(.horizontal, 5).frame(minWidth: 20, minHeight: 20)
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
            .overlay { Text("✻").font(.system(size: size / 2, weight: .bold)).foregroundStyle(.white) }
            .frame(width: size, height: size)
            .accessibilityHidden(true)
    }
}
