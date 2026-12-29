import SwiftUI

/// Tokens from the approved Stitch screen "Boresh — Main Window".
enum Theme {
    static let surface = Color(hex: 0x131315)
    static let surfaceLowest = Color(hex: 0x0E0E10)
    static let surfaceLow = Color(hex: 0x1B1B1D)
    static let container = Color(hex: 0x1F1F21)
    static let containerHigh = Color(hex: 0x2A2A2C)
    static let containerHighest = Color(hex: 0x353437)
    static let outline = Color(hex: 0x8B91A0)
    static let outlineVariant = Color(hex: 0x414754)
    static let text = Color(hex: 0xE4E2E4)
    static let textSecondary = Color(hex: 0xC0C6D6)
    static let accent = Color(hex: 0x3E90FF)
    static let accentLight = Color(hex: 0xAAC7FF)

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
            .font(.system(size: 13, weight: .medium))
            .foregroundStyle(Theme.text)
            .background(Theme.accent, in: RoundedRectangle(cornerRadius: 4))
            .opacity(isEnabled ? (configuration.isPressed ? 0.8 : 1) : 0.4)
    }
}
