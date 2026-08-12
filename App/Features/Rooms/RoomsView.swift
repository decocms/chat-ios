import SwiftUI

/// The board. One section per kanban column, each room a row you can open.
///
/// Columns are sections rather than horizontal lanes: a phone has one column of
/// space, and swiping sideways to find work hides most of it.
struct RoomsView: View {
    let rooms: [Room]

    init(rooms: [Room] = Room.samples) {
        self.rooms = rooms
    }

    var body: some View {
        NavigationStack {
            List {
                ForEach(rooms.byColumn(), id: \.status) { column in
                    if !column.rooms.isEmpty {
                        Section {
                            ForEach(column.rooms) { room in
                                NavigationLink(value: room) {
                                    RoomRow(room: room)
                                }
                                .accessibilityIdentifier(A11y.Rooms.row(room.id))
                            }
                        } header: {
                            ColumnHeader(status: column.status, count: column.rooms.count)
                        }
                    }
                }
            }
            .listStyle(.plain)
            .accessibilityIdentifier(A11y.Rooms.list)
            .navigationTitle(A11y.Rooms.title)
            .navigationDestination(for: Room.self) { RoomView(room: $0) }
        }
    }
}

private struct ColumnHeader: View {
    let status: Room.Status
    let count: Int

    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: status.symbol)
                .font(.caption2)
            Text(status.label.uppercased())
                .font(.caption.weight(.semibold))
            Text("\(count)")
                .font(.caption.monospacedDigit())
                .foregroundStyle(.tertiary)
        }
        .accessibilityIdentifier(A11y.Rooms.column(status.rawValue))
    }
}

private struct RoomRow: View {
    let room: Room

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .top, spacing: 8) {
                Text(room.title)
                    .font(.body.weight(.medium))
                    .lineLimit(2)
                Spacer(minLength: 4)
                if room.isAgentAssigned {
                    Image(systemName: "sparkles")
                        .font(.caption)
                        .foregroundStyle(.purple)
                        .accessibilityIdentifier(A11y.Rooms.agent(room.id))
                }
            }

            if let lastMessage = room.lastMessage {
                Text(lastMessage)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
            }

            HStack(spacing: 6) {
                if room.isBlocked {
                    Badge(text: "Needs input", tint: .orange)
                        .accessibilityIdentifier(A11y.Rooms.blocked(room.id))
                }
                if room.priority.isWorthShowing {
                    Badge(text: room.priority.label, tint: room.priority.tint)
                }
                if room.hasPreview {
                    Badge(text: "Preview", tint: .blue)
                }
            }
        }
        .padding(.vertical, 4)
    }
}

struct Badge: View {
    let text: String
    let tint: Color

    var body: some View {
        Text(text)
            .font(.caption2.weight(.semibold))
            .padding(.horizontal, 7)
            .padding(.vertical, 3)
            .background(tint.opacity(0.15), in: .capsule)
            .foregroundStyle(tint)
    }
}

extension Room.Priority {
    var tint: Color {
        switch self {
        case .urgent: .red
        case .high: .orange
        case .medium: .secondary
        case .low, .none: .secondary
        }
    }
}

#Preview {
    RoomsView()
}
