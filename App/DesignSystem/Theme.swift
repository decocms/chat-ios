import SwiftUI
import UIKit

/// The web's tokens (decocms/chat `web/styles/tailwind.css`), light and dark.
enum Theme {
    static let background = dynamic(0xFEFDFB, 0x121212)
    static let card = dynamic(0xFFFFFD, 0x191919)
    static let muted = dynamic(0xF5F4F2, 0x1E1E1E)
    static let mutedForeground = dynamic(0x676664, 0x878787)
    static let border = dynamic(0xEDECEA, 0x252525)
    /// Web --vb-input and secondary-hover: a file card and its icon tile.
    static let input = dynamic(0xE4E3E1, 0x2E2E2E)
    static let secondaryHover = dynamic(0xEDECEA, 0x232323)
    static let foreground = dynamic(0x0A0A09, 0xF2F2F2)
    static let primary = dynamic(0x0A0A09, 0xC4C4C4)
    static let primaryForeground = dynamic(0xFFFFFF, 0x090909)
    static let destructive = Color(hex: 0xDF2225)
    static let brandLime = Color(hex: 0xD0EC1A)
    static let brandGreen = Color(hex: 0x07401A)
    /// The brand green as text: dark on light, lime on dark.
    static let brandGreenText = dynamic(0x07401A, 0xD0EC1A)
    static let highlight = dynamic(0xE6EDFC, 0x1B2A4A)
    /// An agent's tile and name colours by its model (web --vb-agent-*).
    static func agentTile(_ via: String?) -> Color {
        switch AgentKind(via) {
        case .gemini: Color(hex: 0x4F7CF0)
        case .codex: Color(hex: 0x111111)
        case .cursor: Color(hex: 0x2B2B2B)
        case .copilot: Color(hex: 0x6E40C9)
        case .claude: Color(hex: 0xD97757)
        }
    }

    static func agentName(_ via: String?) -> Color {
        switch AgentKind(via) {
        case .gemini: Color(hex: 0x2F5FD6)
        case .claude: dynamic(0xA84A25, 0xE07F55)
        default: foreground
        }
    }

    enum AgentKind {
        case claude, gemini, codex, cursor, copilot
        init(_ via: String?) {
            let v = (via ?? "").lowercased()
            self = v.contains("gemini") ? .gemini : v.contains("codex") || v.contains("gpt") ? .codex
                : v.contains("cursor") ? .cursor : v.contains("copilot") ? .copilot : .claude
        }
    }

    /// News: unread counts, their time, "@" (web `--vb-brand-purple-text`).
    static let unread = dynamic(0x6A58D6, 0xA595FF)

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

/// A person's face: their photo when the room knows a version of it, else their
/// initial on a colour picked from the email (the same person, the same colour).
struct Avatar: View {
    let email: String
    let name: String
    var isAgent = false
    var photoVersion: Double?
    var size: CGFloat = 32
    @State private var photo: UIImage?

    var body: some View {
        ZStack {
            if let photo, !isAgent {
                Image(uiImage: photo).resizable().scaledToFill()
            } else {
                Circle().fill(isAgent ? Theme.brandGreen : Self.color(for: email))
                if isAgent {
                    Text("✻").font(.system(size: size * 0.55, weight: .bold)).foregroundStyle(Theme.brandLime)
                } else {
                    Text(String(name.first ?? "?").uppercased())
                        .font(.system(size: size * 0.45, weight: .semibold)).foregroundStyle(.white)
                }
            }
        }
        .frame(width: size, height: size)
        .clipShape(Circle())
        .accessibilityHidden(true)
        .task(id: photoVersion) {
            guard let photoVersion, !isAgent else { return }
            let path = RemoteImages.avatarPath(email, version: photoVersion)
            photo = RemoteImages.shared.cached(path)
            if photo == nil { photo = await RemoteImages.shared.load(path) }
        }
    }

    private static let palette: [UInt32] = [0x216BF2, 0x6F5FE0, 0x009A41, 0xC56E00, 0xDF2225, 0x0B8A8A, 0xB0398C]

    static func color(for email: String) -> Color {
        let hash = email.unicodeScalars.reduce(UInt32(5381)) { ($0 &* 33) &+ $1.value }
        return Color(hex: palette[Int(hash % UInt32(palette.count))])
    }
}
