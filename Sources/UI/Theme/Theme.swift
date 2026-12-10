import SwiftUI

// MARK: - Palette (exact colors from the Android theme)

extension Color {
    init(hex: UInt32) {
        self.init(
            .sRGB,
            red: Double((hex >> 16) & 0xFF) / 255.0,
            green: Double((hex >> 8) & 0xFF) / 255.0,
            blue: Double(hex & 0xFF) / 255.0,
            opacity: 1
        )
    }

    // Exact values from the Android theme (Color.kt). The brand crimson is #E50926
    // everywhere — the lighter #FF334B / #E50914 reds read as PINK on the dark theme,
    // which must never appear in the app.
    static let hotRed = Color(hex: 0xE50926)        // signature crimson (buttons, primary actions)
    static let hotOrange = Color(hex: 0xE50926)     // secondary accent (same crimson)
    static let hotRedFocus = Color(hex: 0xE50926)   // active / selected / focus highlights

    static let darkBg = Color(hex: 0x09090B)        // main background — deep black canvas
    static let darkBg2 = Color(hex: 0x111114)       // top bars / panels
    static let darkSurface = Color(hex: 0x18181D)   // cards & surfaces
    static let darkSurface2 = Color(hex: 0x222229)  // elevated surfaces
    static let textPrimary = Color.white
    static let textSecondary = Color(hex: 0xA1A1AA) // soft gray
    static let textMuted = Color(hex: 0x666670)     // least-important info
    static let dividerColor = Color(hex: 0x26262D)  // subtle dividers / card borders
    static let demoAmber = Color(hex: 0xF1C40F)     // "Demo / Sample content" labelling
}

// MARK: - Shared visual language (gradients, glass, glow)

extension LinearGradient {
    /// Vertical gradient used on cards and panels.
    static let brandCard = LinearGradient(colors: [.darkSurface2, .darkSurface], startPoint: .top, endPoint: .bottom)
    /// Deeper gradient for hero / top strips.
    static let brandPanel = LinearGradient(colors: [.darkSurface2, .darkSurface, .darkBg], startPoint: .top, endPoint: .bottom)
}

extension View {
    /// Frosted-glass surface: translucent dark fill + light sheen + hairline border.
    func glass(cornerRadius: CGFloat = 20, alpha: Double = 0.62, tint: Color = .darkSurface, border: Bool = true) -> some View {
        self.background(
            ZStack {
                tint.opacity(alpha)
                LinearGradient(
                    colors: [.white.opacity(0.10), .white.opacity(0.02), .white.opacity(0.06)],
                    startPoint: .topLeading, endPoint: .bottomTrailing)
            }
        )
        .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
        .overlay {
            if border {
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .stroke(Color.white.opacity(0.14), lineWidth: 1)
            }
        }
    }

    /// Card background with the brand gradient and rounded corners.
    func brandCardStyle(cornerRadius: CGFloat = 16) -> some View {
        self.background(LinearGradient.brandCard)
            .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous).stroke(Color.white.opacity(0.06), lineWidth: 1))
    }

    /// Crimson glow shadow for primary buttons and selected items.
    func glow(radius: CGFloat = 12) -> some View {
        self.shadow(color: Color.hotRed.opacity(0.55), radius: radius, x: 0, y: 0)
    }
}

// MARK: - Typography-ish helpers to match the Android look

extension Font {
    static let heroTitle = Font.system(size: 24, weight: .bold)
}
