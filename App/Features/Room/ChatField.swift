import SwiftUI

/// The room composer's field (web composer/ChatField.svelte): WhatsApp's row, a "+" on the left (the caller's), a
/// round field holding the text and the emoji, the mic on the right; send takes the mic's place once there's something
/// to send. RoomComposer draws it, in the room and in "Nova thread" (NewThreadLauncherSheet, decocms/chat#1572).
struct ChatField<Plus: View>: View {
    @Binding var text: String
    let placeholder: String
    var focused: FocusState<Bool>.Binding
    let dictation: Dictation
    let canSend: Bool
    /// Editing a message: the send is a check ("Salvar edição") and the mic is not offered.
    var editing = false
    let onEmoji: () -> Void
    let onSend: () -> Void
    @ViewBuilder let plus: () -> Plus

    var body: some View {
        HStack(alignment: .bottom, spacing: 6) {
            plus()
            HStack(alignment: .bottom, spacing: 0) {
                TextField(placeholder, text: $text, axis: .vertical)
                    .font(.inter(size: 17))
                    .lineLimit(1 ... 6)
                    .padding(.horizontal, 6).padding(.vertical, 5)
                    .frame(minHeight: 32)
                    .focused(focused)
                    .accessibilityIdentifier(A11y.Room.composer)
                Button(action: onEmoji) {
                    DecoIcon("face-smile", size: 20).font(.inter(size: 17))
                }
                .buttonStyle(.decoIcon)
                .foregroundStyle(Theme.mutedForeground)
                .accessibilityLabel("Emoji")
                .accessibilityIdentifier(A11y.Room.emoji)
            }
            .padding(.leading, 8).padding(.trailing, 2).padding(.vertical, 2)
            .background(RoundedRectangle(cornerRadius: 18).fill(Theme.muted))
            .overlay {
                if focused.wrappedValue { RoundedRectangle(cornerRadius: 18).strokeBorder(Theme.input, lineWidth: 1) }
            }
            if dictation.listening || (!canSend && !editing) {
                Button { Task { await dictation.toggle(into: $text) } } label: {
                    Image(systemName: dictation.listening ? "stop.fill" : "mic").font(.inter(size: 19, weight: .regular))
                        .frame(width: 36, height: 36)
                        .background(Circle().fill(dictation.listening ? Theme.destructive : .clear))
                        .foregroundStyle(dictation.listening ? .white : Theme.foreground)
                }
                .accessibilityLabel(dictation.listening ? Text("Parar ditado") : Text("Ditar"))
                .accessibilityIdentifier(A11y.Room.dictate)
                .transition(.scale(scale: 0.75).combined(with: .opacity))
            } else {
                Button(action: onSend) {
                    Image(systemName: editing ? "checkmark" : "arrow.up")
                        .font(.inter(size: 16, weight: .bold))
                        .frame(width: 36, height: 36)
                        .background(Circle().fill(canSend ? Theme.unread : Theme.muted))
                        .foregroundStyle(canSend ? Theme.background : Theme.mutedForeground)
                }
                .disabled(!canSend)
                .accessibilityLabel(editing ? "Salvar edição" : "Enviar")
                .accessibilityIdentifier(A11y.Room.send)
                .transition(.scale(scale: 0.75).combined(with: .opacity))
            }
        }
        .animation(.easeOut(duration: 0.15), value: canSend)
    }
}
