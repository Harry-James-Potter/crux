import CruxKit
import SwiftUI
import UIKit

/// Crux's look: Orion's design (iOS 26 Liquid Glass, system font, the black table on a light floor) with a teal accent.
enum Theme {
    /// The one accent: the tint of every control, and the fill of primary actions.
    static let accent = Color(light: 0x00827C, dark: 0x4DA8A3)
    /// Under white text, in both appearances.
    static let accentFill = Color(hex: 0x00827C)
    static let floor = Color(light: 0xEEF1F5, dark: 0x161D2A)
    static let table = Color(hex: 0x15161A)
    static let net = Color(light: 0x8A929C, dark: 0xFFFFFF)
    static let good = Color(light: 0x1F9D4B, dark: 0x32D74B)
    static let bad = Color(light: 0xC0211C, dark: 0xFF7B73)
    static let night = Color(hex: 0x040508)
    static let night2 = Color(hex: 0x14151D)
    /// A pod that's off, on the black table.
    static let podOff = Color(hex: 0x2A2B31)

    /// What a pod shows, on screen.
    static func color(_ light: Light) -> Color {
        switch light {
        case .off: return podOff
        case .from: return Color(hex: 0x2E7BFF)
        case .target: return Color(hex: 0xFFD60A)
        case .almost: return Color(hex: 0xFF9F0A)
        case .locked, .good, .placed: return Color(hex: 0x30D158)
        case .tracker: return Color(hex: 0xFF2DAA)
        case .miss: return Color(hex: 0xFF453A)
        case .waiting, .cue: return .white
        }
    }
}

extension Color {
    init(hex: UInt32) {
        self.init(.sRGB, red: Double((hex >> 16) & 0xFF) / 255, green: Double((hex >> 8) & 0xFF) / 255,
                  blue: Double(hex & 0xFF) / 255, opacity: 1)
    }

    init(light: UInt32, dark: UInt32) {
        self.init(uiColor: UIColor { $0.userInterfaceStyle == .dark ? UIColor(hex: dark) : UIColor(hex: light) })
    }
}

extension UIColor {
    convenience init(hex: UInt32) {
        self.init(red: CGFloat((hex >> 16) & 0xFF) / 255, green: CGFloat((hex >> 8) & 0xFF) / 255,
                  blue: CGFloat(hex & 0xFF) / 255, alpha: 1)
    }
}

/// Light, Dark or Automatic (Settings › Appearance).
enum Appearance: String, CaseIterable, Identifiable {
    case light, dark, automatic

    var id: String { rawValue }
    var title: String { rawValue.capitalized }

    var scheme: ColorScheme? {
        switch self {
        case .light: return .light
        case .dark: return .dark
        case .automatic: return nil
        }
    }
}

extension View {
    /// Liquid Glass in a capsule on iOS 26, a material before.
    @ViewBuilder func glassCapsule() -> some View {
        #if compiler(>=6.2)
        if #available(iOS 26.0, *) {
            self.glassEffect(.regular.interactive(), in: Capsule())
        } else {
            self.background(.regularMaterial, in: Capsule())
        }
        #else
        self.background(.regularMaterial, in: Capsule())
        #endif
    }

    /// A card of glass (iOS 26) or material.
    @ViewBuilder func glassCard(radius: CGFloat = 22) -> some View {
        #if compiler(>=6.2)
        if #available(iOS 26.0, *) {
            self.glassEffect(.regular, in: RoundedRectangle(cornerRadius: radius, style: .continuous))
        } else {
            self.background(.regularMaterial, in: RoundedRectangle(cornerRadius: radius, style: .continuous))
        }
        #else
        self.background(.regularMaterial, in: RoundedRectangle(cornerRadius: radius, style: .continuous))
        #endif
    }

    /// A plain card on the floor: white, or a light veil in Dark.
    func floorCard(radius: CGFloat = 22) -> some View {
        background(Color(light: 0xFFFFFF, dark: 0x232B3B), in: RoundedRectangle(cornerRadius: radius, style: .continuous))
    }
}

/// The primary action: a full-width capsule filled with the accent.
struct ProminentButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.headline)
            .foregroundStyle(.white)
            .frame(maxWidth: .infinity, minHeight: 52)
            .padding(.horizontal, 16)
            .background(Theme.accentFill.opacity(isEnabled ? (configuration.isPressed ? 0.8 : 1) : 0.35), in: Capsule())
            .contentShape(Capsule())
    }
}

/// A secondary action: a full-width capsule of glass.
struct GlassButtonStyle: ButtonStyle {
    var tint: Color = .primary
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.headline)
            .foregroundStyle(tint)
            .frame(maxWidth: .infinity, minHeight: 52)
            .padding(.horizontal, 16)
            .glassCapsule()
            .opacity(isEnabled ? (configuration.isPressed ? 0.7 : 1) : 0.4)
            .contentShape(Capsule())
    }
}

/// A status in a glass capsule: a coloured dot and a few words.
struct Chip: View {
    let text: String
    let color: Color

    var body: some View {
        HStack(spacing: 7) {
            Circle().fill(color).frame(width: 8, height: 8)
            Text(text).font(.subheadline.weight(.semibold)).lineLimit(1)
        }
        .foregroundStyle(.primary)
        .padding(.horizontal, 14)
        .frame(minHeight: 38)
        .glassCapsule()
    }
}

/// The ORION-style wordmark: CRUX in Futura Medium, spaced 0.42 em.
struct Wordmark: View {
    var size: CGFloat = 15

    var body: some View {
        Text("CRUX")
            .font(.custom("Futura-Medium", size: size))
            .tracking(size * 0.42)
            .padding(.leading, size * 0.42)
            .accessibilityLabel("Crux")
    }
}

/// A small tile on the drill page: a caption and a value in the accent.
struct Tile: View {
    let title: String
    let value: String

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            // Explicit colours: inside a menu's label, .secondary would take the tint.
            Text(title).font(.footnote).foregroundStyle(Color(uiColor: .secondaryLabel)).lineLimit(1)
            Text(value).font(.headline).foregroundStyle(Theme.accent).lineLimit(1)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 12)
        .padding(.vertical, 11)
        .floorCard(radius: 18)
    }
}
