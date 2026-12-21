import Charts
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
        ScrollView {
            VStack(spacing: 16) {
                card
                if let error {
                    Text(error).font(.inter(.footnote)).foregroundStyle(Theme.mutedForeground)
                }
                if let days = profile?.days, !days.isEmpty { usage(days) }
                if let profile, profile.`self` || profile.limits != nil { limits(profile) }
            }
            .padding(20)
        }
        .presentationDetents([.height(250), .large])
        .presentationDragIndicator(.visible)
        .accessibilityIdentifier(A11y.Account.profile)
        .task { if who != OfficialChat.author { await load() } }
    }

    private var card: some View {
        VStack(alignment: .leading, spacing: 14) {
            if who == OfficialChat.author {
                HStack(spacing: 12) {
                    OfficialChatFace(size: 52)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(OfficialChat.name).font(.inter(.title3).weight(.bold))
                        Text("Perfil oficial do deco.chat").font(.inter(.subheadline)).opacity(0.7)
                    }
                    Spacer()
                }
            } else {
                HStack(spacing: 12) {
                    Avatar(email: who, name: profile?.name ?? name ?? who, photoVersion: photoVersion, size: 52)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(profile?.name ?? name ?? who).font(.inter(.title3).weight(.bold))
                        if let handle = profile?.handle { Text("@\(handle)").font(.inter(.subheadline)).opacity(0.7) }
                    }
                    Spacer()
                    Text("✻").font(.inter(.title)).foregroundStyle(Theme.brandLime)
                }
            }
            if let profile {
                HStack {
                    stat(Self.compact(profile.totals.tokens), "tokens")
                    stat("\(profile.totals.messages)", "mensagens")
                    stat("\(profile.totals.deploys)", "deploys")
                    stat("\(profile.totals.limits)", "limites")
                }
                Text("No deco.chat desde \(Date(timeIntervalSince1970: profile.since / 1000), format: .dateTime.month(.wide).year())")
                    .font(.inter(.caption)).opacity(0.7)
            } else if error == nil, who != OfficialChat.author {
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

    /// profile.page: tokens per day, the last 30 days (web ProfileView, Android ProfileScreen).
    private func usage(_ days: [Profile.Day]) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("Últimos 30 dias").font(.inter(.subheadline).weight(.semibold))
                Spacer()
                Text("\(Self.compact(days.reduce(0) { $0 + $1.tokens })) tokens").font(.inter(.caption)).foregroundStyle(Theme.mutedForeground)
            }
            Chart(days, id: \.day) { day in
                BarMark(x: .value("Dia", day.day), y: .value("Tokens", day.tokens))
                    .foregroundStyle(Color(hex: 0x6A58D6))
                    .cornerRadius(2)
            }
            .chartXAxis(.hidden)
            .chartYAxis { AxisMarks(position: .trailing) { _ in AxisGridLine(); AxisValueLabel() } }
            .frame(height: 112)
            HStack {
                Text(String(days.first?.day.dropFirst(5) ?? "")); Spacer(); Text(String(days.last?.day.dropFirst(5) ?? ""))
            }
            .font(.inter(.caption2)).foregroundStyle(Theme.mutedForeground)
        }
        .padding(16)
        .background(RoundedRectangle(cornerRadius: 16).fill(Theme.card))
        .overlay(RoundedRectangle(cornerRadius: 16).stroke(Theme.border))
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier(A11y.Account.usage)
    }

    /// The plan's limits now and the latest times they hit 100%.
    private func limits(_ profile: Profile) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Limites agora").font(.inter(.subheadline).weight(.semibold))
            let rows = ["five_hour", "seven_day"].compactMap { kind in profile.limits?[kind].map { (kind, $0) } }
            if rows.isEmpty {
                Text("Nenhum Claude informou limites ainda.").font(.inter(.caption)).foregroundStyle(Theme.mutedForeground)
            }
            ForEach(rows, id: \.0) { kind, limit in
                VStack(alignment: .leading, spacing: 4) {
                    HStack {
                        Text(Self.limitName(kind)).font(.inter(.caption))
                        Spacer()
                        Text(verbatim: "\(Int(limit.p))%").font(.inter(.caption).weight(.medium)).monospacedDigit()
                    }
                    ProgressView(value: min(max(limit.p / 100, 0), 1))
                        .tint(limit.p >= 80 ? Theme.warning : Theme.foreground)
                    Text("Renova \(Date(timeIntervalSince1970: limit.r), format: .dateTime.weekday().hour().minute())")
                        .font(.inter(.caption2)).foregroundStyle(Theme.mutedForeground)
                }
            }
            Text("Quando bateram 100%").font(.inter(.caption).weight(.semibold)).padding(.top, 4)
            if (profile.hits ?? []).isEmpty {
                Text("Nunca.").font(.inter(.caption)).foregroundStyle(Theme.mutedForeground)
            }
            ForEach(Array((profile.hits ?? []).prefix(5).enumerated()), id: \.offset) { _, hit in
                Text("⚡ \(Self.limitName(hit.kind)) · \(Date(timeIntervalSince1970: hit.at / 1000), format: .dateTime.day().month().hour().minute())")
                    .font(.inter(.caption)).foregroundStyle(Theme.mutedForeground)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(16)
        .background(RoundedRectangle(cornerRadius: 16).fill(Theme.card))
        .overlay(RoundedRectangle(cornerRadius: 16).stroke(Theme.border))
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier(A11y.Account.limits)
    }

    private static func limitName(_ kind: String) -> String {
        kind == "five_hour" ? String(localized: "Sessão de 5h") : String(localized: "Semana")
    }

    private func stat(_ value: String, _ label: LocalizedStringKey) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(value).font(.inter(.headline)).monospacedDigit()
            Text(label).font(.inter(.caption2)).opacity(0.7)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    static func compact(_ value: Double) -> String {
        value.formatted(.number.notation(.compactName).precision(.fractionLength(0 ... 1)))
    }

    private func load() async {
        if HomeModel.usesSampleData {
            var sample = Profile(handle: String(who.split(separator: "@").first ?? "gui"), name: name ?? "Gui", public: true, self: true,
                                 since: 1_760_000_000_000, totals: .init(tokens: 12_400_000, messages: 840, deploys: 31, limits: 4))
            sample.days = (0 ..< 30).map { i in Profile.Day(day: "2026-11-\(String(format: "%02d", i + 1))", tokens: Double((i * 37) % 11 + 2) * 90_000) }
            sample.limits = ["five_hour": .init(p: 42, r: Date().timeIntervalSince1970 + 7200), "seven_day": .init(p: 86, r: Date().timeIntervalSince1970 + 300_000)]
            sample.hits = [.init(kind: "five_hour", at: Date().timeIntervalSince1970 * 1000 - 86_400_000)]
            profile = sample
            return
        }
        do { profile = try await api.profile(who) } catch { self.error = error.localizedDescription }
    }
}

/// A mention link's profile: a person's at once; an agent's own card in large (`/auth/agent/:id`, web
/// profile/AgentPage.svelte), whose person's face opens their profile.
struct MentionProfile: View {
    let api: ChatAPI
    let link: ProfileLink

    @State private var agent: AgentInfo?
    @State private var owner: String?
    @State private var failed = false

    var body: some View {
        switch link {
        case let .person(who):
            ProfileView(api: api, who: who)
        case let .agent(id):
            if let owner {
                ProfileView(api: api, who: owner)
            } else if let agent {
                AgentCard(api: api, target: AgentCardTarget(owner: agent.owner, name: agent.name, kind: agent.kind, full: agent.full),
                          large: true, onOwner: { owner = $0 })
            } else if failed {
                ContentUnavailableView("Perfil indisponível", systemImage: "person.crop.circle.badge.questionmark")
            } else {
                ProgressView().task {
                    if HomeModel.usesSampleData { agent = AgentInfo(id: id, name: "claude", owner: "gui", full: "gui-claude"); return }
                    do { agent = try await api.agent(id) } catch { failed = true }
                }
            }
        }
    }
}
