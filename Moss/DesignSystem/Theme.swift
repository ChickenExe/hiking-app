import SwiftUI

extension Color {
    init(hex: UInt32, opacity: Double = 1) {
        self.init(
            .sRGB,
            red: Double((hex >> 16) & 0xFF) / 255,
            green: Double((hex >> 8) & 0xFF) / 255,
            blue: Double(hex & 0xFF) / 255,
            opacity: opacity
        )
    }

    /// Primary accent: buttons, the route line, progress.
    static let mossLime = Color(hex: 0xD4E86C)
    /// Near-black text on light surfaces and on lime.
    static let mossInk = Color(hex: 0x1C201A)
    /// Light app background.
    static let mossPaper = Color(hex: 0xF8F7F3)
    /// Card outline on light surfaces.
    static let mossHairline = Color(hex: 0xE9E7E0)
    /// Secondary text on light surfaces.
    static let mossMuted = Color(hex: 0x7D8279)
    /// Deep forest green background for the walk screens.
    static let mossForest = Color(hex: 0x1F2B1C)
    /// Raised surfaces on `mossForest`.
    static let mossForestRaised = Color(hex: 0x2B3927)
    /// Off-white button on dark surfaces.
    static let mossCream = Color(hex: 0xF4F1E8)
    /// Warning tone for off-route status.
    static let mossAmber = Color(hex: 0xF2B65A)
}

/// Lime capsule button: "Start walk".
struct LimeCapsuleButtonStyle: ButtonStyle {
    var fullWidth = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(Color.mossInk)
            .padding(.horizontal, 22)
            .padding(.vertical, 13)
            .frame(maxWidth: fullWidth ? .infinity : nil)
            .background(Capsule().fill(Color.mossLime))
            .scaleEffect(configuration.isPressed ? 0.96 : 1)
            .animation(.easeOut(duration: 0.15), value: configuration.isPressed)
    }
}

/// Full-width cream capsule on dark backgrounds: "View in journal".
struct CreamCapsuleButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.body.weight(.semibold))
            .foregroundStyle(Color.mossInk)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 17)
            .background(Capsule().fill(Color.mossCream))
            .opacity(configuration.isPressed ? 0.85 : 1)
    }
}

/// Subtle press feedback for tappable cards.
struct PressableCardStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.98 : 1)
            .animation(.easeOut(duration: 0.15), value: configuration.isPressed)
    }
}
