import SwiftUI

/// The web's phone foot bar (PhoneBar.svelte) for a bar the system tab bar can't be: a thread's bar (Doc · Apps · Chat ·
/// Link · Chamada), five direct actions, no menus (deco.chat msgs 3268, 3272, 3279). A hairline on top, the background,
/// the home indicator's inset below. The items are the caller's (`PhoneBarItem`), as the web's bar takes its children.
struct PhoneBar<Items: View>: View {
    @ViewBuilder let items: () -> Items

    var body: some View {
        HStack(spacing: 0) { items() }
            .padding(.top, 2)
            .frame(maxWidth: .infinity)
            .background(Theme.background.ignoresSafeArea(edges: .bottom))
            .overlay(alignment: .top) { Rectangle().fill(Theme.border).frame(height: 1) }
    }
}

/// One item of `PhoneBar` (web PhoneBarItem.svelte): a 24pt icon over its 11pt label. Open: the filled icon, the label
/// in the foreground and the rail's 24×3 bar under it; else the outline icon, muted. The icons are the home tabs'
/// (TabRooms/TabRoomsFill): the web's Untitled UI paths as template images, `image` and `image + "Fill"`.
struct PhoneBarLabel: View {
    let title: LocalizedStringKey
    let image: String
    var active = false

    var body: some View {
        VStack(spacing: 2) {
            // An asset (`image`, `image + "Fill"` when open), else a DecoIcon by name (Mais, Tarefas: no asset).
            if UIImage(named: image) != nil {
                Image(active ? image + "Fill" : image)
                    .resizable().renderingMode(.template)
                    .frame(width: 24, height: 24)
            } else {
                DecoIcon(image, size: 24)
            }
            Text(title).font(.inter(size: 11, weight: .medium)).lineLimit(1)
        }
        .foregroundStyle(active ? Theme.foreground : Theme.mutedForeground)
        .frame(maxWidth: .infinity, minHeight: 56)
        .overlay(alignment: .bottom) {
            // RailPill "selected" on the phone row: 24×3, rounded on top, 2pt above the bar's foot.
            if active {
                UnevenRoundedRectangle(topLeadingRadius: 1.5, topTrailingRadius: 1.5)
                    .fill(Theme.foreground)
                    .frame(width: 24, height: 3)
                    .padding(.bottom, 2)
            }
        }
        .contentShape(Rectangle())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(title))
        .accessibilityAddTraits(active ? .isSelected : [])
    }
}

/// The Escada bar's back slot, leftmost: ‹ over where ← goes (Inbox, Conversas, the room's name), in the foreground,
/// a hairline after it. The visible label is short; VoiceOver hears "Voltar para <lugar>".
struct PhoneBarBack: View {
    let title: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(spacing: 2) {
                DecoIcon("chevron-left", size: 24)
                Text(title).font(.inter(size: 11, weight: .semibold)).lineLimit(1).padding(.horizontal, 4)
            }
            .foregroundStyle(Theme.foreground)
            .frame(maxWidth: .infinity, minHeight: 56)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .overlay(alignment: .trailing) { Rectangle().fill(Theme.border).frame(width: 1).padding(.vertical, 12) }
        .accessibilityLabel(Text("Voltar para \(title)"))
    }
}

/// A `PhoneBar` button: `PhoneBarLabel` with an action. Disabled (web PhoneBarItem `disabled`): it keeps its place,
/// dimmed, so the bar keeps its five items. `spokenLabel` overrides the visible title for VoiceOver and tests
/// (Link reads "Copiar link da thread").
struct PhoneBarItem: View {
    let title: LocalizedStringKey
    let image: String
    var active = false
    var disabled = false
    var spokenLabel: LocalizedStringKey?
    let action: () -> Void

    var body: some View {
        Button(action: action) { PhoneBarLabel(title: title, image: image, active: active) }
            .buttonStyle(.plain)
            .disabled(disabled)
            .opacity(disabled ? 0.4 : 1)
            .accessibilityLabel(Text(spokenLabel ?? title))
            .accessibilityAddTraits(active ? .isSelected : [])
    }
}
