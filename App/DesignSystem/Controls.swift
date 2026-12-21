import SwiftUI

// The web's components (decocms/chat `web/lib/studio/`), as SwiftUI styles and views so a screen gets them with the
// same call it already makes (`.buttonStyle(.deco)`, `.textFieldStyle(.deco)`, `.toggleStyle(.checkbox)`,
// `.disclosureGroupStyle(.deco)`). Same values as chat-android `designsystem/` (Buttons, Atoms, Controls, Inputs,
// Surfaces, Tags, Collapsible).

// MARK: Button (ds.button, ds.icon-button)

/// web button.ts: a pill, 32 tall (h-8, px-3.5), text-sm medium, a 1 pt press (active:translate-y-px), 40 % when
/// disabled. Sizes follow `.controlSize` (mini xs 24, small sm 28, regular 32, large lg 40, extraLarge xl 48).
struct DecoButtonStyle: ButtonStyle {
    enum Variant { case primary, outline, secondary, ghost, destructive, success, link }
    var variant: Variant = .primary

    func makeBody(configuration: Configuration) -> some View {
        DecoButtonBody(configuration: configuration, variant: variant)
    }
}

private struct DecoButtonBody: View {
    let configuration: ButtonStyleConfiguration
    let variant: DecoButtonStyle.Variant
    @Environment(\.isEnabled) private var enabled
    @Environment(\.controlSize) private var controlSize
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var height: CGFloat {
        switch controlSize { case .mini: 24; case .small: 28; case .large: 40; case .extraLarge: 48; default: 32 }
    }
    private var padding: CGFloat {
        switch controlSize { case .mini: 10; case .small: 12; case .large: 18; case .extraLarge: 24; default: 14 }
    }
    private var font: Font {
        switch controlSize {
        case .mini: .inter(size: 12, weight: .medium)
        case .extraLarge: .inter(size: 15, weight: .medium)
        default: .inter(size: 14, weight: .medium)
        }
    }

    private var fill: Color {
        let pressed = configuration.isPressed
        switch variant {
        case .primary: return pressed ? Theme.primaryHover : Theme.primary
        case .destructive: return Theme.destructive.opacity(pressed ? 0.85 : 1)
        case .success: return Theme.successFill.opacity(pressed ? 0.9 : 1)
        case .secondary: return pressed ? Theme.secondaryHover : Theme.secondary
        case .outline: return pressed ? Theme.accent : Theme.card
        case .ghost: return pressed ? Theme.accent : .clear
        case .link: return .clear
        }
    }

    private var foreground: Color {
        switch variant {
        case .primary: Theme.primaryForeground
        case .destructive, .success: .white
        case .link: configuration.isPressed ? Theme.foreground : Theme.foreground.opacity(0.8)
        default: Theme.foreground
        }
    }

    var body: some View {
        configuration.label
            .font(font).lineLimit(1)
            .foregroundStyle(foreground)
            .padding(.horizontal, variant == .link ? 0 : padding)
            .frame(minHeight: height)
            .background(Capsule().fill(fill))
            .overlay { if variant == .outline { Capsule().strokeBorder(Theme.border, lineWidth: 1) } }
            .contentShape(Capsule())
            .offset(y: configuration.isPressed && !reduceMotion ? 1 : 0)
            .opacity(enabled ? 1 : 0.4)
            .animation(.easeOut(duration: 0.15), value: configuration.isPressed)
    }
}

/// web `<Button variant="ghost" size="icon">` (IconButton.svelte): a 32 round ghost button (size-8; icon-sm 28,
/// icon-xs 24 by `.controlSize`), its icon 16, accent pressed, 40 % when disabled.
struct DecoIconButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View { Content(configuration: configuration) }

    private struct Content: View {
        let configuration: ButtonStyleConfiguration
        @Environment(\.isEnabled) private var enabled
        @Environment(\.controlSize) private var controlSize

        var body: some View {
            let size: CGFloat = controlSize == .mini ? 24 : controlSize == .small ? 28 : 32
            configuration.label
                .font(.inter(size: IconSize.sm, weight: .medium))
                .frame(width: size, height: size)
                .background(Circle().fill(configuration.isPressed ? Theme.accent : .clear))
                .contentShape(Circle())
                .opacity(enabled ? 1 : 0.4)
        }
    }
}

extension ButtonStyle where Self == DecoButtonStyle {
    /// web `<Button>` (variant default: the primary fill).
    static var deco: DecoButtonStyle { DecoButtonStyle() }
    static func deco(_ variant: DecoButtonStyle.Variant) -> DecoButtonStyle { DecoButtonStyle(variant: variant) }
}

extension ButtonStyle where Self == DecoIconButtonStyle {
    /// web `<IconButton>`.
    static var decoIcon: DecoIconButtonStyle { DecoIconButtonStyle() }
}

// MARK: Spinner (ds.spinner)

/// web Spinner.svelte: the one spinner, a 20 % ring and its arc in the colour of the text around it, one turn a
/// second (1.5 s with reduced motion: it carries information, so it slows instead of stopping). Its size follows
/// `.controlSize` (mini 16, small 24, regular 28, large 32) unless given.
struct Spinner: View {
    var size: CGFloat?
    /// What VoiceOver reads (web `label`); "Carregando…" by default, so a spinner with an identifier stays findable.
    var label: LocalizedStringKey = "Carregando…"
    @Environment(\.controlSize) private var controlSize
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let side = size ?? (controlSize == .mini ? 16 : controlSize == .small ? 24 : controlSize == .large || controlSize == .extraLarge ? 32 : 28)
        let line = side * 0.0908
        let period = reduceMotion ? 1.5 : 1.0
        TimelineView(.animation) { context in
            let turn = context.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: period) / period
            ZStack {
                Circle().inset(by: line / 2).stroke(lineWidth: line).opacity(0.2)
                Circle().inset(by: line / 2).trim(from: 0, to: 0.22)
                    .stroke(style: StrokeStyle(lineWidth: line, lineCap: .round))
                    .rotationEffect(.degrees(-100 + turn * 360))
            }
        }
        .frame(width: side, height: side)
        .accessibilityElement()
        .accessibilityLabel(Text(label))
    }
}

// MARK: Chip and badge (ds.chip, ds.badge)

/// web chip.ts `sm`: the card with shadow-edge, a pill 24 tall, px-2, gap-1.5, muted text-xs, a 12 icon; chosen:
/// accent, foreground.
struct ChipStyle: ViewModifier {
    var selected = false

    func body(content: Content) -> some View {
        content
            .font(.inter(size: 12))
            .foregroundStyle(selected ? Theme.foreground : Theme.mutedForeground)
            .padding(.horizontal, Spacing.md)
            .frame(minHeight: 24)
            .background(Capsule().fill(selected ? Theme.accent : Theme.card))
            .decoShadow(.edge, in: Capsule(), fill: selected ? Theme.accent : Theme.card)
    }
}

extension View {
    /// web `<Chip>`.
    func chip(selected: Bool = false) -> some View { modifier(ChipStyle(selected: selected)) }
}

/// web badge.ts: a status, a count or a tag. Every badge is the same white pill with an edge (h-5.5, px-2, text-xs
/// medium); a tone does not paint the pill, it colours a 6 pt dot before the text (or the leading icon).
struct DecoBadge: View {
    enum Tone { case plain, muted, success, warning, destructive, agent, lime, info }
    /// sm: h-4.5, px-1.5, gap-1, 11; regular: h-5.5, px-2, gap-1.5, 12; lg: h-6, px-2.5, 14.
    enum Size { case sm, regular, lg }
    let text: Text
    var tone: Tone = .plain
    var icon: String?
    var size: Size = .regular

    init(_ text: Text, tone: Tone = .plain, icon: String? = nil, size: Size = .regular) {
        self.text = text; self.tone = tone; self.icon = icon; self.size = size
    }
    init(_ key: LocalizedStringKey, tone: Tone = .plain, icon: String? = nil, size: Size = .regular) {
        self.init(Text(key), tone: tone, icon: icon, size: size)
    }
    init(verbatim: String, tone: Tone = .plain, icon: String? = nil, size: Size = .regular) {
        self.init(Text(verbatim: verbatim), tone: tone, icon: icon, size: size)
    }

    private var toneColor: Color? {
        switch tone {
        case .plain, .muted: nil
        case .success: Theme.success
        case .warning: Theme.warning
        case .destructive: Theme.destructive
        case .agent: Theme.brandPurpleText
        case .lime: Theme.brandSoft
        case .info: Theme.notice
        }
    }

    var body: some View {
        HStack(spacing: size == .sm ? Spacing.xs : Spacing.sm) {
            if let icon {
                Image(systemName: icon).font(.inter(size: size == .lg ? 14 : IconSize.xs, weight: .medium))
                    .foregroundStyle(toneColor ?? (tone == .muted ? Theme.mutedForeground : Theme.foreground))
            } else if let toneColor {
                Circle().fill(toneColor).frame(width: 6, height: 6)
            }
            text
        }
        .font(.inter(size: size == .sm ? 11 : size == .lg ? 14 : 12, weight: .medium))
        .foregroundStyle(tone == .muted ? Theme.mutedForeground : Theme.foreground)
        .lineLimit(1)
        .padding(.horizontal, size == .sm ? Spacing.sm : size == .lg ? 10 : Spacing.md)
        .frame(height: size == .sm ? 18 : size == .lg ? 24 : 22)
        .background(Capsule().fill(Theme.card))
        .decoShadow(.edge, in: Capsule())
        .accessibilityElement(children: .combine)
    }
}

/// web BotTag.svelte: "BOT" next to a webhook's or a channel bot's name, a solid brand-purple pill (px-1.5, py-px,
/// 10 semibold, the background colour as text); a screen reader reads `label`.
struct BotTag: View {
    var label: LocalizedStringKey = "Mensagem enviada por um bot"

    var body: some View {
        Text(verbatim: "BOT")
            .font(.inter(size: 10, weight: .semibold))
            .foregroundStyle(Theme.background)
            .padding(.horizontal, Spacing.sm).padding(.vertical, 1)
            .background(Capsule().fill(Theme.brandPurpleText))
            .accessibilityLabel(Text(label))
    }
}

// MARK: Card and separator (ds.card, ds.separator)

/// web card.ts: bg-card, rounded-surface (16), shadow-edge. Sizes: default p-5, tile p-4, flush p-0.
struct DecoCard: ViewModifier {
    enum Size { case regular, tile, flush }
    var size: Size = .regular

    func body(content: Content) -> some View {
        content
            .padding(size == .regular ? 20 : size == .tile ? 16 : 0)
            .background(RoundedRectangle(cornerRadius: Radius.surface).fill(Theme.card))
            .clipShape(RoundedRectangle(cornerRadius: Radius.surface))
            .decoShadow(.edge, in: RoundedRectangle(cornerRadius: Radius.surface))
    }
}

extension View {
    /// web `<Card>`.
    func decoCard(_ size: DecoCard.Size = .regular) -> some View { modifier(DecoCard(size: size)) }
}

/// web Separator.svelte: a 1 pt line in the border colour, across or down.
struct Separator: View {
    var vertical = false

    var body: some View {
        Rectangle().fill(Theme.border)
            .frame(width: vertical ? 1 : nil, height: vertical ? nil : 1)
            .accessibilityHidden(true)
    }
}

// MARK: Empty state (ds.empty-state)

/// web EmptyState.svelte: an icon in a 40 tile (rounded-xl, muted; error: destructive/10), a title text-sm medium, a
/// description text-sm muted (max-w-xs), the next step as a small button; py-16 for a whole view, py-8 inline.
struct EmptyState<Actions: View>: View {
    enum Size { case page, inline }
    enum Tone { case regular, error }
    let title: Text
    var description: Text?
    var icon: String?
    var size: Size = .page
    var tone: Tone = .regular
    @ViewBuilder var actions: () -> Actions

    var body: some View {
        VStack(spacing: Spacing.xl) {
            if let icon {
                Image(systemName: icon)
                    .font(.inter(size: IconSize.md))
                    .foregroundStyle(tone == .error ? Theme.destructive : Theme.mutedForeground)
                    .frame(width: 40, height: 40)
                    .background(RoundedRectangle(cornerRadius: 12).fill(tone == .error ? Theme.destructive.opacity(0.1) : Theme.muted))
                    .accessibilityHidden(true)
            }
            VStack(spacing: Spacing.xs) {
                title.font(.inter(size: 14, weight: .medium)).foregroundStyle(Theme.foreground)
                if let description { description.font(.inter(size: 14)).foregroundStyle(Theme.mutedForeground) }
            }
            .multilineTextAlignment(.center)
            .frame(maxWidth: 320)
            actions().buttonStyle(.deco).controlSize(.small)
        }
        .padding(.vertical, size == .page ? 64 : 32)
        .padding(.horizontal, Spacing.xl)
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .contain)
    }
}

extension EmptyState where Actions == EmptyView {
    init(title: Text, description: Text? = nil, icon: String? = nil, size: Size = .page, tone: Tone = .regular) {
        self.init(title: title, description: description, icon: icon, size: size, tone: tone) { EmptyView() }
    }
}

// MARK: Collapsible (ds.collapsible)

/// web CollapsibleContent.svelte: the content grows and fades in 200 ms ease-out; the trigger's chevron turns in
/// 300 ms on cubic-bezier(0.23, 1, 0.32, 1). With reduced motion it just appears.
struct DecoDisclosureStyle: DisclosureGroupStyle {
    func makeBody(configuration: Configuration) -> some View { Content(configuration: configuration) }

    private struct Content: View {
        let configuration: DisclosureGroupStyleConfiguration
        @Environment(\.accessibilityReduceMotion) private var reduceMotion

        var body: some View {
            VStack(alignment: .leading, spacing: Spacing.md) {
                Button {
                    withAnimation(reduceMotion ? nil : .easeOut(duration: 0.2)) { configuration.isExpanded.toggle() }
                } label: {
                    HStack {
                        configuration.label.foregroundStyle(Theme.foreground)
                        Spacer()
                        Image(systemName: "chevron.down")
                            .font(.inter(size: IconSize.xs, weight: .semibold))
                            .foregroundStyle(Theme.mutedForeground)
                            .rotationEffect(.degrees(configuration.isExpanded ? 0 : -90))
                            .animation(reduceMotion ? nil : .timingCurve(0.23, 1, 0.32, 1, duration: 0.3), value: configuration.isExpanded)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityValue(configuration.isExpanded ? Text("aberto") : Text("fechado"))
                if configuration.isExpanded {
                    VStack(alignment: .leading, spacing: Spacing.md) { configuration.content }
                        .transition(.opacity.combined(with: .move(edge: .top)))
                }
            }
            .clipped()
        }
    }
}

extension DisclosureGroupStyle where Self == DecoDisclosureStyle {
    /// web `<Collapsible>`.
    static var deco: DecoDisclosureStyle { DecoDisclosureStyle() }
}
