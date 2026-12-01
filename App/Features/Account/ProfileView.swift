import SwiftUI

/// A person's profile (profile.page / profile.person-card): the holographic
/// card with what they and their Claudes did. `who` is an email (someone you
/// share a room with) or a handle.
struct ProfileView: View {
    let api: ChatAPI
    let who: String
    var name: String?
    var photoVersion: Double?

    @State private var profile: Profile?
    @State private var error: String?

    var body: some View {
        VStack(spacing: 16) {
            card
            if let error {
                Text(error).font(.footnote).foregroundStyle(Theme.mutedForeground)
            }
            Spacer(minLength: 0)
        }
        .padding(20)
        .presentationDetents([.height(250)])
        .presentationDragIndicator(.visible)
        .accessibilityIdentifier(A11y.Account.profile)
        .task { await load() }
    }

    private var card: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 12) {
                Avatar(email: who, name: profile?.name ?? name ?? who, photoVersion: photoVersion, size: 52)
                VStack(alignment: .leading, spacing: 2) {
                    Text(profile?.name ?? name ?? who).font(.title3.weight(.bold))
                    if let handle = profile?.handle { Text("@\(handle)").font(.subheadline).opacity(0.7) }
                }
                Spacer()
                Text("✻").font(.title).foregroundStyle(Theme.brandLime)
            }
            if let profile {
                HStack {
                    stat(Self.compact(profile.totals.tokens), "tokens")
                    stat("\(profile.totals.messages)", "mensagens")
                    stat("\(profile.totals.deploys)", "deploys")
                    stat("\(profile.totals.limits)", "limites")
                }
                Text("No deco.chat desde \(Date(timeIntervalSince1970: profile.since / 1000), format: .dateTime.month(.wide).year())")
                    .font(.caption).opacity(0.7)
            } else if error == nil {
                ProgressView().tint(.white).frame(maxWidth: .infinity)
            }
        }
        .foregroundStyle(.white)
        .padding(20)
        .background {
            // Always dark, in both themes (as the web's ProfileCard).
            RoundedRectangle(cornerRadius: 22)
                .fill(LinearGradient(colors: [Color(hex: 0x0E5A27), Color(hex: 0x151042), Color(hex: 0x052E12)],
                                     startPoint: .topLeading, endPoint: .bottomTrailing))
                .overlay(RoundedRectangle(cornerRadius: 22).stroke(
                    LinearGradient(colors: [Theme.brandLime.opacity(0.7), Color(hex: 0x8A7BFF).opacity(0.6), .clear],
                                   startPoint: .topLeading, endPoint: .bottomTrailing), lineWidth: 1.5))
        }
    }

    private func stat(_ value: String, _ label: LocalizedStringKey) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(value).font(.headline).monospacedDigit()
            Text(label).font(.caption2).opacity(0.7)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    static func compact(_ value: Double) -> String {
        value.formatted(.number.notation(.compactName).precision(.fractionLength(0 ... 1)))
    }

    private func load() async {
        if HomeModel.usesSampleData {
            profile = Profile(handle: String(who.split(separator: "@").first ?? "gui"), name: name ?? "Gui", public: true, self: true,
                              since: 1_760_000_000_000, totals: .init(tokens: 12_400_000, messages: 840, deploys: 31, limits: 4))
            return
        }
        do { profile = try await api.profile(who) } catch { self.error = error.localizedDescription }
    }
}
