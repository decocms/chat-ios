import SwiftUI

/// "O que há de novo" on a phone (home.update-notes; Pam, thread 1497d9bb msg 10775): opened by Novidades on Você, no
/// update banner. The web's `WhatsNewDialog.svelte` as its phone sheet (decocms/chat#1762): Dex's launch art is the
/// title, "O que há de novo" and the version on its sky, then one line and one sentence per item; the art and the
/// button stay, only the list scrolls. Android `WhatsNewSheet` (features/account/WhatsNew.kt).
struct WhatsNewSheet: View {
    let api: ChatAPI
    @Environment(\.dismiss) private var dismiss
    @Environment(\.locale) private var locale
    @State private var content: WhatsNew.Content?
    @State private var loaded = false

    var body: some View {
        VStack(spacing: 0) {
            header
            Group {
                if !loaded {
                    Spinner().frame(maxWidth: .infinity).padding(.vertical, 32)
                } else if let content {
                    ScrollView {
                        VStack(alignment: .leading, spacing: 0) {
                            ForEach(Array(content.items.enumerated()), id: \.element.id) { i, item in
                                if i > 0 { Divider().overlay(Theme.border) }
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(item.title).font(.inter(size: 14, weight: .semibold)).foregroundStyle(Theme.foreground)
                                    if !item.desc.isEmpty {
                                        Text(item.desc).font(.inter(size: 14)).foregroundStyle(Theme.mutedForeground)
                                    }
                                }
                                .fixedSize(horizontal: false, vertical: true)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding(.vertical, 12)
                            }
                        }
                        .padding(.horizontal, 24).padding(.vertical, 4)
                    }
                    .accessibilityIdentifier(A11y.WhatsNew.list)
                } else {
                    Text("Sem novidades por enquanto.")
                        .font(.inter(size: 14)).foregroundStyle(Theme.mutedForeground)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, 24).padding(.vertical, 20)
                        .accessibilityIdentifier(A11y.WhatsNew.empty)
                }
            }
            .frame(maxHeight: .infinity, alignment: .top)
            Divider().overlay(Theme.border)
            Button { dismiss() } label: { Text("Fechar").frame(maxWidth: .infinity) }
                .buttonStyle(.deco(.secondary))
                .controlSize(.large)
                .padding(.horizontal, 24).padding(.top, 12).padding(.bottom, 16)
        }
        .background(Theme.card)
        // The art flush at the top (Pam, 10454: no white band above it); the system's handle sits over it.
        .presentationDetents(detents)
        .presentationDragIndicator(.visible)
        .presentationCornerRadius(16)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier(A11y.WhatsNew.sheet)
        .task { await load() }
    }

    /// Few items: as tall as they need; many: 85% of the screen (the approved mock), the list scrolls inside.
    private var detents: Set<PresentationDetent> {
        let rows = content?.items.count ?? 1
        return rows > 4 ? [.fraction(0.85)] : [.height(144 + 72 + CGFloat(rows) * 76 + 12)]
    }

    private var header: some View {
        ZStack(alignment: .leading) {
            // The sky on the art's left holds the text; a narrow screen crops it from the left (web `bg-cover bg-right`).
            Color.clear.overlay(alignment: .trailing) {
                Image("WhatsNewDexLaunch").resizable().aspectRatio(contentMode: .fill)
            }
            .clipped()
            VStack(alignment: .leading, spacing: 2) {
                Text("O que há de novo")
                    .font(.inter(size: 20, weight: .bold)).tracking(-0.2)
                    .foregroundStyle(Theme.brandGreen)
                    .accessibilityAddTraits(.isHeader)
                if let version = content?.version, !version.isEmpty {
                    Text("Versão \(version)").font(.inter(size: 14)).foregroundStyle(Theme.brandGreen.opacity(0.8))
                }
            }
            .padding(.horizontal, 24)
        }
        .frame(height: 144)
        .frame(maxWidth: .infinity)
        .overlay(alignment: .topTrailing) {
            Button { dismiss() } label: { Image(systemName: "xmark").font(.system(size: 13, weight: .semibold)) }
                .buttonStyle(.decoIcon)
                .foregroundStyle(Theme.foreground)
                .background(Circle().fill(Theme.card.opacity(0.7)))
                .accessibilityLabel("Fechar")
                .accessibilityIdentifier(A11y.WhatsNew.close)
                .padding(12)
        }
    }

    private func load() async {
        let english = (locale.language.languageCode?.identifier ?? Locale.preferredLanguages.first ?? "pt").hasPrefix("en")
        let release: AppRelease?
        if HomeModel.usesSampleData {
            release = WhatsNew.sample(ProcessInfo.processInfo.environment["DECO_WHATS_NEW"])
        } else {
            release = try? await api.appRelease()
        }
        content = WhatsNew.content(release, english: english)
        loaded = true
    }
}
