import SwiftUI

/// Colours from the Stitch design system "Obsidian Gold Editorial".
enum Theme {
    static let surface = Color(hex: 0x0B0C10)
    static let surfaceLowest = Color(hex: 0x07080B)
    static let surfaceLow = Color(hex: 0x10121A)
    static let container = Color(hex: 0x161922)
    static let containerHigh = Color(hex: 0x1F2330)
    static let containerHighest = Color(hex: 0x292E3D)
    static let outline = Color(hex: 0x687082)
    static let outlineVariant = Color(hex: 0x2C303C)
    static let text = Color(hex: 0xF4F5F8)
    static let textSecondary = Color(hex: 0xA8B0C2)
    static let accent = Color(hex: 0xF8CE5C)
    static let accentLight = Color(hex: 0xFFDF92)
    /// A short that is live on YouTube.
    static let published = Color(hex: 0x4ADE80)
    /// Text on a gold fill.
    static let onAccent = Color(hex: 0x0B0C10)

    /// Uses the installed Vazirmatn; macOS substitutes its own font without it.
    static func persian(_ size: CGFloat, _ weight: Font.Weight = .regular) -> Font {
        .custom("Vazirmatn", size: size).weight(weight)
    }
}

extension Color {
    init(hex: UInt32) {
        self.init(.sRGB, red: Double(hex >> 16 & 0xFF) / 255,
                  green: Double(hex >> 8 & 0xFF) / 255, blue: Double(hex & 0xFF) / 255)
    }
}

extension View {
    /// Rounded fill with a 1 pt border, the design's card shape.
    func box(_ fill: Color, border: Color, radius: CGFloat) -> some View {
        background(fill, in: RoundedRectangle(cornerRadius: radius))
            .overlay(RoundedRectangle(cornerRadius: radius).strokeBorder(border))
    }
}

struct PrimaryButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 13, weight: .bold))
            .foregroundStyle(Theme.onAccent)
            .background(Theme.accent, in: Capsule())
            .opacity(isEnabled ? (configuration.isPressed ? 0.8 : 1) : 0.4)
    }
}
