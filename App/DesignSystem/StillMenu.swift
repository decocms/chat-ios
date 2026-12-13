import SwiftUI

/// A `Menu` that stays put while the view around it redraws. SwiftUI replaces an open menu's items when the menu is
/// rebuilt, which drops the touch on them, and a room redraws on every event (typing, receipts, a new message).
///
/// It redraws only when `key` changes: pass everything the items and the label show or capture. Read it from the model
/// before, not inside the closures: a model read in there redraws the menu whenever the model changes.
struct StillMenu<Items: View, MenuLabel: View>: View {
    let key: [AnyHashable?]
    @ViewBuilder let items: () -> Items
    @ViewBuilder let label: () -> MenuLabel

    var body: some View { Still(key: key, items: items, label: label).equatable() }

    private struct Still: View, Equatable {
        let key: [AnyHashable?]
        let items: () -> Items
        let label: () -> MenuLabel
        static func == (a: Self, b: Self) -> Bool { a.key == b.key }
        var body: some View { Menu(content: items, label: label) }
    }
}
