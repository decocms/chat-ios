import SwiftUI

/// The app's dark toast: a line on `Theme.foreground` with one optional button, at the foot of the screen. First the
/// home's "<Pasta> excluída · Desfazer" (FolderDeletedToast); the room's snackbar (RoomSnackbar, the warnings
/// standard) is the same toast. The caller places it and gives it its identifier.
struct DarkToast: View {
    let icon: String
    let label: Text
    var button: Text?
    var buttonID: String?
    var action: (() -> Void)?

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: icon).foregroundStyle(Theme.background.opacity(0.8))
                .accessibilityHidden(true)
            label.lineLimit(1).foregroundStyle(Theme.background)
            Spacer(minLength: 8)
            if let button, let action {
                Button(action: action) { button }
                    .font(.inter(.body).weight(.semibold)).foregroundStyle(Theme.background)
                    .accessibilityIdentifier(buttonID ?? "")
            }
        }
        .font(.inter(.subheadline))
        .padding(.horizontal, 16).frame(height: 48)
        .background(RoundedRectangle(cornerRadius: 14).fill(Theme.foreground))
    }
}

/// The room's snackbar (Snack.swift): at the bottom, over the conversation, 16 pt above the composer. One at a time;
/// the model replaces it and times it.
struct RoomSnackbar: View {
    let snack: Snack

    var body: some View {
        DarkToast(icon: Snack.icon(snack.kind), label: Text(verbatim: snack.text),
                  button: snack.retry == nil ? nil : Text(verbatim: Snack.retryLabel),
                  buttonID: A11y.Room.snackRetry, action: snack.retry)
            .padding(.horizontal, 12).padding(.bottom, 16)
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier(A11y.Room.snack)
            .onAppear { AccessibilityNotification.Announcement(snack.text).post() }
            .onChange(of: snack.id) { _, _ in AccessibilityNotification.Announcement(snack.text).post() }
    }
}
