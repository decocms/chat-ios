import SwiftUI

struct RoomsView: View {
    let rooms: [Room]

    init(rooms: [Room] = Room.samples) {
        self.rooms = rooms
    }

    var body: some View {
        NavigationStack {
            List(rooms) { room in
                RoomRow(room: room)
            }
            .listStyle(.plain)
            .accessibilityIdentifier(A11y.Rooms.list)
            .navigationTitle(A11y.Rooms.title)
        }
    }
}

private struct RoomRow: View {
    let room: Room

    var body: some View {
        HStack(spacing: 12) {
            RoomIconView(icon: room.icon, isRepo: room.isRepo)

            VStack(alignment: .leading, spacing: 2) {
                Text(room.title)
                    .font(.body.weight(.medium))
                if let subtitle = room.subtitle {
                    Text(subtitle)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }
        }
        .padding(.vertical, 4)
        .accessibilityIdentifier(A11y.Rooms.row(room.id))
    }
}

#Preview {
    RoomsView()
}
