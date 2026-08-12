import SwiftUI

/// The board. One section per kanban column, each room a row you can open.
///
/// Columns are sections rather than horizontal lanes: a phone has one column of
/// space, and swiping sideways to find work hides most of it.
struct RoomsView: View {
    @State private var model: BoardModel

    init(accessToken: String) {
        _model = State(initialValue: BoardModel(accessToken: accessToken))
    }

    var body: some View {
        NavigationStack {
            content
                .navigationTitle(A11y.Rooms.title)
                .navigationDestination(for: Room.self) { RoomView(room: $0) }
                .toolbar { orgPicker }
        }
        .task { await model.load() }
    }

    @MainActor @ViewBuilder private var content: some View {
        switch model.state {
        case .loading:
            ProgressView().accessibilityIdentifier(A11y.Rooms.loading)
        case let .failed(message):
            StatusMessage(symbol: "exclamationmark.triangle", title: "Couldn't load the board",
                          detail: message, retry: { Task { await model.load() } })
                .accessibilityIdentifier(A11y.Rooms.error)
        case .empty:
            StatusMessage(symbol: "tray", title: "No rooms yet",
                          detail: "Tasks you or your agents create will show up here.")
                .accessibilityIdentifier(A11y.Rooms.empty)
        case let .ready(rooms):
            board(rooms)
        }
    }

    /// `@MainActor` explicitly: a `ToolbarContent` computed property does not
    /// inherit the view body's isolation, so reading the model here would
    /// otherwise be a cross-actor access.
    @MainActor @ToolbarContentBuilder private var orgPicker: some ToolbarContent {
        ToolbarItem(placement: .topBarTrailing) {
            if model.organizations.count > 1 {
                Menu {
                    ForEach(model.organizations) { org in
                        Button {
                            Task { await model.select(org) }
                        } label: {
                            if org.id == model.organization?.id {
                                Label(org.name, systemImage: "checkmark")
                            } else {
                                Text(org.name)
                            }
                        }
                    }
                } label: {
                    Text(model.organization?.name ?? "Org")
                        .font(.subheadline)
                }
                .accessibilityIdentifier(A11y.Rooms.orgPicker)
            }
        }
    }

    private func board(_ rooms: [Room]) -> some View {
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
        .refreshable { await model.load() }
    }
}

/// Loading, empty and error all read as one deliberate screen rather than a
/// blank page — the empty state especially, which is otherwise where an app
/// looks broken.
private struct StatusMessage: View {
    let symbol: String
    let title: String
    let detail: String
    var retry: (() -> Void)?

    var body: some View {
        VStack(spacing: 10) {
            Image(systemName: symbol)
                .font(.system(size: 32))
                .foregroundStyle(.tertiary)
            Text(title).font(.headline)
            Text(detail)
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
            if let retry {
                Button("Try again", action: retry)
                    .buttonStyle(.bordered)
                    .padding(.top, 4)
            }
        }
        .padding(32)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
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

            if let slug = room.repository?.slug {
                Text(slug)
                    .font(.caption)
                    .foregroundStyle(.tertiary)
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
    RoomsView(accessToken: "preview")
}
