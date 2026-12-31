import SwiftUI
import UIKit

/// The web's tokens (decocms/chat `web/styles/tailwind.css`), light and dark.
enum Theme {
    static let background = dynamic(0xFEFDFB, 0x101010)
    static let card = dynamic(0xFFFFFD, 0x181818)
    static let muted = dynamic(0xF5F4F2, 0x1D1D1D)
    static let mutedForeground = dynamic(0x676664, 0x868686)
    /// Web --vb-subtle-foreground (#a4a3a1; dark oklch(50% 0 0)): the › between the room and the thread in the bar.
    static let subtleForeground = dynamic(0xA4A3A1, 0x636363)
    static let border = dynamic(0xEDECEA, 0x242424)
    /// Web --vb-input and secondary-hover: a file card and its icon tile.
    static let input = dynamic(0xE4E3E1, 0x292929)
    static let secondaryHover = dynamic(0xEDECEA, 0x2E2E2E)
    static let foreground = dynamic(0x0A0A09, 0xF2F2F2)
    static let primary = dynamic(0x0A0A09, 0xC4C4C4)
    static let primaryForeground = dynamic(0xFFFFFF, 0x090909)
    /// Dark: #f2524f, the warnings standard's destructive text tone (ds-aviso): #ee3533 on the dark background read
    /// too dim at caption size.
    static let destructive = dynamic(0xDF2225, 0xF2524F)
    /// The web's dark success (#006a1e) is a fill; as text or an icon on this background it's 2.8:1, so the light one stays.
    static let success = Color(hex: 0x009A41)
    static let warning = dynamic(0xC56E00, 0xC87B00)
    static let notice = dynamic(0x216BF2, 0x66ABE5)
    static let link = dynamic(0x216BF2, 0x739EFF)
    /// Your own name in a message, a poll's bars.
    static let special = dynamic(0x6F5FE0, 0x816BD8)
    static let brandLime = Color(hex: 0xD0EC1A)
    /// Web --vb-brand-soft (light) / --vb-brand (dark): the lime badge's dot.
    static let brandSoft = dynamic(0x8CAA25, 0xD0EC1A)
    static let brandGreen = Color(hex: 0x07401A)
    /// The brand green as text: dark on light, lime on dark.
    static let brandGreenText = dynamic(0x07401A, 0xD0EC1A)
    static let highlight = dynamic(0xE6EDFC, 0x263866)
    /// Web --vb-popover: menus, popovers.
    static let popover = dynamic(0xFFFFFD, 0x1B1B1B)
    /// Web --vb-accent (= --vb-secondary): a chosen segment, a pressed row, a chosen chip.
    static let accent = dynamic(0xF5F4F2, 0x242424)
    static let secondary = accent
    /// Web --vb-sidebar: the rail and the threads sidebar.
    static let sidebar = dynamic(0xFAF9F7, 0x0C0C0C)
    /// Web --vb-ring: the focus ring.
    static let ring = dynamic(0x0A0A09, 0xC4C4C4)
    /// Web --vb-primary-hover: a pressed primary button.
    static let primaryHover = dynamic(0x2A2A28, 0xABABAB)
    /// Web --vb-hairline: a 1 px line over any surface.
    static let hairline = dynamicAlpha(0x000000, 0.06, 0xFFFFFF, 0.10)
    /// Web --vb-scrim: under a sheet or a dialog.
    static let scrim = dynamicAlpha(0x000000, 0.18, 0x000000, 0.40)
    /// Web --vb-glass / --vb-glass-raised / --vb-glass-rim: a floating bar over content.
    static let glass = dynamicAlpha(0xFFFFFF, 0.86, 0x1C1C1C, 0.72)
    static let glassRaised = dynamicAlpha(0xFFFFFF, 0.70, 0x2A2A2A, 0.60)
    static let glassRim = dynamicAlpha(0xFFFFFF, 0.90, 0xFFFFFF, 0.08)
    /// Web --vb-success as a fill (a dot, a badge's tone): the dark theme's own green.
    static let successFill = dynamic(0x009A41, 0x006A1E)
    /// An agent's tile and name colours by its model (web --vb-agent-*).
    static func agentTile(_ via: String?) -> Color {
        switch AgentKind(via) {
        case .gemini: Color(hex: 0x4F7CF0)
        case .codex: dynamic(0x111111, 0xECECEC)
        case .cursor: dynamic(0x2B2B2B, 0xD9D9D9)
        case .copilot: Color(hex: 0x6E40C9)
        case .opencode: dynamic(0x211E1E, 0xF1ECEC)
        case .claude: dynamic(0xD97757, 0xE07F55)
        }
    }

    /// The glyph on an agent's tile, by the model or client it runs on (web lib/components/agent.ts AGENT_MARKS): text
    /// glyphs, not brand logos.
    static func agentMark(_ via: String?) -> String {
        switch AgentKind(via) {
        case .claude: "✻"
        case .codex: "◎"
        case .gemini: "✦"
        case .cursor: "▲"
        case .copilot: "◉"
        case .opencode: "▣"
        }
    }

    /// The glyph on that tile.
    static func agentGlyph(_ via: String?) -> Color {
        switch AgentKind(via) {
        case .codex, .cursor: dynamic(0xFFFFFF, 0x111111)
        case .opencode: dynamic(0xFFFFFF, 0x211E1E)
        default: .white
        }
    }

    static func agentName(_ via: String?) -> Color {
        switch AgentKind(via) {
        case .gemini: dynamic(0x2F5FD6, 0x7C9EF5)
        case .claude: dynamic(0xA84A25, 0xE07F55)
        default: foreground
        }
    }

    enum AgentKind {
        case claude, gemini, codex, cursor, copilot, opencode
        /// web agent.ts agentProvider: its kind, or the model or client it reported; unknown names keep Claude.
        init(_ via: String?) {
            let v = via ?? ""
            self = v.contains(/(?i)codex|gpt|openai|\bo[1-9]\b/) ? .codex
                : v.contains(/(?i)gemini|antigravity|^agy$/) ? .gemini
                : v.contains(/(?i)cursor/) ? .cursor
                : v.contains(/(?i)copilot/) ? .copilot
                : v.contains(/(?i)opencode/) ? .opencode : .claude
        }
    }

    /// A room's backdrop behind the bubbles (WhatsApp's wallpaper, without its doodles): a warm paper, near black at night.
    static let wallpaper = dynamic(0xF4F1EA, 0x0B0B0B)
    /// Others' bubbles, and yours in the accent's tint.
    static let bubble = dynamic(0xFFFFFF, 0x1F1F1F)
    static let bubbleMine = dynamic(0xE7E2FB, 0x2D2752)

    /// A person's name colour in a room's bubbles, the same for them everywhere (WhatsApp's group names).
    static func person(_ email: String) -> Color {
        let all = [dynamic(0x1F7A4D, 0x5FCB8E), dynamic(0x2563B5, 0x6FA8F0), dynamic(0xB4432F, 0xF08A6F),
                   dynamic(0x8A3FB8, 0xC28AF0), dynamic(0xA16207, 0xE6B34D), dynamic(0x0E7490, 0x4FC7DE),
                   dynamic(0xBE185D, 0xF07AAE)]
        return all[email.unicodeScalars.reduce(0) { ($0 &* 31 &+ Int($1.value)) & 0xFFFF } % all.count]
    }

    /// An app link's chip (web AppLinkChip.svelte `bg-brand-purple/15 text-brand-purple-text`; --vb-brand-purple is
    /// #a595ff in both themes).
    static let brandPurpleChip = Color(hex: 0xA595FF).opacity(0.15)
    static let brandPurpleText = dynamic(0x6A58D6, 0xA595FF)
    /// Web --vb-brand-lime-text (ds.color `brand-lime-text`): lime as text, a thread card's "N novas"
    /// (room-sidebar.thread-card-news). A dark green on light (#4a6b00, 6.19:1 on white), the brand lime on dark.
    static let brandLimeText = dynamic(0x4A6B00, 0xD0EC1A)

    /// News: unread counts, their time, "@" (web `--vb-brand-purple-text`).
    static let unread = dynamic(0x6A58D6, 0xA595FF)

    private static func dynamicAlpha(_ light: UInt32, _ lightAlpha: CGFloat, _ dark: UInt32, _ darkAlpha: CGFloat) -> Color {
        Color(UIColor { $0.userInterfaceStyle == .dark ? UIColor(hex: dark).withAlphaComponent(darkAlpha)
            : UIColor(hex: light).withAlphaComponent(lightAlpha) })
    }

    private static func dynamic(_ light: UInt32, _ dark: UInt32) -> Color {
        Color(UIColor { $0.userInterfaceStyle == .dark ? UIColor(hex: dark) : UIColor(hex: light) })
    }
}

extension UIColor {
    convenience init(hex: UInt32) {
        self.init(red: CGFloat((hex >> 16) & 0xFF) / 255, green: CGFloat((hex >> 8) & 0xFF) / 255,
                  blue: CGFloat(hex & 0xFF) / 255, alpha: 1)
    }
}

extension Color {
    init(hex: UInt32) { self.init(uiColor: UIColor(hex: hex)) }
}

/// The deco.chat mark used by the official channel and author.
struct OfficialChatFace: View {
    let size: CGFloat

    var body: some View {
        Image("Mark").resizable().scaledToFit()
            .frame(width: size, height: size)
            .clipShape(RoundedRectangle(cornerRadius: size * 0.24))
            .accessibilityHidden(true)
    }
}

/// A person's face: their photo when the room knows a version of it, else the face their email draws (ds.avatar).
struct Avatar: View {
    let email: String
    let name: String
    var photoVersion: Double?
    var size: CGFloat = 32
    /// web AvatarTile `selected`: a 2 pt ring in the foreground colour.
    var selected = false
    @State private var photo: UIImage?

    var body: some View {
        ZStack {
            if let photo {
                Image(uiImage: photo).resizable().scaledToFill()
            } else {
                let face = Generated.Face(email)
                Canvas { context, size in face.draw(&context, size: size) }
            }
        }
        .frame(width: size, height: size)
        .clipShape(Circle())
        // web AvatarTile: a hairline keeps a white picture from dissolving into the page.
        .overlay { if photo != nil { Circle().strokeBorder(Theme.hairline, lineWidth: 1) } }
        .overlay { if selected { Circle().strokeBorder(Theme.foreground, lineWidth: 2) } }
        .accessibilityHidden(true)
        // Again when the app is back and the failures are forgotten (RemoteImages.retryFailed).
        .task(id: "\(photoVersion ?? -1)|\(RemoteImages.shared.generation)") {
            guard let photoVersion else { return }
            let path = RemoteImages.avatarPath(email, version: photoVersion)
            photo = RemoteImages.shared.cached(path)
            if photo == nil { photo = await RemoteImages.shared.load(path) }
        }
    }
}
