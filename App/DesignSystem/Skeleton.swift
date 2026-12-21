import SwiftUI

/// ds.skeleton: a block in a content's place and shape while it loads, its opacity between 1 and 0.5 in 2 s; still with
/// reduced motion.
struct Skeleton: View {
    var width: CGFloat?
    let height: CGFloat
    /// Nil: a pill (a line of text, a face).
    var radius: CGFloat?
    @State private var faded = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        RoundedRectangle(cornerRadius: radius ?? height / 2).fill(Theme.secondaryHover)
            .frame(width: width, height: height)
            .opacity(faded ? 0.5 : 1)
            .onAppear {
                guard !reduceMotion else { return }
                withAnimation(.timingCurve(0.4, 0, 0.6, 1, duration: 1).repeatForever(autoreverses: true)) { faded = true }
            }
    }
}

/// ds.skeleton for a list loading (web SidebarMenuSkeleton / EntityGridSkeleton): rows in a row's shape, a face and
/// two lines of varied widths, instead of a spinner.
struct ListSkeleton: View {
    var rows = 8
    var face: CGFloat = 44

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            ForEach(0..<rows, id: \.self) { i in
                HStack(spacing: Spacing.lg) {
                    Skeleton(width: face, height: face)
                    VStack(alignment: .leading, spacing: Spacing.md) {
                        Skeleton(width: CGFloat([120, 160, 96, 140][i % 4]), height: 12)
                        Skeleton(width: CGFloat([220, 180, 240, 200][i % 4]), height: 10)
                    }
                }
            }
        }
        .padding(.horizontal, Spacing.xl).padding(.top, Spacing.lg)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .accessibilityElement()
        .accessibilityLabel(Text("Carregando…"))
    }
}
