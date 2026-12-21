import SwiftUI

/// chat.message-fold (web chat/MessageFold.svelte): a message taller than 420 pt (text or media) shows cut, with a
/// fade at its foot and a line with ⌄ under it. A tap on the line, or on the cut body, opens it whole in 320 ms (none
/// with Reduce Motion); ⌃ folds it back. The line says "Expandir
/// mensagem" / "Recolher mensagem" to VoiceOver.
struct MessageFold<Content: View>: View {
    let enabled: Bool
    @ViewBuilder let content: Content
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var height: CGFloat = 0
    @State private var expanded = false

    /// web h-107 (428 px with the 8 px of the focus ring's room): the body's cap.
    static var limit: CGFloat { 420 }
    /// web FOLD_MS.
    static var duration: Double { 0.32 }
    /// web mask: the last 3.5rem fade out.
    static var fade: CGFloat { 56 }

    private var long: Bool { enabled && height > Self.limit + 1 }
    private var capped: Bool { long && !expanded }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            content
                .fixedSize(horizontal: false, vertical: true)
                .background(GeometryReader { proxy in
                    Color.clear.preference(key: FoldHeight.self, value: proxy.size.height)
                })
                .onPreferenceChange(FoldHeight.self) { height = $0 }
                .frame(maxHeight: capped ? Self.limit : nil, alignment: .top)
                .clipped()
                .mask {
                    if capped {
                        LinearGradient(stops: [.init(color: .black, location: 0),
                                               .init(color: .black, location: (Self.limit - Self.fade) / Self.limit),
                                               .init(color: .clear, location: 1)],
                                       startPoint: .top, endPoint: .bottom)
                    } else {
                        Rectangle()
                    }
                }
                // Only while cut: a tap on the body opens it. Open, the body's links and buttons keep every tap.
                .gesture(capped ? TapGesture().onEnded { toggle() } : nil)
            if long {
                Button(action: toggle) {
                    HStack(spacing: 8) {
                        Rectangle().fill(Theme.border).frame(height: 1)
                        Image(systemName: "chevron.down").font(.system(size: 12, weight: .semibold))
                            .rotationEffect(.degrees(expanded ? 180 : 0))
                        Rectangle().fill(Theme.border).frame(height: 1)
                    }
                    .foregroundStyle(Theme.mutedForeground)
                    .frame(minHeight: 40)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(expanded ? Text("Recolher mensagem") : Text("Expandir mensagem"))
                .accessibilityIdentifier(A11y.Room.messageFold)
            }
        }
        .onChange(of: enabled) { _, on in if !on { expanded = false } }
    }

    private func toggle() {
        withAnimation(reduceMotion ? nil : .timingCurve(0.22, 0.78, 0.23, 1, duration: Self.duration)) { expanded.toggle() }
    }
}

private struct FoldHeight: PreferenceKey {
    static let defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) { value = max(value, nextValue()) }
}
