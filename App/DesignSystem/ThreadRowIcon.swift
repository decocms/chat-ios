import SwiftUI

/// A room's thread in a list (web ThreadRow.svelte `data-row-icon="thread"`): the room (a rounded square) top left and,
/// over it, the person who opened the thread, ringed in the row's fill. Nothing for VoiceOver: the row says its thread.
struct ThreadRowIcon: View {
    struct Opener: Equatable {
        let email: String
        let name: String
        var photoVersion: Double? = nil
    }

    let room: Book
    /// Nil: nobody known (web Avatar.svelte `nobody`).
    let opener: Opener?
    var size: CGFloat = 48
    /// The row's fill.
    var ring: Color = Theme.background

    private var half: CGFloat { ThreadIcon.half(size) }
    /// The room's colour stays out, as on the web: only its icon, or the marble its title draws.
    private var tile: Book {
        var book = room
        book.tint = nil
        return book
    }

    var body: some View {
        ZStack(alignment: .topLeading) {
            RoomIcon(book: tile, size: half)
            Group {
                if let opener {
                    Avatar(email: opener.email, name: opener.name, photoVersion: opener.photoVersion, size: half)
                } else {
                    Circle().fill(Theme.muted)
                        .overlay { DecoIcon("user-01", size: half * 0.6).foregroundStyle(Theme.mutedForeground) }
                        .frame(width: half, height: half)
                }
            }
            .background(Circle().fill(ring).padding(-ThreadIcon.ring))
            .offset(x: size - half, y: size - half)
        }
        .frame(width: size, height: size, alignment: .topLeading)
        // One picture: a done thread fades it as a whole, the room does not show through the ring.
        .compositingGroup()
        .accessibilityHidden(true)
    }
}
