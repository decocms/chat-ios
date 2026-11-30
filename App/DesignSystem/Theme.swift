import SwiftUI
import UIKit

/// The web's tokens (decocms/chat `web/styles/tailwind.css`), light and dark.
enum Theme {
    static let background = dynamic(0xFEFDFB, 0x121212)
    static let card = dynamic(0xFFFFFD, 0x191919)
    static let muted = dynamic(0xF5F4F2, 0x1E1E1E)
    static let mutedForeground = dynamic(0x676664, 0x878787)
    static let border = dynamic(0xEDECEA, 0x252525)
    static let foreground = dynamic(0x0A0A09, 0xF2F2F2)
    static let primary = dynamic(0x0A0A09, 0xC4C4C4)
    static let primaryForeground = dynamic(0xFFFFFF, 0x090909)
    static let destructive = Color(hex: 0xDF2225)
    static let brandLime = Color(hex: 0xD0EC1A)
    static let brandGreen = Color(hex: 0x07401A)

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

/// A person's face: their initial on a colour picked from the email, so the same
/// person always gets the same colour. ponytail: photos (`/api/avatar/<email>`) next.
struct Avatar: View {
    let email: String
    let name: String
    var isAgent = false
    var size: CGFloat = 32

    var body: some View {
        ZStack {
            Circle().fill(isAgent ? Theme.brandGreen : Self.color(for: email))
            if isAgent {
                Image(systemName: "sparkle").font(.system(size: size * 0.45, weight: .bold))
                    .foregroundStyle(Theme.brandLime)
            } else {
                Text(String(name.first ?? "?").uppercased())
                    .font(.system(size: size * 0.45, weight: .semibold)).foregroundStyle(.white)
            }
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }

    private static let palette: [UInt32] = [0x216BF2, 0x6F5FE0, 0x009A41, 0xC56E00, 0xDF2225, 0x0B8A8A, 0xB0398C]

    static func color(for email: String) -> Color {
        let hash = email.unicodeScalars.reduce(UInt32(5381)) { ($0 &* 33) &+ $1.value }
        return Color(hex: palette[Int(hash % UInt32(palette.count))])
    }
}
