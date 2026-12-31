import SwiftUI

/// The phone home's notices under the search (web `UserCenter phone`, decocms/chat #1484, #1485): room invites, message
/// requests and the rooms open to your company, as one-line cards. Two cards at most, in that order (Gimenes msg 3405):
/// more invites and requests show in place under "Ver todos (N)"; more company rooms are behind
/// "Salas da empresa · Ver todas (N)", which opens their screen (the old header's "Salas da empresa").
enum NoticeCards {
    static let cap = 2

    /// How many of each to draw. Invites and requests past the cap wait behind "Ver todos" (`all` shows them);
    /// company rooms take only the cards left free (web HomePanel `companyCards`, Requests `drawn`).
    static func plan(invites: Int, requests: Int, company: Int, all: Bool) -> (invites: Int, requests: Int, company: Int) {
        let company = min(company, max(0, cap - invites - requests))
        if all || invites + requests <= cap { return (invites, requests, company) }
        let first = min(invites, cap)
        return (first, min(requests, cap - first), company)
    }
}

struct HomeNotices: View {
    let model: HomeModel
    let open: (String) -> Void
    let openCompany: () -> Void
    @State private var all = false

    var body: some View {
        let invites = model.me?.invites ?? [], requests = model.me?.requests ?? [], company = model.companyRooms
        let plan = NoticeCards.plan(invites: invites.count, requests: requests.count, company: company.count, all: all)
        let hidden = invites.count + requests.count - plan.invites - plan.requests
        if plan.invites + plan.requests + plan.company > 0 || company.count > plan.company {
            VStack(spacing: 8) {
                ForEach(invites.prefix(plan.invites)) { invite in
                    card(id: A11y.Home.invite(invite.book_id), title: invite.title,
                         line: String(localized: "Convite de \(invite.inviter_name ?? invite.inviter)"),
                         decline: { Task { await model.run(String(localized: "Não deu para recusar o convite."), at: A11y.Home.invite(invite.book_id)) {
                             try await model.api.answerInvite(invite.book_id, yes: false)
                         } } },
                         declineID: A11y.Home.inviteDecline(invite.book_id), action: "Entrar", actID: A11y.Home.inviteJoin(invite.book_id),
                         act: {
                             Task {
                                 var ok = false
                                 await model.run(String(localized: "Não deu para entrar na sala."), at: A11y.Home.invite(invite.book_id)) {
                                     try await model.api.answerInvite(invite.book_id, yes: true); ok = true
                                 }
                                 if ok || HomeModel.usesSampleData { open(invite.book_id) }
                             }
                         }) {
                        RoomIcon(book: Book(id: invite.book_id, title: invite.title, updatedAt: 0, icon: invite.icon), size: 36)
                    }
                }
                ForEach(requests.prefix(plan.requests)) { request in
                    card(id: A11y.Home.request(request.email), title: request.name ?? request.email,
                         line: request.msg ?? String(localized: "quer conversar com você"),
                         decline: { Task { await model.run(String(localized: "Não deu para recusar o pedido."), at: A11y.Home.request(request.email)) {
                             try await model.api.dismissRequest(request.email)
                         } } },
                         declineID: A11y.Home.decline(request.email), action: "Aceitar", actID: A11y.Home.accept(request.email),
                         act: {
                             Task {
                                 var id: String?
                                 await model.run(String(localized: "Não deu para aceitar o pedido."), at: A11y.Home.request(request.email)) {
                                     id = try await model.api.connect(request.email)
                                 }
                                 if let id { open(id) }
                             }
                         }) {
                        Avatar(email: request.email, name: request.name ?? request.email, photoVersion: request.avatar, size: 36)
                    }
                }
                if hidden > 0 {
                    more(Text("Ver todos (\(invites.count + requests.count))")) { withAnimation(.snappy) { all = true } }
                        .accessibilityIdentifier(A11y.Home.noticesMore)
                }
                ForEach(company.prefix(plan.company)) { room in
                    card(id: A11y.Home.companyCard(room.id), title: room.title,
                         line: room.new == true ? String(localized: "Nova · \(room.people) pessoas") : String(localized: "\(room.people) pessoas"),
                         decline: nil, declineID: "", action: "Entrar", actID: A11y.Home.companyJoin(room.id),
                         act: { join(room) }) {
                        RoomIcon(book: Book(id: room.id, title: room.title, updatedAt: 0, icon: room.icon), size: 36)
                    }
                }
                if company.count > plan.company {
                    more(Text("Salas da empresa · Ver todas (\(company.count))"), action: openCompany)
                        .accessibilityIdentifier(A11y.Home.companyMore)
                }
            }
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier(A11y.Home.notices)
        }
    }

    /// One line: the room or the face, the name and one line, a small ✕ (Recusar) and a compact Entrar or Aceitar,
    /// 32pt tall with a 44pt hit area.
    /// "Entrar" on a company room's card. The warnings standard: one that did not go says so under the card (it was
    /// silent before), with "Tentar de novo".
    private func join(_ room: CompanyRooms.Room) {
        Task {
            if !HomeModel.usesSampleData {
                do { _ = try await model.api.join(room.id) } catch {
                    model.fail(error, String(localized: "Não deu para entrar na sala."),
                               at: A11y.Home.companyCard(room.id)) { join(room) }
                    return
                }
            }
            open(room.id)
        }
    }

    private func card(id: String, title: String, line: String, decline: (() -> Void)?, declineID: String,
                      action: LocalizedStringKey, actID: String, act: @escaping () -> Void,
                      @ViewBuilder face: () -> some View) -> some View {
        HStack(spacing: 10) {
            face()
            VStack(alignment: .leading, spacing: 1) {
                Text(verbatim: title).font(.inter(.subheadline).weight(.semibold)).lineLimit(1)
                Text(verbatim: line).font(.inter(.caption)).foregroundStyle(Theme.mutedForeground).lineLimit(1)
            }
            Spacer(minLength: 4)
            if let decline {
                Button(action: decline) {
                    DecoIcon("x", size: 16).font(.inter(size: 13, weight: .semibold))
                        .foregroundStyle(Theme.mutedForeground)
                        .frame(width: 44, height: 44).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Recusar")
                .accessibilityIdentifier(declineID)
            }
            Button(action: act) {
                Text(action).font(.inter(.subheadline).weight(.semibold))
                    .padding(.horizontal, 14).frame(height: 32)
                    .background(Capsule().fill(Theme.primary)).foregroundStyle(Theme.primaryForeground)
                    .padding(.vertical, 6).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier(actID)
        }
        .padding(.leading, 10).padding(.trailing, 4)
        .background(RoundedRectangle(cornerRadius: 12).fill(Theme.muted))
        .safeAreaInset(edge: .bottom, spacing: 4) {
            // The warnings standard: an answer that did not go says so under its card, with "Tentar de novo".
            if let failure = model.failures[id] {
                FailureLine(text: failure, retry: model.retries[id])
                    .frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 10)
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier(id)
    }

    private func more(_ label: Text, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack {
                label.font(.inter(.subheadline).weight(.medium))
                Spacer()
                DecoIcon("chevron-right", size: 12).font(.inter(.caption).weight(.semibold))
            }
            .foregroundStyle(Theme.mutedForeground)
            .padding(.horizontal, 10).frame(minHeight: 44).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}
