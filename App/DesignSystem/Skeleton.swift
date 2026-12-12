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
