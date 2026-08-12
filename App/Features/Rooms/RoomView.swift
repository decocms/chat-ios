import SwiftUI

/// A room: the task, the runs working on it, and the conversation.
///
/// Hierarchy follows Studio's task dialog — title and state, the description, the
/// agent runs, then the timeline — with the composer pinned so talking is always
/// one tap away.
struct RoomView: View {
    let room: Room
    let messages: [RoomMessage]

    @State private var draft = ""

    init(room: Room, messages: [RoomMessage] = RoomMessage.sampleTimeline) {
        self.room = room
        self.messages = messages
    }

    var body: some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    header
                    if let description = room.description, !description.isEmpty {
                        Text(description)
                            .font(.callout)
                            .foregroundStyle(.secondary)
                    }
                    if !room.threads.isEmpty {
                        runs
                    }
                    timeline
                }
                .padding(16)
            }
            .accessibilityIdentifier(A11y.Room.timeline)

            composer
        }
        .navigationTitle("")
        .navigationBarTitleDisplayMode(.inline)
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(room.title)
                .font(.title3.weight(.semibold))
                .accessibilityIdentifier(A11y.Room.title)

            HStack(spacing: 6) {
                Badge(text: room.status.label, tint: .accentColor)
                if room.priority.isWorthShowing {
                    Badge(text: room.priority.label, tint: room.priority.tint)
                }
                if room.isAgentAssigned {
                    Badge(text: "Super Agent", tint: .purple)
                }
            }
        }
    }

    private var runs: some View {
        VStack(alignment: .leading, spacing: 8) {
            SectionLabel("Runs")
            ForEach(room.threads, id: \.threadId) { thread in
                HStack(spacing: 10) {
                    Image(systemName: "sparkles")
                        .font(.caption)
                        .foregroundStyle(.purple)
                    VStack(alignment: .leading, spacing: 2) {
                        if let status = thread.status {
                            Text(status.label)
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(status == .failed ? .red : .secondary)
                        }
                        if let last = thread.lastMessage {
                            Text(last).font(.footnote).lineLimit(2)
                        }
                    }
                    Spacer(minLength: 4)
                    if thread.hasPreview {
                        Image(systemName: "safari")
                            .foregroundStyle(.blue)
                    }
                }
                .padding(10)
                .background(.quaternary.opacity(0.4), in: .rect(cornerRadius: 10))
            }
        }
    }

    private var timeline: some View {
        VStack(alignment: .leading, spacing: 14) {
            SectionLabel("Timeline")
            ForEach(messages) { message in
                switch message {
                case let .comment(comment): CommentRow(comment: comment)
                case let .event(activity): ActivityRow(activity: activity)
                }
            }
        }
    }

    private var composer: some View {
        HStack(spacing: 8) {
            TextField("Message this room…", text: $draft, axis: .vertical)
                .lineLimit(1 ... 4)
                .textFieldStyle(.plain)
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
                .background(.quaternary.opacity(0.4), in: .rect(cornerRadius: 18))
                .accessibilityIdentifier(A11y.Room.composer)

            Button {
                // Sending arrives with the API client.
            } label: {
                Image(systemName: "arrow.up.circle.fill")
                    .font(.system(size: 28))
            }
            .disabled(draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            .accessibilityIdentifier(A11y.Room.send)
        }
        .padding(12)
        .background(.bar)
    }
}

private struct SectionLabel: View {
    let text: String
    init(_ text: String) { self.text = text }

    var body: some View {
        Text(text.uppercased())
            .font(.caption2.weight(.semibold))
            .foregroundStyle(.tertiary)
    }
}

private struct CommentRow: View {
    let comment: RoomMessage.Comment

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: comment.isFromAgent ? "sparkles" : "person.crop.circle.fill")
                .font(.system(size: 15))
                .foregroundStyle(comment.isFromAgent ? .purple : .secondary)
                .frame(width: 24)

            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 6) {
                    Text(comment.isFromAgent ? "Super Agent" : "Teammate")
                        .font(.footnote.weight(.semibold))
                    if let date = comment.createdAt {
                        Text(date, style: .relative)
                            .font(.caption2)
                            .foregroundStyle(.tertiary)
                    }
                    if comment.resolved {
                        Image(systemName: "checkmark.circle.fill")
                            .font(.caption2)
                            .foregroundStyle(.green)
                    }
                }
                // Markdown by convention on the server; plain text is still valid.
                Text(LocalizedStringKey(comment.body))
                    .font(.callout)
            }
        }
        .padding(.leading, comment.isReply ? 28 : 0)
        .accessibilityIdentifier(A11y.Room.comment(comment.id))
    }
}

private struct ActivityRow: View {
    let activity: RoomMessage.Activity

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                Image(systemName: activity.symbol)
                    .font(.caption)
                    .foregroundStyle(activity.isFailure ? .orange : .secondary)
                    .frame(width: 24)
                Text(activity.summary)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                if let date = activity.occurredAt {
                    Text(date, style: .relative)
                        .font(.caption2)
                        .foregroundStyle(.tertiary)
                }
            }
            // A reviewer's notes are prose, so they read as a message, not a label.
            if let notes = activity.notes, !notes.isEmpty {
                Text(notes)
                    .font(.callout)
                    .padding(10)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(.quaternary.opacity(0.4), in: .rect(cornerRadius: 10))
                    .padding(.leading, 32)
            }
        }
        .accessibilityIdentifier(A11y.Room.activity(activity.id))
    }
}

#Preview {
    NavigationStack {
        RoomView(room: Room.sample)
    }
}
