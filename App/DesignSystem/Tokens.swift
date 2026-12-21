import CoreText
import SwiftUI
import UIKit

// The web's design tokens beyond colour (decocms/chat `web/styles/tailwind.css` `@theme`), the same values as
// chat-android `core/ui/Tokens.kt`, `designsystem/Theme.kt`, `Elevation.kt` and `Fonts.kt`.

/// ds.spacing: the web's 4 pt grid (`--spacing: .25rem`): 0.5, 1, 1.5, 2, 3, 4, 5, 6, 8.
enum Spacing {
    static let xxs: CGFloat = 2
    static let xs: CGFloat = 4
    static let sm: CGFloat = 6
    static let md: CGFloat = 8
    static let lg: CGFloat = 12
    static let xl: CGFloat = 16
    static let xxl: CGFloat = 20
    static let xxxl: CGFloat = 24
    static let huge: CGFloat = 32
    /// A screen's side margin.
    static let screen = xl
}

/// ds.radius: the web's radii (`--radius-*`, `--vb-studio-*-radius`).
enum Radius {
    /// rounded-xs: a tooltip, a tag.
    static let xs: CGFloat = 4
    /// --radius-sm: a chip's inner parts.
    static let sm: CGFloat = 6
    /// --radius-md: a skeleton block, a small tile.
    static let md: CGFloat = 8
    /// --radius-control: a field, a menu.
    static let control: CGFloat = 10
    /// --radius-xl: a card in a message, a dialog.
    static let card: CGFloat = 14
    /// --radius-surface: a card, a sheet, a panel.
    static let surface: CGFloat = 16
}

/// ds.icons: the web's icon sizes (size-3…6).
enum IconSize {
    static let xs: CGFloat = 12
    static let sm: CGFloat = 16
    static let md: CGFloat = 20
    static let lg: CGFloat = 24
}

// MARK: Typography

/// ds.fonts: Inter (sans) and CommitMono (mono), the web's `public/fonts/studio` files, registered for the app's
/// process at launch. CoreText reads the web's woff2 as they are. A font that does not register falls back to the
/// system's (Font.custom does).
enum DecoFonts {
    static let sans = "InterVariable"
    static let mono = "CommitMonoV143-ExtraLight_400-Regular"

    static func register() {
        let urls = Bundle.main.urls(forResourcesWithExtension: "woff2", subdirectory: nil) ?? []
        guard !urls.isEmpty else { return }
        CTFontManagerRegisterFontURLs(urls as CFArray, .process, true, nil)
        // The system bars' titles in Inter too (UIKit draws them).
        if let title = UIFont(name: "InterVariable-SemiBold", size: 17), let large = UIFont(name: "InterVariable-SemiBold", size: 31) {
            let bar = UINavigationBar.appearance()
            bar.titleTextAttributes = [.font: title]
            bar.largeTitleTextAttributes = [.font: large]
        }
    }
}

/// ds.typography: the web's scale on a phone (text-xs 12, sm 14, base 15, lg 17, xl 20, 2xl 24, 3xl 31), with tracking
/// 0, for each of the app's text styles. Sizes follow Dynamic Type from there (`relativeTo`).
enum DecoType {
    static func size(_ style: Font.TextStyle) -> CGFloat {
        switch style {
        case .largeTitle: 31   // text-3xl
        case .title: 28
        case .title2: 24       // text-2xl
        case .title3: 20       // text-xl: a screen's title
        case .headline: 17     // text-lg: a pane's title, a message's author
        case .body: 17         // a message on a phone
        case .callout: 15      // text-base
        case .subheadline: 15  // text-base: body text in panes and sheets
        case .footnote: 13     // a preview, a secondary line
        case .caption: 12      // text-xs: meta, badges
        case .caption2: 11     // text-2xs: time, footers
        @unknown default: 15
        }
    }
}

extension Font {
    /// The web's sans (Inter) at a text style's size on the web's scale; `.monospaced` is the web's mono.
    static func inter(_ style: Font.TextStyle, design: Font.Design = .default) -> Font {
        let font = Font.custom(design == .monospaced ? DecoFonts.mono : DecoFonts.sans, size: DecoType.size(style), relativeTo: style)
        return style == .headline ? font.weight(.semibold) : font
    }

    /// The web's sans (Inter) at a fixed size; `.monospaced` is the web's mono (CommitMono).
    static func inter(size: CGFloat, weight: Font.Weight = .regular, design: Font.Design = .default) -> Font {
        Font.custom(design == .monospaced ? DecoFonts.mono : DecoFonts.sans, size: size).weight(weight)
    }
}

// MARK: Elevation

/// ds.elevation: the web's shadows (`--vb-shadow-*`, light in `:root`, dark in `[data-theme="dark"]`), layer by layer.
/// A ring layer (a 1 px spread with no blur) is drawn as a hairline stroke; SwiftUI shadows have no spread.
enum Elevation: CaseIterable {
    case xs, sm, md, lg, edge, edgeRaised, soft, lift, glass

    struct Layer {
        let y: CGFloat
        let blur: CGFloat
        let alpha: Double
    }

    /// The drops (the ring aside), light.
    var light: [Layer] {
        switch self {
        case .xs: [.init(y: 1, blur: 2, alpha: 0.03)]
        case .sm: [.init(y: 2, blur: 4, alpha: 0.04), .init(y: 1, blur: 2, alpha: 0.02)]
        case .md: [.init(y: 4, blur: 12, alpha: 0.06), .init(y: 2, blur: 4, alpha: 0.04)]
        case .lg: [.init(y: 8, blur: 32, alpha: 0.08), .init(y: 4, blur: 12, alpha: 0.06)]
        case .edge: [.init(y: 1, blur: 2, alpha: 0.05)]
        case .edgeRaised: [.init(y: 1, blur: 2, alpha: 0.05), .init(y: 4, blur: 12, alpha: 0.06)]
        case .soft: [.init(y: 1, blur: 2, alpha: 0.03), .init(y: 8, blur: 24, alpha: 0.06)]
        case .lift: [.init(y: 1, blur: 2, alpha: 0.05), .init(y: 4, blur: 12, alpha: 0.06)]
        case .glass: [.init(y: 2, blur: 6, alpha: 0.03), .init(y: 24, blur: 64, alpha: 0.10)]
        }
    }

    /// The drops, dark: deeper.
    var dark: [Layer] {
        switch self {
        case .edge: [.init(y: 2, blur: 2, alpha: 0.10), .init(y: 4, blur: 4, alpha: 0.10), .init(y: 8, blur: 8, alpha: 0.10)]
        case .edgeRaised: [.init(y: 4, blur: 8, alpha: 0.15), .init(y: 16, blur: 32, alpha: 0.25)]
        case .soft: [.init(y: 8, blur: 24, alpha: 0.25)]
        case .lift: [.init(y: 4, blur: 12, alpha: 0.20)]
        case .glass: [.init(y: 24, blur: 64, alpha: 0.40)]
        default: light
        }
    }

    /// The edge ring (`--vb-edge-ring`): black at 11 % in light, the border token in dark; nil for a plain drop.
    var hasRing: Bool { ![.xs, .sm, .md, .lg].contains(self) }
}

private struct DecoShadow<S: InsettableShape>: ViewModifier {
    let level: Elevation
    let shape: S
    let fill: Color
    @Environment(\.colorScheme) private var scheme

    func body(content: Content) -> some View {
        let dark = scheme == .dark
        let layers = dark ? level.dark : level.light
        content
            .overlay {
                if level.hasRing {
                    shape.strokeBorder(dark ? Theme.border : Color.black.opacity(0.11), lineWidth: 1)
                }
            }
            .background {
                ZStack {
                    // CSS blur is twice SwiftUI's radius.
                    ForEach(Array(layers.enumerated()), id: \.offset) { _, layer in
                        shape.fill(fill)
                            .shadow(color: .black.opacity(layer.alpha), radius: layer.blur / 2, x: 0, y: layer.y)
                    }
                }
            }
    }
}

extension View {
    /// Draws the web's shadow `level` behind the view, in `shape` (the view's own corners) filled with `fill` (the
    /// surface the view sits on; a shadow needs an opaque shape to fall from).
    func decoShadow(_ level: Elevation, in shape: some InsettableShape = RoundedRectangle(cornerRadius: Radius.surface),
                    fill: Color = Theme.card) -> some View {
        modifier(DecoShadow(level: level, shape: shape, fill: fill))
    }
}
