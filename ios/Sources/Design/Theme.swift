import SwiftUI
import UIKit
import OpenMausBotCore

enum AppAppearance: String, CaseIterable, Identifiable {
    case system
    case daylight
    case midnight

    var id: String { rawValue }

    var label: String {
        switch self {
        case .system: return "跟随系统"
        case .daylight: return "浅色（Daylight）"
        case .midnight: return "午夜（Midnight）"
        }
    }

    var colorScheme: ColorScheme? {
        switch self {
        case .system: return nil
        case .daylight: return .light
        case .midnight: return .dark
        }
    }
}

/// 1:1 复刻桌面与 Web 端 `grok-reskin.css` 的 Grok 风格日夜语义色板。
enum GrokTheme {
    static func appBackground(_ scheme: ColorScheme) -> Color {
        scheme == .dark ? Color(hex: 0x0F1014) : Color(hex: 0xFFFFFF)
    }

    static func panelBackground(_ scheme: ColorScheme) -> Color {
        scheme == .dark ? Color(hex: 0x0A0B0E) : Color(hex: 0xF5F6F8)
    }

    static func cardSurface(_ scheme: ColorScheme) -> Color {
        scheme == .dark ? Color(hex: 0x1C1E26) : Color(hex: 0xF2F2F4)
    }

    static func raisedSurface(_ scheme: ColorScheme) -> Color {
        scheme == .dark ? Color(hex: 0x22252F) : Color(hex: 0xECEEF2)
    }

    static func composerSurface(_ scheme: ColorScheme) -> Color {
        scheme == .dark ? Color(hex: 0x171920) : Color(hex: 0xFFFFFF)
    }

    static func userBubble(_ scheme: ColorScheme) -> Color {
        scheme == .dark ? Color(hex: 0x262A36) : Color(hex: 0x111318)
    }

    static func glassTint(_ scheme: ColorScheme) -> Color {
        scheme == .dark ? Color(hex: 0x1A1C24).opacity(0.76) : Color.white.opacity(0.78)
    }

    static func glassBorder(_ scheme: ColorScheme) -> Color {
        scheme == .dark ? Color.white.opacity(0.14) : Color.black.opacity(0.065)
    }

    static func glassShadow(_ scheme: ColorScheme) -> Color {
        scheme == .dark ? Color.black.opacity(0.38) : Color.black.opacity(0.085)
    }

    static func userBubbleText(_ scheme: ColorScheme) -> Color {
        Color.white
    }

    static func primaryInk(_ scheme: ColorScheme) -> Color {
        scheme == .dark ? Color(hex: 0xF3F5F8) : Color(hex: 0x111318)
    }

    static func secondaryInk(_ scheme: ColorScheme) -> Color {
        scheme == .dark ? Color(hex: 0xF3F5F8).opacity(0.66) : Color(hex: 0x111318).opacity(0.62)
    }

    static func tertiaryInk(_ scheme: ColorScheme) -> Color {
        scheme == .dark ? Color(hex: 0xF3F5F8).opacity(0.48) : Color(hex: 0x111318).opacity(0.45)
    }

    static func hairline(_ scheme: ColorScheme) -> Color {
        scheme == .dark ? Color.white.opacity(0.11) : Color(hex: 0x0F172A).opacity(0.09)
    }

    static let accent = Color(hex: 0x1084FE)

    static func color(for maus: MausColor, customHex: String? = nil) -> Color {
        if let customHex, let parsed = Color(hexString: customHex) {
            return parsed
        }
        switch maus {
        case .green: return Color(hex: 0x22C55E)
        case .blue: return Color(hex: 0x3B82F6)
        case .red: return Color(hex: 0xEF4444)
        case .orange: return Color(hex: 0xF97316)
        case .purple: return Color(hex: 0x8B5CF6)
        case .cyan: return Color(hex: 0x06B6D4)
        case .pink: return Color(hex: 0xEC4899)
        case .yellow: return Color(hex: 0xEAB308)
        case .teal: return Color(hex: 0x14B8A6)
        case .coral: return Color(hex: 0xFB7185)
        case .silver: return Color(hex: 0x94A3B8)
        case .chrome: return Color(hex: 0x64748B)
        case .unknown: return Color(hex: 0x3B82F6)
        }
    }

    static func color(forName name: String?) -> Color {
        guard let name, let maus = MausColor(rawValue: name) else { return accent }
        return color(for: maus)
    }
}

extension Color {
    init(hex: UInt32, alpha: Double = 1.0) {
        let r = Double((hex >> 16) & 0xFF) / 255.0
        let g = Double((hex >> 8) & 0xFF) / 255.0
        let b = Double(hex & 0xFF) / 255.0
        self.init(.sRGB, red: r, green: g, blue: b, opacity: alpha)
    }

    init?(hexString: String) {
        var cleaned = hexString.trimmingCharacters(in: .whitespacesAndNewlines)
        if cleaned.hasPrefix("#") { cleaned.removeFirst() }
        guard cleaned.count == 6, let value = UInt32(cleaned, radix: 16) else { return nil }
        self.init(hex: value)
    }
}

@MainActor
enum Haptics {
    static func soft() {
        let gen = UIImpactFeedbackGenerator(style: .soft)
        gen.impactOccurred(intensity: 0.72)
    }

    static func light() {
        let gen = UIImpactFeedbackGenerator(style: .light)
        gen.impactOccurred()
    }

    static func medium() {
        let gen = UIImpactFeedbackGenerator(style: .medium)
        gen.impactOccurred()
    }

    static func success() {
        let gen = UINotificationFeedbackGenerator()
        gen.notificationOccurred(.success)
    }

    static func warning() {
        let gen = UINotificationFeedbackGenerator()
        gen.notificationOccurred(.warning)
    }
}

/// 原版 Grok Bot / iOS 26 液态毛玻璃悬浮容器修饰器（带顶部镜面折射高光描边与柔和通透层次）。
struct GrokFloatingGlassModifier<S: InsettableShape>: ViewModifier {
    @Environment(\.colorScheme) private var scheme
    let shape: S
    let shadowRadius: CGFloat
    let shadowY: CGFloat

    func body(content: Content) -> some View {
        content
            .background {
                ZStack {
                    shape.fill(.ultraThinMaterial)
                    shape.fill(GrokTheme.glassTint(scheme))
                    // 顶部柔和液态受光面
                    shape.fill(
                        LinearGradient(
                            colors: [
                                Color.white.opacity(scheme == .dark ? 0.14 : 0.45),
                                Color.white.opacity(0.0),
                            ],
                            startPoint: .top,
                            endPoint: .center
                        )
                    )
                }
            }
            .clipShape(shape)
            .overlay(
                shape
                    .strokeBorder(
                        LinearGradient(
                            colors: [
                                Color.white.opacity(scheme == .dark ? 0.30 : 0.85),
                                GrokTheme.glassBorder(scheme),
                                Color.black.opacity(scheme == .dark ? 0.25 : 0.08),
                            ],
                            startPoint: .top,
                            endPoint: .bottom
                        ),
                        lineWidth: 0.8
                    )
            )
            .shadow(color: GrokTheme.glassShadow(scheme), radius: shadowRadius, x: 0, y: shadowY)
    }
}

extension View {
    func grokFloatingGlass<S: InsettableShape>(in shape: S, shadowRadius: CGFloat = 11, shadowY: CGFloat = 4) -> some View {
        modifier(GrokFloatingGlassModifier(shape: shape, shadowRadius: shadowRadius, shadowY: shadowY))
    }

    func grokFloatingGlass(cornerRadius: CGFloat, shadowRadius: CGFloat = 11, shadowY: CGFloat = 4) -> some View {
        modifier(
            GrokFloatingGlassModifier(
                shape: RoundedRectangle(cornerRadius: cornerRadius, style: .continuous),
                shadowRadius: shadowRadius,
                shadowY: shadowY
            )
        )
    }
}
