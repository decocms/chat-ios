import Observation
import SwiftUI

/// onboarding.tour (web features/onboarding/Tour.svelte, tour.ts and model.ts TOUR_STOPS / tourNext / tourBack /
/// placeCard; chat-android features/onboarding/Tour.kt): the screen dims, the area of a stop stays lit with a lime ring,
/// and a card beside it says what the area is ("n de N", Pular tour, Voltar, Próximo / Concluir). A stop whose area is
/// not on screen is passed. "Ver o tour" on Você starts it again.
@MainActor
@Observable
final class Tour {
    static let shared = Tour()

    /// The stop on screen (an index of `stops`), or nil when it is not running.
    private(set) var stop: Int?
    private(set) var run = 0

    func start() { stop = 0; run += 1 }
    func go(_ stop: Int) { if self.stop != nil { self.stop = stop } }
    func end() { stop = nil }

    struct Stop {
        let id: String
        let title: LocalizedStringKey
        let body: LocalizedStringKey
    }

    /// The app's areas, in the web's order (TOUR_STOPS): the inbox, the rooms, the room's topics, the composer, the
    /// doc, Nova sala, Buscar, the guide. A phone has fewer of them on one screen; the rest are passed.
    static let stops: [Stop] = [
        Stop(id: "inbox", title: "Caixa de entrada", body: "Menções, pedidos e respostas dos agents, de todas as salas, chegam aqui."),
        Stop(id: "rooms", title: "Suas salas",
             body: "Cada quadrado é uma sala. Clique com o botão direito pra editar, mover pra uma pasta ou arquivar."),
        Stop(id: "topics", title: "Tópicos", body: "Cada assunto da sala vira um tópico, com dono e status."),
        Stop(id: "composer", title: "Escreva aqui", body: "Sua mensagem vai pra sala toda. Com @, você chama uma pessoa ou um agent."),
        Stop(id: "doc", title: "O doc da sala", body: "O que a sala decidiu fica escrito aqui. Pessoas e agents editam o mesmo doc."),
        Stop(id: "new", title: "Nova sala", body: "Um projeto novo começa aqui. Quem você citar recebe o convite."),
        Stop(id: "search", title: "Buscar", body: "Procure salas, mensagens e pessoas."),
        Stop(id: "guide", title: "Guia e tour", body: "Aqui ficam o guia do deco.chat e este tour, se quiser ver de novo."),
    ]

    /// The next stop from `at` that is on screen (`on[i]`); nil: the tour ends (web tourNext).
    nonisolated static func next(_ at: Int, on: [Bool]) -> Int? {
        guard at + 1 < on.count else { return nil }
        return (at + 1 ..< on.count).first { on[$0] }
    }

    /// The stop before `at` that is on screen; the first stays (web tourBack).
    nonisolated static func back(_ at: Int, on: [Bool]) -> Int {
        guard at > 0 else { return at }
        return (0 ..< at).reversed().first { on[$0] } ?? at
    }

    /// The card beside the area, kept on the screen: above or below a wide area, else on the side with more room (web
    /// placeCard).
    nonisolated static func placeCard(_ hole: CGRect, card: CGSize, screen: CGSize, gap: CGFloat = 12, margin: CGFloat = 12) -> CGPoint {
        func clamp(_ value: CGFloat, _ low: CGFloat, _ high: CGFloat) -> CGFloat { max(low, min(value, max(low, high))) }
        var x: CGFloat, y: CGFloat
        if hole.width > screen.width * 0.4 {
            x = hole.minX
            y = hole.minY - gap - card.height >= margin ? hole.minY - gap - card.height : hole.maxY + gap
        } else {
            x = hole.midX > screen.width / 2 ? hole.minX - gap - card.width : hole.maxX + gap
            y = hole.minY
        }
        return CGPoint(x: clamp(x, margin, screen.width - margin - card.width),
                       y: clamp(y, margin, screen.height - margin - card.height))
    }
}

/// The tour's areas on screen, by stop id (web `data-tour` selectors).
struct TourAnchors: PreferenceKey {
    static let defaultValue: [String: Anchor<CGRect>] = [:]
    static func reduce(value: inout [String: Anchor<CGRect>], nextValue: () -> [String: Anchor<CGRect>]) {
        value.merge(nextValue()) { first, _ in first }
    }
}

extension View {
    /// This view is the tour's stop `id` (web `data-tour="<id>"`).
    func tourTarget(_ id: String) -> some View {
        anchorPreference(key: TourAnchors.self, value: .bounds) { [id: $0] }
    }

    /// Draws the tour over this view, lighting the stops marked inside it.
    func tourOverlay() -> some View {
        overlayPreferenceValue(TourAnchors.self) { anchors in
            GeometryReader { proxy in TourOverlay(anchors: anchors, proxy: proxy) }
        }
    }
}

private struct TourOverlay: View {
    let anchors: [String: Anchor<CGRect>]
    let proxy: GeometryProxy
    @State private var tour = Tour.shared
    @State private var cardSize = CGSize(width: 300, height: 160)
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var on: [Bool] {
        Tour.stops.map { stop in anchors[stop.id].map { proxy[$0].width > 0 && proxy[$0].height > 0 } ?? false }
    }

    var body: some View {
        if let at = tour.stop {
            let on = on
            if on.indices.contains(at), on[at], let anchor = anchors[Tour.stops[at].id] {
                overlay(at: at, on: on, hole: proxy[anchor])
            } else {
                // Not on screen: on to the next stop that is, or the end.
                Color.clear.onAppear { advance(from: at, on: on) }
                    .onChange(of: at) { _, at in advance(from: at, on: on) }
            }
        }
    }

    private func advance(from at: Int, on: [Bool]) {
        guard !(on.indices.contains(at) && on[at]) else { return }
        if let next = Tour.next(at, on: on) { tour.go(next) } else { tour.end() }
    }

    private func overlay(at: Int, on: [Bool], hole: CGRect) -> some View {
        let screen = proxy.size
        // 6 around the area, kept 2 inside the screen (web `lit`).
        let lit = CGRect(x: max(2, hole.minX - 6), y: max(2, hole.minY - 6), width: 0, height: 0)
        let litRect = CGRect(x: lit.minX, y: lit.minY,
                             width: min(screen.width - 2, hole.maxX + 6) - lit.minX,
                             height: min(screen.height - 2, hole.maxY + 6) - lit.minY)
        let shown = on.indices.filter { on[$0] }
        let position = max(0, shown.firstIndex(of: at) ?? 0)
        let last = position + 1 >= shown.count
        let stop = Tour.stops[at]
        let place = Tour.placeCard(litRect, card: cardSize, screen: screen)
        return ZStack(alignment: .topLeading) {
            // Everything under the dim waits: one layer over the screen eats the taps.
            Path { path in
                path.addRect(CGRect(origin: .zero, size: screen))
                path.addRoundedRect(in: litRect, cornerSize: CGSize(width: Radius.card, height: Radius.card))
            }
            .fill(Color.black.opacity(scheme == .dark ? 0.59 : 0.43), style: FillStyle(eoFill: true))
            .contentShape(Rectangle())
            .onTapGesture {}
            .accessibilityHidden(true)
            RoundedRectangle(cornerRadius: Radius.card)
                .strokeBorder(Theme.brandSoft, lineWidth: 2)
                .frame(width: litRect.width, height: litRect.height)
                .offset(x: litRect.minX, y: litRect.minY)
                .allowsHitTesting(false)
                .accessibilityHidden(true)
            card(stop, position: position, total: shown.count, last: last, at: at, on: on)
                .offset(x: place.x, y: place.y)
        }
        .animation(reduceMotion ? nil : .easeOut(duration: 0.2), value: at)
    }

    private func card(_ stop: Tour.Stop, position: Int, total: Int, last: Bool, at: Int, on: [Bool]) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: Spacing.lg) {
                Text("\(position + 1) de \(total)").font(.inter(.caption)).foregroundStyle(Theme.mutedForeground)
                    .accessibilityIdentifier(A11y.Tour.progress)
                Spacer(minLength: 0)
                HStack(spacing: Spacing.xs) {
                    ForEach(0 ..< total, id: \.self) { i in
                        Capsule().fill(i <= position ? Theme.foreground : Theme.border).frame(width: 14, height: 3)
                    }
                }
                .accessibilityHidden(true)
            }
            Text(stop.title).font(.inter(size: 15, weight: .medium)).padding(.top, Spacing.md)
                .accessibilityAddTraits(.isHeader)
            Text(stop.body).font(.inter(size: 14)).foregroundStyle(Theme.mutedForeground).padding(.top, Spacing.sm)
                .fixedSize(horizontal: false, vertical: true)
            HStack(spacing: Spacing.sm) {
                if !last {
                    Button("Pular tour") { tour.end() }.buttonStyle(.deco(.ghost)).controlSize(.small)
                        .accessibilityIdentifier(A11y.Tour.skip)
                }
                Spacer(minLength: 0)
                if position > 0 {
                    Button("Voltar") { tour.go(Tour.back(at, on: on)) }.buttonStyle(.deco(.ghost)).controlSize(.small)
                        .accessibilityIdentifier(A11y.Tour.back)
                }
                Button(last ? "Concluir" : "Próximo") {
                    if let next = Tour.next(at, on: on) { tour.go(next) } else { tour.end() }
                }
                .buttonStyle(.deco).controlSize(.small)
                .accessibilityIdentifier(A11y.Tour.next)
            }
            .padding(.top, Spacing.xl)
        }
        .padding(Spacing.xl)
        .frame(width: min(300, proxy.size.width - 24), alignment: .leading)
        .background(RoundedRectangle(cornerRadius: Radius.surface).fill(Theme.popover))
        .overlay(RoundedRectangle(cornerRadius: Radius.surface).strokeBorder(Theme.hairline, lineWidth: 1))
        .decoShadow(.lg, in: RoundedRectangle(cornerRadius: Radius.surface))
        .onGeometryChange(for: CGSize.self) { $0.size } action: { cardSize = $0 }
        .accessibilityElement(children: .contain)
        .accessibilityAddTraits(.isModal)
        .accessibilityIdentifier(A11y.Tour.card(stop.id))
    }
}
