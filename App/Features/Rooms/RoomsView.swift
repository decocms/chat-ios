import SwiftUI

/// The rooms of one repo — one per branch, `main` first.
struct RoomsView: View {
    let repo: Repo
    let rooms: [Room]

    init(repo: Repo, rooms: [Room]? = nil) {
        self.repo = repo
        self.rooms = (rooms ?? Room.samples(repoID: repo.id)).inRoomOrder()
    }

    var body: some View {
        List(rooms) { room in
            RoomRow(room: room)
        }
        .listStyle(.plain)
        .accessibilityIdentifier(A11y.Rooms.list)
        .navigationTitle(repo.title)
        .navigationBarTitleDisplayMode(.inline)
    }
}

private struct RoomRow: View {
    let room: Room

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: room.isDefault ? "house.fill" : "arrow.triangle.branch")
                .font(.system(size: 15, weight: .medium))
                .foregroundStyle(room.isDefault ? Color.accentColor : .secondary)
                .frame(width: 38, height: 38)
                .background(.quaternary.opacity(0.5), in: .rect(cornerRadius: 10))

            VStack(alignment: .leading, spacing: 2) {
                Text(room.branch)
                    .font(.body.weight(.medium))
                    .lineLimit(1)
                if let summary = room.summary {
                    Text(summary)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }

            Spacer(minLength: 8)

            if room.needsAttention {
                Circle()
                    .fill(Color.accentColor)
                    .frame(width: 9, height: 9)
                    .accessibilityIdentifier(A11y.Rooms.attention(room.id))
            } else if room.openTasks > 0 {
                Text("\(room.openTasks)")
                    .font(.caption.weight(.semibold).monospacedDigit())
                    .foregroundStyle(.secondary)
            }
        }
        .padding(.vertical, 4)
        .accessibilityIdentifier(A11y.Rooms.row(room.id))
    }
}

#Preview {
    NavigationStack {
        RoomsView(repo: Repo.samples[0])
    }
}
