import SwiftUI
import UIKit
import Observation

extension AppThemeMode {
    var label: LocalizedStringKey {
        switch self {
        case .system: return "Follow system"
        case .dark: return "Dark"
        case .light: return "Light"
        case .oled: return "OLED Black"
        case .highContrast: return "High Contrast"
        }
    }


}

/// Observation invalidates every view that reads a palette token, including presented sheets.
/// This avoids rebuilding navigation with .id when an appearance changes.
@Observable
private final class ThemeAppearance {
    var preference: AppThemeMode = .system
    var systemIsDark = UITraitCollection.current.userInterfaceStyle == .dark
}

/// Nightjar 7.0 "Obsidian Ruby" design tokens (`design/tokens.json`), supporting Dark, Light, OLED, and High Contrast.
enum NightjarTheme {
    nonisolated(unsafe) private static let appearance = ThemeAppearance()

    static var preference: AppThemeMode {
        get { appearance.preference }
        set { appearance.preference = newValue }
    }

    static var systemIsDark: Bool {
        get { appearance.systemIsDark }
        set { appearance.systemIsDark = newValue }
    }

    static var mode: ResolvedAppTheme {
        appearance.preference.resolved(systemIsDark: appearance.systemIsDark)
    }

    // Surfaces
    static var canvas: Color {
        switch mode {
        case .dark: return Color(hex: 0x090A0D)
        case .light: return Color(hex: 0xF5F7FA)
        case .oled, .highContrast: return Color(hex: 0x000000)
        }
    }

    static var surface: Color {
        switch mode {
        case .dark: return Color(hex: 0x111319)
        case .light: return Color(hex: 0xFFFFFF)
        case .oled: return Color(hex: 0x0A0B0F)
        case .highContrast: return Color(hex: 0x000000)
        }
    }

    static var surfaceLow: Color {
        switch mode {
        case .dark: return Color(hex: 0x0D0F14)
        case .light: return Color(hex: 0xECEFF4)
        case .oled, .highContrast: return Color(hex: 0x050507)
        }
    }

    static var surfaceHigh: Color {
        switch mode {
        case .dark: return Color(hex: 0x181B24)
        case .light: return Color(hex: 0xE6EAF0)
        case .oled: return Color(hex: 0x12141B)
        case .highContrast: return Color(hex: 0x0E1016)
        }
    }

    static var surfaceHighest: Color {
        switch mode {
        case .dark: return Color(hex: 0x222632)
        case .light: return Color(hex: 0xDCE1EA)
        case .oled: return Color(hex: 0x1B1F29)
        case .highContrast: return Color(hex: 0x1A1D26)
        }
    }

    static var surfaceBright: Color {
        switch mode {
        case .dark: return Color(hex: 0x2E3341)
        case .light: return Color(hex: 0xCFD6E2)
        case .oled, .highContrast: return Color(hex: 0x262B38)
        }
    }

    // Accents (Rubylight Ruby)
    static var moon: Color {
        mode == .highContrast ? Color(hex: 0xFF85A3) : Color(hex: 0xCE1E49)
    }

    static var moonHi: Color {
        mode == .highContrast ? Color(hex: 0xFF9EB5) : Color(hex: 0xDF2956)
    }

    static var moonLo: Color {
        mode == .highContrast ? Color(hex: 0xE05E7F) : Color(hex: 0xAB153B)
    }

    static var moonInk: Color {
        switch mode {
        case .light: return Color(hex: 0xC81942)
        case .highContrast: return Color(hex: 0xFF85A3)
        case .dark, .oled: return Color(hex: 0xFF7596)
        }
    }

    static var rubySoft: Color {
        mode == .light ? Color(hex: 0xFBE4EA) : Color(hex: 0x2F141E)
    }

    static var rubyHairline: Color {
        mode == .light ? Color(hex: 0xE6A4B6) : Color(hex: 0x5C2236)
    }

    // Text & status
    static var label: Color {
        switch mode {
        case .light: return Color(hex: 0x111318)
        case .highContrast: return Color(hex: 0xFFFFFF)
        case .dark, .oled: return Color(hex: 0xF5F7FA)
        }
    }

    static var labelSecondary: Color {
        switch mode {
        case .light: return Color(hex: 0x3A404D)
        case .highContrast: return Color(hex: 0xFFFFFF)
        case .dark, .oled: return Color(hex: 0xC7CDD9)
        }
    }

    static var offline: Color {
        mode == .light ? Color(hex: 0x666B7A) : Color(hex: 0x8A90A0)
    }

    static var ok: Color {
        switch mode {
        case .light: return Color(hex: 0x1D6B39)
        case .highContrast: return Color(hex: 0x7CF0A8)
        case .dark, .oled: return Color(hex: 0x5FD38D)
        }
    }

    static var warn: Color {
        switch mode {
        case .light: return Color(hex: 0x7A5200)
        case .highContrast: return Color(hex: 0xFFE08A)
        case .dark, .oled: return Color(hex: 0xF5D06B)
        }
    }

    // Danger (soft outlined)
    static var dangerSoftFill: Color {
        mode == .light ? Color(hex: 0xFCE7E8) : Color(hex: 0x331416)
    }

    static var dangerBorder: Color {
        mode == .light ? Color(hex: 0xE09A9D) : Color(hex: 0x66282B)
    }

    static var dangerText: Color {
        mode == .light ? Color(hex: 0xAD1C20) : Color(hex: 0xFF8080)
    }

    // Glass & hairlines
    static var glassFill: Color {
        switch mode {
        case .light: return Color(hex: 0xFFFFFF, alpha: 0.86)
        case .highContrast: return Color(hex: 0x000000, alpha: 0.94)
        case .dark, .oled: return Color(hex: 0x111319, alpha: 0.84)
        }
    }

    static var rimTop: Color {
        switch mode {
        case .light: return Color.black.opacity(0.10)
        case .highContrast: return Color(hex: 0xB8BCCB)
        case .dark, .oled: return Color.white.opacity(0.16)
        }
    }

    static var rimBottom: Color {
        switch mode {
        case .light: return Color.black.opacity(0.05)
        case .highContrast: return Color(hex: 0xB8BCCB).opacity(0.75)
        case .dark, .oled: return Color.white.opacity(0.07)
        }
    }

    static var hairline: Color {
        switch mode {
        case .light: return Color.black.opacity(0.08)
        case .highContrast: return Color(hex: 0xB8BCCB).opacity(0.65)
        case .dark, .oled: return Color.white.opacity(0.09)
        }
    }

    // Radii & sizes
    static let radiusControl: CGFloat = 16
    static let radiusGroup: CGFloat = 22
    static let radiusPanel: CGFloat = 28
    static let tabBarHeight: CGFloat = 66

    /// Figtree 400/600 font matching Android & `design/tokens.json`, falling back to system font when unavailable.
    static func font(size: CGFloat, weight: Font.Weight = .regular) -> Font {
        let name = (weight == .semibold || weight == .bold || weight == .heavy) ? "Figtree-SemiBold" : "Figtree-Regular"
        return .custom(name, size: size)
    }
}

extension Color {
    init(hex: UInt32, alpha: Double = 1.0) {
        self.init(
            .sRGB,
            red: Double((hex >> 16) & 0xFF) / 255.0,
            green: Double((hex >> 8) & 0xFF) / 255.0,
            blue: Double(hex & 0xFF) / 255.0,
            opacity: alpha
        )
    }
}

extension UIImage {
    /// Extracts a muted dominant accent color from cover art for `NightjarStageBackdrop`.
    func dominantAccentColor() -> Color {
        guard let cg = cgImage else { return NightjarTheme.moon }
        let width = 8
        let height = 8
        var pixels = [UInt8](repeating: 0, count: width * height * 4)
        let colorSpace = CGColorSpaceCreateDeviceRGB()
        guard let ctx = CGContext(
            data: &pixels,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: width * 4,
            space: colorSpace,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else {
            return NightjarTheme.moon
        }
        ctx.interpolationQuality = .low
        ctx.draw(cg, in: CGRect(x: 0, y: 0, width: width, height: height))

        var bestR: Double = 0.8
        var bestG: Double = 0.12
        var bestB: Double = 0.28
        var bestScore: Double = -1

        for i in stride(from: 0, to: pixels.count, by: 4) {
            let r = Double(pixels[i]) / 255.0
            let g = Double(pixels[i + 1]) / 255.0
            let b = Double(pixels[i + 2]) / 255.0
            let maxC = max(r, g, b)
            let minC = min(r, g, b)
            let sat = maxC > 0 ? (maxC - minC) / maxC : 0
            let luma = 0.299 * r + 0.587 * g + 0.114 * b
            // Prefer vibrant mid-tones over pure black/white
            let score = sat * (1.0 - abs(luma - 0.45))
            if score > bestScore {
                bestScore = score
                bestR = r
                bestG = g
                bestB = b
            }
        }
        return Color(red: bestR, green: bestG, blue: bestB)
    }
}

/// Dark obsidian stage with dynamic cover-art ambient glow (`BackdropView` / `sky.*`).
struct NightjarStageBackdrop: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    var accentColor: Color? = nil
    var artwork: UIImage? = nil

    var body: some View {
        let glow = accentColor ?? NightjarTheme.moon
        ZStack(alignment: .top) {
            NightjarTheme.canvas
            if let artwork {
                Color.clear
                    .frame(height: 660)
                    .overlay {
                        Image(uiImage: artwork).resizable().scaledToFill()
                    }
                    .clipped()
                    .blur(radius: 60)
                    .opacity(NightjarTheme.mode == .light ? 0.5 : 0.22)
                    .mask(LinearGradient(colors: [.white, .white, .clear], startPoint: .top, endPoint: .bottom))
                    .accessibilityHidden(true)
            }
            RadialGradient(
                colors: [
                    glow.opacity(NightjarTheme.mode == .light ? 0.16 : 0.22),
                    NightjarTheme.surfaceHigh.opacity(NightjarTheme.mode == .light ? 0.25 : 0.35),
                    NightjarTheme.canvas.opacity(0)
                ],
                center: .top,
                startRadius: 20,
                endRadius: 480
            )
            .frame(height: 540)
            .animation(reduceMotion ? nil : .easeInOut(duration: 0.18), value: accentColor != nil)
        }
        .ignoresSafeArea()
    }
}

/// Smoked glass capsule/panel surface matching Android's `GlassSurface`.
struct GlassSurfaceModifier: ViewModifier {
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    var cornerRadius: CGFloat

    func body(content: Content) -> some View {
        content
            .background(
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .fill(reduceTransparency ? NightjarTheme.surfaceHigh : NightjarTheme.glassFill)
                    .background(.ultraThinMaterial.opacity(NightjarTheme.mode == .highContrast || reduceTransparency ? 0 : 0.45),
                                in: RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
            )
            .overlay(
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .strokeBorder(
                        LinearGradient(
                            colors: [NightjarTheme.rimTop, NightjarTheme.rimBottom],
                            startPoint: .top,
                            endPoint: .bottom
                        ),
                        lineWidth: NightjarTheme.mode == .highContrast ? 1.5 : 1
                    )
            )
            .shadow(color: Color.black.opacity(NightjarTheme.mode == .light ? 0.10 : 0.32), radius: 10, y: 4)
    }
}

extension View {
    func glassSurface(cornerRadius: CGFloat = NightjarTheme.radiusPanel) -> some View {
        modifier(GlassSurfaceModifier(cornerRadius: cornerRadius))
    }
}

/// Primary Rubylight Ruby capsule button (`Widget.Nightjar.Glass.Play`).
struct RubyPlayButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(NightjarTheme.mode == .highContrast ? Color.black : Color.white)
            .padding(.horizontal, 22)
            .padding(.vertical, 14)
            .background(
                Capsule()
                    .fill(
                        LinearGradient(
                            colors: [
                                configuration.isPressed ? NightjarTheme.moonLo : NightjarTheme.moonHi,
                                NightjarTheme.moonLo
                            ],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                    )
            )
            .overlay(
                Capsule()
                    .strokeBorder(Color.white.opacity(0.18), lineWidth: 1)
            )
            .scaleEffect(configuration.isPressed ? 0.97 : 1.0)
            .animation(.easeOut(duration: 0.12), value: configuration.isPressed)
    }
}

/// Secondary glass capsule button (`Widget.Nightjar.Glass.Control`).
struct GlassControlButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(NightjarTheme.label)
            .padding(.horizontal, 20)
            .padding(.vertical, 13)
            .background(
                Capsule()
                    .fill(configuration.isPressed ? NightjarTheme.surfaceHighest : NightjarTheme.surfaceHigh)
            )
            .overlay(
                Capsule()
                    .strokeBorder(NightjarTheme.rimTop, lineWidth: 1)
            )
            .scaleEffect(configuration.isPressed ? 0.97 : 1.0)
            .animation(.easeOut(duration: 0.12), value: configuration.isPressed)
    }
}
