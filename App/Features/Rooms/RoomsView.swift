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
            Image(systemName: room.symbol)
                .font(.system(size: 15, weight: .medium))
                .foregroundStyle(.secondary)
                .frame(width: 36, height: 36)
                .background(.quaternary, in: .rect(cornerRadius: 10))

            VStack(alignment: .leading, spacing: 2) {
                Text(room.name)
                    .font(.body.weight(.medium))
                if let lastMessage = room.lastMessage {
                    Text(lastMessage)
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
