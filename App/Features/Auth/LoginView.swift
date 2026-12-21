import SwiftUI

/// The web's LoginPage: the mark, one line, "Entrar com a deco".
struct LoginView: View {
    let auth: AuthModel

    var body: some View {
        VStack(spacing: 0) {
            Spacer()
            VStack(spacing: 14) {
                Image("Mark")
                    .resizable().scaledToFit()
                    .frame(width: 72, height: 72)
                    .clipShape(RoundedRectangle(cornerRadius: 16))
                Text("deco.chat")
                    .font(.inter(size: 32, weight: .bold))
                    .foregroundStyle(Theme.foreground)
                Text("Salas pra você, seu time e seus agents.")
                    .font(.inter(.subheadline))
                    .foregroundStyle(Theme.mutedForeground)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 40)
            }
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier(A11y.Auth.title)

            Spacer()

            VStack(spacing: 14) {
                if case let .failed(message) = auth.state {
                    VStack(spacing: 4) {
                        Text("Não deu pra entrar.").font(.inter(.footnote).weight(.semibold))
                        Text(message).font(.inter(.footnote))
                    }
                    .foregroundStyle(Theme.destructive)
                    .multilineTextAlignment(.center)
                    .accessibilityElement(children: .combine)
                    .accessibilityIdentifier(A11y.Auth.error)
                } else if auth.sessionEnded, auth.state == .signedOut {
                    // session.expiry (decocms/chat#1495): signed out because the session ended, not by hand.
                    Text("Sua sessão terminou. Entre de novo.")
                        .font(.inter(.footnote).weight(.semibold))
                        .foregroundStyle(Theme.foreground)
                        .multilineTextAlignment(.center)
                        .accessibilityIdentifier(A11y.Auth.sessionEnded)
                }
                Button {
                    Task { await auth.signIn() }
                } label: {
                    HStack(spacing: 8) {
                        if auth.state == .signingIn { Spinner().foregroundStyle(Theme.primaryForeground) }
                        Text(auth.state == .signingIn ? LocalizedStringKey("Entrando…")
                             : auth.pageFailed ? LocalizedStringKey("Tentar novamente") : LocalizedStringKey("Entrar com a deco"))
                    }
                    .font(.inter(.body).weight(.semibold))
                    .frame(maxWidth: .infinity, minHeight: 50)
                    .background(RoundedRectangle(cornerRadius: 12).fill(Theme.primary))
                    .foregroundStyle(Theme.primaryForeground)
                }
                .disabled(auth.state == .signingIn)
                .accessibilityIdentifier(A11y.Auth.signIn)
                Text("Usa sua conta deco (Studio).")
                    .font(.inter(.caption)).foregroundStyle(Theme.mutedForeground)
            }
            .padding(.horizontal, 24)
            .padding(.bottom, 40)
        }
        .background(Theme.background)
    }
}
