import SwiftUI

struct LoginView: View {
    let auth: AuthModel

    var body: some View {
        VStack(spacing: 0) {
            Spacer()

            VStack(spacing: 12) {
                Image(systemName: "square.stack.3d.up.fill")
                    .font(.system(size: 44, weight: .medium))
                    .foregroundStyle(.primary)
                Text("deco")
                    .font(.system(size: 34, weight: .bold))
                Text("Rooms for your repos, your team, and your agents.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 40)
            }
            .accessibilityIdentifier(A11y.Auth.title)

            Spacer()

            VStack(spacing: 16) {
                if case let .failed(message) = auth.state {
                    Text(message)
                        .font(.footnote)
                        .foregroundStyle(.red)
                        .multilineTextAlignment(.center)
                        .accessibilityIdentifier(A11y.Auth.error)
                }

                Button {
                    Task { await auth.signIn() }
                } label: {
                    HStack(spacing: 8) {
                        if auth.state == .signingIn {
                            ProgressView().tint(.white)
                        }
                        Text(auth.state == .signingIn ? "Signing in…" : "Continue with Studio")
                    }
                    .font(.body.weight(.semibold))
                    .frame(maxWidth: .infinity, minHeight: 50)
                }
                .buttonStyle(.borderedProminent)
                .disabled(auth.state == .signingIn)
                .accessibilityIdentifier(A11y.Auth.signIn)

                Text("Uses your existing deco Studio account.")
                    .font(.caption)
                    .foregroundStyle(.tertiary)
            }
            .padding(.horizontal, 24)
            .padding(.bottom, 40)
        }
    }
}

#Preview {
    LoginView(auth: AuthModel())
}
