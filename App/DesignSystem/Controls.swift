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

/// web FilterChip.svelte: a list's filter pill (the home's Todas / Não lidas, a list's pills under its top bar): on, the
/// accent's tint behind the accent; off, muted. A number after the label when there is one. 36 pt high inside a 44 pt
/// hit area (Apple's 44 pt touch target; web FilterChip's phone size, decocms/chat#1574, Gimenes df22340d msg 4924).
struct FilterChip: View {
    let label: Text
    var count: Int? = nil
    let on: Bool
    let select: () -> Void

    var body: some View {
        Button(action: select) {
            HStack(spacing: 5) {
                label
                if let count { Text("\(count)").monospacedDigit() }
            }
            .font(.inter(size: 15, weight: on ? .semibold : .medium))
            .padding(.horizontal, 14).frame(height: 36)
            .background(Capsule().fill(on ? Theme.unread.opacity(0.16) : Theme.muted))
            .foregroundStyle(on ? Theme.unread : Theme.mutedForeground)
            .padding(.vertical, 4)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(on ? .isSelected : [])
    }
}

/// web list-pills/ListPills.svelte (decocms/chat#1564, version B): the row of pills under a list's top bar, each a
/// FilterChip as wide as its label and its number, scrolling sideways when it does not fit. One pill is chosen; a
/// number of 0 is no number.
struct ListPillsRow<ID: Hashable>: View {
    struct Pill: Identifiable {
        let id: ID
        let label: LocalizedStringKey
        var count: Int? = nil
        var a11y: String
    }

    let pills: [Pill]
    let active: ID
    let pick: (ID) -> Void

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(pills) { pill in
                    FilterChip(label: Text(pill.label), count: (pill.count ?? 0) > 0 ? pill.count : nil, on: active == pill.id) {
                        if pill.id != active { pick(pill.id) }
                    }
                    .accessibilityIdentifier(pill.a11y)
                }
            }
        }
    }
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
                        DecoIcon("chevron-down", size: IconSize.xs)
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

// MARK: Input, textarea, label (ds.input, ds.textarea, ds.label)

/// web input.ts / Textarea.svelte: the field on `--vb-studio-input-background` (card in light, input in dark) with
/// shadow-edge, corners of 10; one line 36 tall with px-3, several lines min-h-16 with px-3 py-2; 16 pt text on a
/// touch screen (pointer-coarse:text-[16px]); invalid: destructive/10 with a 1 pt destructive inset.
struct DecoInput: ViewModifier {
    var multiline = false
    var invalid = false
    @Environment(\.colorScheme) private var scheme
    @Environment(\.isEnabled) private var enabled

    func body(content: Content) -> some View {
        let fill = invalid ? Theme.destructive.opacity(0.1) : scheme == .dark ? Theme.input : Theme.card
        content
            .font(.inter(size: 16))
            .foregroundStyle(enabled ? Theme.foreground : Theme.subtleForeground)
            .tint(Theme.foreground)
            .padding(.horizontal, Spacing.lg)
            .padding(.vertical, multiline ? Spacing.md : Spacing.xs)
            .frame(minHeight: multiline ? 64 : 36, alignment: multiline ? .topLeading : .leading)
            .background(RoundedRectangle(cornerRadius: Radius.control).fill(fill))
            .decoShadow(.edge, in: RoundedRectangle(cornerRadius: Radius.control), fill: fill)
            .overlay {
                if invalid { RoundedRectangle(cornerRadius: Radius.control).strokeBorder(Theme.destructive, lineWidth: 1) }
            }
    }
}

extension View {
    /// web `<Input>`; `multiline`: web `<Textarea>`.
    func decoInput(multiline: Bool = false, invalid: Bool = false) -> some View {
        modifier(DecoInput(multiline: multiline, invalid: invalid))
    }
}

/// web `<Label>` above its field (text-sm medium, space-y-1.5 / gap-2), not floating and not beside it.
struct LabeledField<Field: View>: View {
    let label: Text
    @ViewBuilder var field: () -> Field

    init(_ label: Text, @ViewBuilder field: @escaping () -> Field) { self.label = label; self.field = field }
    init(_ key: LocalizedStringKey, @ViewBuilder field: @escaping () -> Field) { self.init(Text(key), field: field) }

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.sm) {
            label.font(.inter(size: 14, weight: .medium)).foregroundStyle(Theme.foreground)
            field()
        }
    }
}

// MARK: Checkbox and radio (ds.checkbox, ds.radio-group)

/// web Checkbox.svelte: 16, rounded-[4px], a 1.5 pt `input` line; checked fills `primary` and draws the tick in
/// `primary-foreground`.
struct CheckboxMark: View {
    let checked: Bool
    var size: CGFloat = 16

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 4).fill(checked ? Theme.primary : Theme.card)
            if checked {
                Path { p in
                    p.move(to: CGPoint(x: size * 0.25, y: size * 0.52))
                    p.addLine(to: CGPoint(x: size * 0.43, y: size * 0.7))
                    p.addLine(to: CGPoint(x: size * 0.76, y: size * 0.32))
                }
                .stroke(Theme.primaryForeground, style: StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round))
            } else {
                RoundedRectangle(cornerRadius: 4).strokeBorder(Theme.input, lineWidth: 1.5)
            }
        }
        .frame(width: size, height: size)
        .animation(.easeOut(duration: 0.2), value: checked)
        .accessibilityHidden(true)
    }
}

/// web RadioGroupItem.svelte: 16 round with the same line; checked fills `primary` with a 6 pt `primary-foreground`
/// dot.
struct RadioMark: View {
    let checked: Bool

    var body: some View {
        ZStack {
            Circle().fill(checked ? Theme.primary : Theme.card)
            if checked { Circle().fill(Theme.primaryForeground).frame(width: 6, height: 6) }
            else { Circle().strokeBorder(Theme.input, lineWidth: 1.5) }
        }
        .frame(width: 16, height: 16)
        .animation(.timingCurve(0.34, 1.56, 0.64, 1, duration: 0.2), value: checked)
        .accessibilityHidden(true)
    }
}

/// `Toggle(...).toggleStyle(.checkbox)`: web `<Checkbox>` with its label beside it (gap-2).
struct CheckboxToggleStyle: ToggleStyle {
    func makeBody(configuration: Configuration) -> some View {
        Button { configuration.isOn.toggle() } label: {
            HStack(spacing: Spacing.md) {
                CheckboxMark(checked: configuration.isOn)
                configuration.label
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(configuration.isOn ? [.isSelected] : [])
    }
}

extension ToggleStyle where Self == CheckboxToggleStyle {
    static var checkbox: CheckboxToggleStyle { CheckboxToggleStyle() }
}

/// web `<RadioGroup>`: one choice among options, each a radio and its label (gap-3 between them).
struct RadioGroup<Value: Hashable>: View {
    @Binding var selection: Value
    let options: [(value: Value, label: Text)]

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.lg) {
            ForEach(options.indices, id: \.self) { i in
                let option = options[i]
                Button { selection = option.value } label: {
                    HStack(alignment: .firstTextBaseline, spacing: Spacing.md) {
                        RadioMark(checked: selection == option.value).alignmentGuide(.firstTextBaseline) { $0[VerticalAlignment.center] + 4 }
                        option.label.font(.inter(size: 14)).foregroundStyle(Theme.foreground).multilineTextAlignment(.leading)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(selection == option.value ? [.isSelected] : [])
            }
        }
    }
}

// MARK: Slider (ds.slider)

/// web Slider.svelte: a 4 pt `muted` track, the `primary` range, a white 16 thumb with shadow-edge that grows to 110 %
/// while held. VoiceOver reads and adjusts it as a system slider.
struct DecoSlider: View {
    @Binding var value: Double
    var range: ClosedRange<Double> = 0 ... 1
    var step: Double?
    var onEditingChanged: (Bool) -> Void = { _ in }
    @State private var dragging = false
    @Environment(\.isEnabled) private var enabled

    var body: some View {
        GeometryReader { geo in
            let width = geo.size.width
            let span = range.upperBound - range.lowerBound
            let fraction = span > 0 ? min(max((value - range.lowerBound) / span, 0), 1) : 0
            let x = CGFloat(fraction) * max(width - 16, 0)
            ZStack(alignment: .leading) {
                Capsule().fill(Theme.muted).frame(height: 4)
                Capsule().fill(Theme.primary).frame(width: x + 8, height: 4)
                Circle().fill(Color.white).frame(width: 16, height: 16)
                    .decoShadow(.edge, in: Circle(), fill: .white)
                    .scaleEffect(dragging ? 1.1 : 1)
                    .offset(x: x)
            }
            .frame(maxHeight: .infinity)
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 0)
                .onChanged { drag in
                    if !dragging { dragging = true; onEditingChanged(true) }
                    let f = min(max((drag.location.x - 8) / max(width - 16, 1), 0), 1)
                    var next = range.lowerBound + Double(f) * span
                    if let step, step > 0 { next = (next / step).rounded() * step }
                    value = next
                }
                .onEnded { _ in dragging = false; onEditingChanged(false) })
        }
        .frame(height: 24)
        .opacity(enabled ? 1 : 0.5)
        .animation(.easeOut(duration: 0.15), value: dragging)
        .accessibilityRepresentation { Slider(value: $value, in: range) }
    }
}

// MARK: Hover card (ds.hover-card)

/// web HoverCard.svelte / TapTooltip.svelte on a touch screen: a tap on the trigger opens the details on a surface
/// beside it (w-64, px-3 py-2.5, text-sm), a tap outside closes it. The trigger keeps its own label for VoiceOver.
struct HoverCard<Trigger: View, Content: View>: View {
    let label: Text
    @ViewBuilder var trigger: () -> Trigger
    @ViewBuilder var content: () -> Content
    @State private var open = false

    var body: some View {
        Button { open.toggle() } label: { trigger() }
            .buttonStyle(.plain)
            .accessibilityLabel(label)
            .popover(isPresented: $open, arrowEdge: .top) {
                VStack(alignment: .leading, spacing: Spacing.md) { content() }
                    .font(.inter(size: 14))
                    .foregroundStyle(Theme.foreground)
                    .padding(.horizontal, Spacing.lg).padding(.vertical, 10)
                    .frame(width: 256, alignment: .leading)
                    .presentationCompactAdaptation(.popover)
            }
    }
}

// MARK: Command (ds.command)

/// web CommandInput.svelte (variant underline): the magnifier and the field, h-10 px-3, a border under it.
struct CommandInput: View {
    let placeholder: LocalizedStringKey
    @Binding var text: String

    var body: some View {
        HStack(spacing: Spacing.md) {
            DecoIcon("search-md", size: 16).font(.inter(size: IconSize.sm)).foregroundStyle(Theme.mutedForeground)
                .accessibilityHidden(true)
            TextField(placeholder, text: $text)
                .font(.inter(size: 16))
                .textInputAutocapitalization(.never).autocorrectionDisabled()
        }
        .padding(.horizontal, Spacing.lg)
        .frame(height: 40)
        .overlay(alignment: .bottom) { Separator() }
    }
}

/// web command.ts commandItemVariants: a row min-h-8 (lg: min-h-11, gap-3, rounded-lg, px-2.5 py-2), text-sm, muted
/// icons, accent while pressed.
struct CommandItemStyle: ButtonStyle {
    var large = true

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.inter(size: 14))
            .foregroundStyle(Theme.foreground)
            .frame(maxWidth: .infinity, minHeight: large ? 44 : 32, alignment: .leading)
            .padding(.horizontal, large ? 10 : Spacing.md).padding(.vertical, large ? Spacing.md : Spacing.sm)
            .background(RoundedRectangle(cornerRadius: large ? Radius.md : Radius.sm).fill(configuration.isPressed ? Theme.accent : .clear))
            .contentShape(Rectangle())
    }
}

extension ButtonStyle where Self == CommandItemStyle {
    /// web `<CommandItem size="lg">`.
    static var commandItem: CommandItemStyle { CommandItemStyle() }
}

/// web CommandEmpty.svelte: px-4 py-4, centred, text-sm muted.
struct CommandEmpty: View {
    let text: LocalizedStringKey

    var body: some View {
        Text(text).font(.inter(size: 14)).foregroundStyle(Theme.mutedForeground)
            .multilineTextAlignment(.center).frame(maxWidth: .infinity).padding(Spacing.xl)
    }
}
