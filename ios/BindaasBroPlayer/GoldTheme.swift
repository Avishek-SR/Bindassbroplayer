import SwiftUI

extension Color {
    init(hex: UInt32, alpha: Double = 1.0) {
        let r = Double((hex >> 16) & 0xFF) / 255.0
        let g = Double((hex >> 8) & 0xFF) / 255.0
        let b = Double(hex & 0xFF) / 255.0
        self.init(.sRGB, red: r, green: g, blue: b, opacity: alpha)
    }
}

enum GoldPalette {
    static let obsidianBg = Color(hex: 0x050407)
    static let obsidianDeep = Color(hex: 0x0B090E)
    static let obsidianPanel = Color(hex: 0x120F0A)
    static let obsidianSidebar = Color(hex: 0x0F0C08)
    static let obsidianCard = Color(hex: 0x19140B)
    static let obsidianCardAlt = Color(hex: 0x241C0E)

    static let goldBright = Color(hex: 0xFFE89E)
    static let goldHighlight = Color(hex: 0xFFD257)
    static let goldPrimary = Color(hex: 0xD9B23B)
    static let goldRich = Color(hex: 0xB5891E)
    static let goldDark = Color(hex: 0x75550D)
    static let goldHairline = Color(hex: 0x3A2D15)

    static let textGoldLight = Color(hex: 0xFBF3D5)
    static let textPrimary = Color(hex: 0xF8F4E8)
    static let textMuted = Color(hex: 0xAEA082)
    static let textOnGold = Color(hex: 0x120C03)

    static let liveGreen = Color(hex: 0x22C55E)
    static let errorRose = Color(hex: 0xF43F5E)
    static let amberWarn = Color(hex: 0xF59E0B)

    static let obsidianAmbient = RadialGradient(
        colors: [
            Color(hex: 0x34240B),
            Color(hex: 0x171108),
            Color(hex: 0x090709),
            Color(hex: 0x050407)
        ],
        center: UnitPoint(x: 0.56, y: 0.40),
        startRadius: 20,
        endRadius: 680
    )

    static let obsidianGlass = LinearGradient(
        colors: [
            Color(hex: 0x1C160B, alpha: 0.94),
            Color(hex: 0x110E08, alpha: 0.96),
            Color(hex: 0x0B0906, alpha: 0.98)
        ],
        startPoint: .top,
        endPoint: .bottom
    )

    static let goldMetallic = LinearGradient(
        colors: [goldBright, goldHighlight, goldPrimary, goldRich, goldBright],
        startPoint: .topLeading,
        endPoint: .bottomTrailing
    )

    static let goldHeroTile = LinearGradient(
        colors: [Color(hex: 0x3A290B), Color(hex: 0x201707), Color(hex: 0x110D05)],
        startPoint: .topLeading,
        endPoint: .bottomTrailing
    )

    static let goldTile = LinearGradient(
        colors: [Color(hex: 0x231A0B), Color(hex: 0x140F07)],
        startPoint: .topLeading,
        endPoint: .bottomTrailing
    )

    static let goldSelectedPill = LinearGradient(
        colors: [goldBright, goldHighlight, goldPrimary],
        startPoint: .leading,
        endPoint: .trailing
    )

    static let glassicoPanel = LinearGradient(
        colors: [
            Color(hex: 0x241C0F, alpha: 0.85),
            Color(hex: 0x140F09, alpha: 0.90),
            Color(hex: 0x0B0906, alpha: 0.94)
        ],
        startPoint: .top,
        endPoint: .bottom
    )

    static let glassicoCard = LinearGradient(
        colors: [
            Color(hex: 0x2A2011, alpha: 0.78),
            Color(hex: 0x16110A, alpha: 0.84),
            Color(hex: 0x0E0B07, alpha: 0.90)
        ],
        startPoint: .topLeading,
        endPoint: .bottomTrailing
    )

    static let glassicoFocusCard = LinearGradient(
        colors: [
            Color(hex: 0x483412, alpha: 0.88),
            Color(hex: 0x281D0B, alpha: 0.92),
            Color(hex: 0x150F06, alpha: 0.95)
        ],
        startPoint: .topLeading,
        endPoint: .bottomTrailing
    )

    static let glassicoBorder = LinearGradient(
        colors: [
            Color(hex: 0xFFE89E, alpha: 0.44),
            Color(hex: 0xD9B23B, alpha: 0.22),
            Color(hex: 0xD9B23B, alpha: 0.10)
        ],
        startPoint: .top,
        endPoint: .bottom
    )

    static let cardScrimBottom = LinearGradient(
        colors: [
            .clear,
            Color(hex: 0x080604, alpha: 0.60),
            Color(hex: 0x0D0A05, alpha: 0.95)
        ],
        startPoint: .top,
        endPoint: .bottom
    )
}

struct GoldCardStyle: ViewModifier {
    var cornerRadius: CGFloat = 14
    var background: LinearGradient = GoldPalette.goldTile
    var borderColor: Color = GoldPalette.goldPrimary.opacity(0.36)
    var borderWidth: CGFloat = 1

    func body(content: Content) -> some View {
        content
            .background(background)
            .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .stroke(borderColor, lineWidth: borderWidth)
            )
    }
}

extension View {
    func goldCard(
        cornerRadius: CGFloat = 14,
        background: LinearGradient = GoldPalette.goldTile,
        borderColor: Color = GoldPalette.goldPrimary.opacity(0.36),
        borderWidth: CGFloat = 1
    ) -> some View {
        modifier(GoldCardStyle(cornerRadius: cornerRadius, background: background, borderColor: borderColor, borderWidth: borderWidth))
    }
}

struct GoldPressButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.97 : 1.0)
            .brightness(configuration.isPressed ? 0.06 : 0)
            .animation(.easeOut(duration: 0.12), value: configuration.isPressed)
    }
}
