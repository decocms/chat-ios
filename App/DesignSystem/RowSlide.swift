import SwiftUI

/// inbox.send-to-top (web lib/components/flipList.ts): when a list's order changes (a conversation with a new message
/// goes to the top), the rows slide to their new places, 220 ms with the web's ease-out. With Reduce Motion they take
/// their places at once. A new `scope` (another filter, tab, folder, search or room) does not slide, and neither does a
/// page added at the end.
struct RowSlide: ViewModifier {
    let order: [String]
    let scope: String
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// web `FLIP_MS` and `cubic-bezier(0.23, 1, 0.32, 1)`.
    static let slide = Animation.timingCurve(0.23, 1, 0.32, 1, duration: 0.22)

    func body(content: Content) -> some View {
        content.animation(reduceMotion ? nil : Self.slide, value: Order(ids: order, scope: scope))
    }

    /// "Changed" (so animated) only for a new order of the same list: `.animation(_:value:)` plays when the value
    /// differs from the last one, so another scope or rows only added at (or dropped from) the end compare equal.
    /// Symmetric, whichever side SwiftUI puts the old value on.
    private struct Order: Equatable {
        let ids: [String]
        let scope: String
        static func == (a: Self, b: Self) -> Bool {
            a.scope != b.scope || a.ids.starts(with: b.ids) || b.ids.starts(with: a.ids)
        }
    }
}

extension View {
    func rowSlide(_ order: [String], scope: String = "") -> some View { modifier(RowSlide(order: order, scope: scope)) }
}
