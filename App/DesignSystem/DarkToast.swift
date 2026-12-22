import SwiftUI

/// ds-aviso's snackbar, the same on web, desktop, iOS and Android (web Snackbar.svelte): a line on `Theme.foreground`
/// in the background colour, a 16 icon, at most one button (`Button` sm secondary, a pill: "Tentar de novo" or
/// "Desfazer") and a ✕ (28, its x 16). 40 tall (two lines on a phone grow it), 14 / 6 padding, gap 10, radius 14,
/// shadow-lg, as wide as its content up to 420. The room's snackbar (RoomSnackbar), its notices (NoticePill) and the
/// home's "<Pasta> excluída · Desfazer" (FolderDeletedToast) are this one. The caller places it (centered, 16 above
/// the composer) and gives it its identifier.
struct DarkToast: View {
    let icon: String
    let label: Text
    var labelID: String?
    var button: Text?
    var buttonID: String?
    var action: (() -> Void)?
    var dismissID: String?
    var dismiss: (() -> Void)?

    var body: some View {
        HStack(spacing: 10) {
            DecoIcon(icon, size: 16)
            label.font(.inter(size: 14, weight: .medium)).tracking(-0.07)
                .lineLimit(2).fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier(labelID ?? "")
            if let button, let action {
                Button(action: action) { button }
                    .buttonStyle(.deco(.secondary)).controlSize(.small)
                    .accessibilityIdentifier(buttonID ?? "")
            }
            if let dismiss {
                Button(action: dismiss) {
                    DecoIcon("x", size: 16).frame(width: 28, height: 28).contentShape(Circle())
                }
                .buttonStyle(ToastCloseStyle())
                .accessibilityLabel(Text("Fechar"))
                .accessibilityIdentifier(dismissID ?? "")
            }
        }
        .foregroundStyle(Theme.background)
        .padding(.leading, 14).padding(.trailing, 6).padding(.vertical, 6)
        .frame(minHeight: 40)
        .background(RoundedRectangle(cornerRadius: 14).fill(Theme.foreground))
        // shadow-lg: 0 8 32 at 8 % and 0 4 12 at 6 %, the same in both themes.
        .shadow(color: .black.opacity(0.08), radius: 16, y: 8)
        .shadow(color: .black.opacity(0.06), radius: 6, y: 4)
        .frame(maxWidth: 420)
        .padding(.horizontal, 16)
    }
}

/// The ✕'s pressed state: the background colour at 15 % (ds-aviso "hover no ✕").
private struct ToastCloseStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .background(Circle().fill(Theme.background.opacity(configuration.isPressed ? 0.15 : 0)))
    }
}

/// The room's snackbar (Snack.swift): at the bottom, over the conversation, 16 pt above the composer. One at a time;
/// the model replaces it and times it; ✕ closes it.
struct RoomSnackbar: View {
    let snack: Snack
    let dismiss: () -> Void

    var body: some View {
        DarkToast(icon: Snack.icon(snack.kind), label: Text(verbatim: snack.text),
                  button: snack.retry == nil ? nil : Text(verbatim: Snack.retryLabel),
                  buttonID: A11y.Room.snackRetry, action: snack.retry,
                  dismissID: A11y.Room.snackDismiss, dismiss: dismiss)
            .padding(.bottom, 16)
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier(A11y.Room.snack)
            .onAppear { AccessibilityNotification.Announcement(snack.text).post() }
            .onChange(of: snack.id) { _, _ in AccessibilityNotification.Announcement(snack.text).post() }
    }
}

/// ds-aviso's status chip for the room's connection: a Badge muted, default size (DecoBadge: 22 tall, 8 a side,
/// gap 6, card fill, shadow-edge, text-xs medium in muted-foreground), with the DecoIcon at 12 and, offline,
/// " · Tentar de novo" in the foreground. No ✕: it goes by itself. "Reconectando…" pulses its icon (not with reduced
/// motion). Centered, 8 above the composer.
struct ConnectionChip: View {
    let link: RoomModel.LinkState
    let retry: () -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var dim = false

    var body: some View {
        HStack(spacing: 6) {
            DecoIcon(link == .back ? "check" : "cloud-off", size: 12)
                .opacity(link == .reconnecting && dim ? 0.4 : 1)
            switch link {
            case .reconnecting: Text("Reconectando…")
            case .offline:
                Text("Sem conexão")
                Text(verbatim: "·")
                Button(action: retry) { Text("Tentar de novo").foregroundStyle(Theme.foreground) }
                    .buttonStyle(.plain)
                    // A touch target of 44 tall on a phone (ds-aviso), the chip itself stays 22.
                    .frame(minHeight: 44).contentShape(Rectangle())
                    .accessibilityIdentifier(A11y.Room.linkRetry)
            case .back: Text("Conectado")
            }
        }
        .font(.inter(size: 12, weight: .medium)).tracking(-0.06)
        .foregroundStyle(Theme.mutedForeground)
        .lineLimit(1)
        .padding(.horizontal, 8)
        .frame(height: 22)
        .background(Capsule().fill(Theme.card))
        .decoShadow(.edge, in: Capsule())
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier(A11y.Room.link)
        .onAppear { AccessibilityNotification.Announcement(Self.spoken(link)).post() }
        .onChange(of: link) { _, now in AccessibilityNotification.Announcement(Self.spoken(now)).post() }
        .task(id: link) {
            dim = false
            guard link == .reconnecting, !reduceMotion else { return }
            while !Task.isCancelled {
                withAnimation(.easeInOut(duration: 0.8)) { dim.toggle() }
                try? await Task.sleep(nanoseconds: 800_000_000)
            }
        }
    }

    private static func spoken(_ link: RoomModel.LinkState) -> String {
        switch link {
        case .reconnecting: String(localized: "Reconectando…")
        case .offline: String(localized: "Sem conexão")
        case .back: String(localized: "Conectado")
        }
    }
}
