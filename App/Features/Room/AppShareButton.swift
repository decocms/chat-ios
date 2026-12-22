import SwiftUI

/// One visibility state per room app, shared by its cards and viewer.
@MainActor
@Observable
final class RoomAppShares {
    enum Visibility {
        case privateApp
        case publicLink(AppShareLink)

        var link: AppShareLink? {
            if case let .publicLink(link) = self { return link }
            return nil
        }
    }

    private(set) var visibility: [String: Visibility] = [:]
    private(set) var busy: Set<String> = []

    func refresh(_ file: String, room: String, api: ChatAPI) async throws {
        guard busy.insert(file).inserted else { return }
        defer { busy.remove(file) }
        if HomeModel.usesSampleData {
            if visibility[file] == nil { visibility[file] = .privateApp }
            return
        }
        let link = try await api.appShare(room, file)
        visibility[file] = link.map(Visibility.publicLink) ?? .privateApp
    }

    func publish(_ file: String, room: String, api: ChatAPI) async throws -> AppShareLink? {
        guard case .privateApp? = visibility[file], busy.insert(file).inserted else { return nil }
        defer { busy.remove(file) }
        let link: AppShareLink
        if HomeModel.usesSampleData {
            let token = String(repeating: "s", count: 43)
            link = AppShareLink(url: "https://chat.decocms.com/s/\(token)", token: token)
        } else {
            link = try await api.publishAppShare(room, file)
        }
        visibility[file] = .publicLink(link)
        return link
    }

    func revoke(_ file: String, api: ChatAPI) async throws {
        guard let link = visibility[file]?.link, busy.insert(file).inserted else { return }
        defer { busy.remove(file) }
        if !HomeModel.usesSampleData {
            do { try await api.revokeAppShare(link.token) }
            catch let failure as APIError where failure.status == 404 {
                // A link that was revoked elsewhere is no longer this person's live link.
                visibility[file] = nil
                throw failure
            }
        }
        visibility[file] = .privateApp
    }
}

struct AppShareButton: View {
    let file: String
    let model: RoomModel
    let api: ChatAPI
    let placement: String
    @State private var showing = false
    @State private var feedback: String?
    @State private var failure: String?

    private var visibility: RoomAppShares.Visibility? { model.appShares.visibility[file] }
    private var link: AppShareLink? { visibility?.link }
    private var busy: Bool { model.appShares.busy.contains(file) }

    var body: some View {
        Button { showing = true } label: {
            HStack(spacing: 4) {
                DecoIcon("link-01", size: 20)
                if link != nil {
                    Text("Público")
                    Circle().fill(Theme.primaryForeground).frame(width: 5, height: 5)
                }
            }
            .font(.inter(.caption).weight(.medium))
            .foregroundStyle(link == nil ? Theme.mutedForeground : Theme.primaryForeground)
            .padding(.horizontal, 8).frame(minHeight: 32)
            .background(link == nil ? Color.clear : Theme.primary, in: Capsule())
            .overlay { Capsule().strokeBorder(link == nil ? Theme.border : Color.clear) }
            .padding(.vertical, 6)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Compartilhar")
        .accessibilityValue(visibility == nil ? Text("") : link == nil ? Text("Privado") : Text("Público"))
        .accessibilityIdentifier(A11y.Apps.share(file, placement: placement))
        .task(id: file) {
            if visibility == nil { try? await model.appShares.refresh(file, room: model.book.id, api: api) }
        }
        .sheet(isPresented: $showing, onDismiss: { feedback = nil; failure = nil }) {
            NavigationStack {
                Form {
                    Section {
                        if visibility != nil {
                            Button { Task { await revoke() } } label: {
                                Label("Privado", systemImage: link == nil ? "checkmark.circle" : "lock")
                            }
                            .accessibilityIdentifier(A11y.Apps.shareRevoke)
                            .disabled(busy || link == nil)
                            Text("Só quem está na sala")
                                .foregroundStyle(Theme.mutedForeground)

                            Button { Task { await publish() } } label: {
                                Label("Público", systemImage: link == nil ? "globe" : "checkmark.circle")
                            }
                            .accessibilityIdentifier(A11y.Apps.sharePublish)
                            .disabled(busy || link != nil || failure != nil)
                            Text("Qualquer pessoa com o link")
                                .foregroundStyle(Theme.mutedForeground)
                        }
                        if let link {
                            Text(link.url).font(.inter(.footnote)).textSelection(.enabled)
                            Button("Copiar link") { copy(link) }
                                .accessibilityIdentifier(A11y.Apps.shareCopy)
                                .disabled(busy)
                        }
                        if busy { Spinner() }
                        if let feedback { Text(feedback).foregroundStyle(Theme.success) }
                        if let failure { Text(verbatim: failure).foregroundStyle(Theme.destructive) }
                        if failure != nil || (visibility == nil && !busy) {
                            Button("Tentar de novo") { Task { await refresh() } }
                                .accessibilityIdentifier(A11y.Apps.shareRetry)
                                .disabled(busy)
                        }
                    }
                }
                .navigationTitle("Quem vê este app")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Fechar") { showing = false }
                            .accessibilityIdentifier(A11y.Apps.shareClose)
                    }
                }
                .task { await refresh() }
            }
        }
    }

    private func refresh() async {
        do {
            try await model.appShares.refresh(file, room: model.book.id, api: api)
            failure = nil
        } catch is CancellationError {
        } catch {
            failure = ErrorText.say(error, String(localized: "Não deu para carregar quem vê o app."), context: "app.shares")
        }
    }

    private func publish() async {
        do {
            if let link = try await model.appShares.publish(file, room: model.book.id, api: api) { copy(link) }
        } catch { failure = ErrorText.say(error, String(localized: "Não deu para criar o link."), context: "app.publish") }
    }

    private func revoke() async {
        do {
            try await model.appShares.revoke(file, api: api)
            feedback = String(localized: "Link desativado")
            failure = nil
        } catch {
            feedback = nil
            failure = ErrorText.say(error, String(localized: "Não deu para desativar o link."), context: "app.revoke")
        }
    }

    private func copy(_ link: AppShareLink) {
        UIPasteboard.general.string = link.url
        feedback = String(localized: "Link copiado.")
    }
}
