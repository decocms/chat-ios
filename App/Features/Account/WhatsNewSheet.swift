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
    /// The notes could not be read: not the same as no notes ("Não deu para…" with "Tentar de novo").
    @State private var failure: String?
    @State private var attempt = 0
    /// The middle's own height (the list, the empty line or the spinner), measured: a line can wrap and the type can grow.
    @State private var middle: CGFloat = 100

    /// The header: Dex's drawing (144) under 44 of plain sky, the ✕'s place, so it never covers the rocket (Pam).
    private static let art: CGFloat = 188
    /// The art at its one size, 0.24 of its pixels (3000 × 784): a wider sheet shows more of the sky on its left.
    private static let artSize = CGSize(width: 720, height: 188.16)
    /// From Dex's back to the art's right edge: the title wraps before it.
    private static let drawing: CGFloat = 150
    /// The line over the button, the button (40) and its space.
    private static let foot: CGFloat = 1 + 12 + 40 + 16

    var body: some View {
        VStack(spacing: 0) {
            header
            Group {
                if !loaded {
                    Spinner().frame(maxWidth: .infinity).padding(.vertical, 32).measured($middle)
                } else if let failure {
                    FailureLine(text: failure, id: A11y.WhatsNew.failed) { attempt += 1 }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, 24).padding(.vertical, 20)
                        .measured($middle)
                } else if let content {
                    ScrollView {
                        VStack(alignment: .leading, spacing: 0) {
                            ForEach(Array(content.items.enumerated()), id: \.element.id) { i, item in
                                if i > 0 { Separator() }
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
                        .measured($middle)
                    }
                    .scrollBounceBehavior(.basedOnSize)
                    .accessibilityIdentifier(A11y.WhatsNew.list)
                } else {
                    Text("Sem novidades por enquanto.")
                        .font(.inter(size: 14)).foregroundStyle(Theme.mutedForeground)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, 24).padding(.vertical, 20)
                        .measured($middle)
                        .accessibilityIdentifier(A11y.WhatsNew.empty)
                }
            }
            .frame(maxHeight: .infinity, alignment: .top)
            Separator()
            Button { dismiss() } label: { Text("Fechar").frame(maxWidth: .infinity) }
                .buttonStyle(.deco(.secondary))
                .controlSize(.large)
                .accessibilityIdentifier(A11y.WhatsNew.done)
                .padding(.horizontal, 24).padding(.top, 12).padding(.bottom, 16)
        }
        .background(Theme.card)
        // The art flush at the top (Pam, 10454: no white band above it); the system's handle sits over it.
        .presentationDetents(detents)
        .presentationDragIndicator(.visible)
        .presentationCornerRadius(Radius.surface)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier(A11y.WhatsNew.sheet)
        .task(id: attempt) { await load() }
    }

    /// As tall as it needs, up to 85% of the screen (the approved mock); past that the list scrolls inside.
    private var detents: Set<PresentationDetent> {
        let needed = Self.art + middle.rounded(.up) + Self.foot
        return needed > UIScreen.main.bounds.height * 0.85 ? [.fraction(0.85)] : [.height(needed)]
    }

    private var header: some View {
        ZStack(alignment: .leading) {
            // The sky on the art's left holds the text; a narrow screen crops it from the left.
            Color.clear.overlay(alignment: .bottomTrailing) {
                Image("WhatsNewDexLaunch").resizable().frame(width: Self.artSize.width, height: Self.artSize.height)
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
            // The type grows up to where two lines and the version still fit in the sky; the list has no limit.
            .dynamicTypeSize(...DynamicTypeSize.accessibility1)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.leading, 24).padding(.trailing, Self.drawing).padding(.bottom, 12)
        }
        .frame(height: Self.art)
        .frame(maxWidth: .infinity)
        .overlay(alignment: .topTrailing) {
            Button { dismiss() } label: { Image(systemName: "xmark").font(.system(size: 13, weight: .semibold)) }
                .buttonStyle(.decoIcon)
                .foregroundStyle(Theme.foreground)
                .background(Circle().fill(Theme.card.opacity(0.7)))
                .accessibilityLabel("Fechar")
                .accessibilityIdentifier(A11y.WhatsNew.close)
                .padding(.top, 8).padding(.trailing, 12)
        }
    }

    private func load() async {
        let english = locale.language.languageCode?.identifier == "en"
        loaded = false
        do {
            let release: AppRelease
            if HomeModel.usesSampleData {
                let mode = ProcessInfo.processInfo.environment["DECO_WHATS_NEW"]
                if mode == "failed", attempt == 0 { throw URLError(.notConnectedToInternet) }
                release = WhatsNew.sample(mode)
            } else {
                release = try await api.appRelease()
            }
            content = WhatsNew.content(release, english: english)
            failure = nil
        } catch {
            if Task.isCancelled { return }
            failure = ErrorText.say(error, String(localized: "Não deu para carregar as novidades."), context: "whatsNew")
        }
        loaded = true
    }
}

private extension View {
    func measured(_ height: Binding<CGFloat>) -> some View {
        onGeometryChange(for: CGFloat.self) { $0.size.height } action: { height.wrappedValue = $0 }
    }
}
