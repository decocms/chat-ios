import SwiftUI

/// Renders whichever of Studio's two icon forms a room carries.
struct StudioIconView: View {
    let icon: StudioIcon?
    let isRepo: Bool

    private static let side: CGFloat = 38

    var body: some View {
        ZStack {
            switch icon {
            case let .remote(url):
                AsyncImage(url: url) { image in
                    image.resizable().aspectRatio(contentMode: .fill)
                } placeholder: {
                    symbol(named: nil)
                }
            case let .token(name, _):
                symbol(named: name)
            case nil:
                symbol(named: nil)
            }
        }
        .frame(width: Self.side, height: Self.side)
        .background(tint.opacity(0.14), in: .rect(cornerRadius: 10))
        .clipShape(.rect(cornerRadius: 10))
    }

    private func symbol(named name: String?) -> some View {
        Image(systemName: name.flatMap(Self.symbols) ?? (isRepo ? Self.repoSymbol : Self.agentSymbol))
            .font(.system(size: 16, weight: .medium))
            .foregroundStyle(tint)
    }

    private var tint: Color {
        guard case let .token(_, color) = icon, let color else { return .secondary }
        return Self.colors[color] ?? .secondary
    }

    // MARK: - Studio's vocabulary

    private static let repoSymbol = "chevron.left.forwardslash.chevron.right"
    private static let agentSymbol = "sparkles"

    /// Studio names icons from its web icon set, so they need translating to SF
    /// Symbols. Only the names actually in use are mapped; anything else falls
    /// back by room kind, which is why an unmapped icon is not a bug.
    private static func symbols(_ name: String) -> String? {
        [
            "Globe01": "globe",
            "Flag01": "flag.fill",
            "Zap": "bolt.fill",
            "Trophy01": "trophy.fill",
            "BarChart10": "chart.bar.fill",
            "Briefcase01": "briefcase.fill",
            "CheckDone02": "checkmark.circle.fill",
        ][name]
    }

    private static let colors: [String: Color] = [
        "sky": .cyan,
        "indigo": .indigo,
        "blue": .blue,
        "pink": .pink,
        "rose": .pink,
        "lime": .green,
        "amber": .orange,
    ]
}
