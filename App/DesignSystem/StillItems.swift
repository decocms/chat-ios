import SwiftUI

/// The items of a `Menu` that stay put while the view around it redraws. SwiftUI replaces an open menu's items on every
/// redraw, which drops the touch on them, and a room redraws on every event (typing, receipts, a new message). These
/// redraw only with what they read themselves from the model, or when `key` changes: pass what the items capture from
/// outside (`Still` is equal otherwise, so a captured value would go stale).
struct StillItems<Key: Equatable, Items: View>: View {
    let key: Key
    @ViewBuilder let items: () -> Items

    var body: some View { Still(key: key, items: items).equatable() }

    private struct Still: View, Equatable {
        let key: Key
        let items: () -> Items
        static func == (a: Self, b: Self) -> Bool { a.key == b.key }
        var body: some View { items() }
    }
}
