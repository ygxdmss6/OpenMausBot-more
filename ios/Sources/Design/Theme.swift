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
        // 对齐 Glisse 亮/暗玻璃通透度：亮色 #FFFFFF 58% / 暗色 #282828 60%
        scheme == .dark ? Color(hex: 0x24262E).opacity(0.58) : Color.white.opacity(0.58)
    }

    static func glassClearTint(_ scheme: ColorScheme) -> Color {
        // 对齐 Glisse --lg-glass-clear（高度通透悬浮态）
        scheme == .dark ? Color.white.opacity(0.11) : Color.white.opacity(0.24)
    }

    static func glassBorder(_ scheme: ColorScheme) -> Color {
        scheme == .dark ? Color.white.opacity(0.14) : Color.black.opacity(0.08)
    }

    static func glassShadow(_ scheme: ColorScheme) -> Color {
        scheme == .dark ? Color.black.opacity(0.42) : Color.black.opacity(0.10)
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

/// Glisse 液态玻璃三档材质预设（严格对齐 glisse.kelvinzhang.com 规范）：
/// - `.clear`：高度通透玻璃（适合悬浮胶囊、小图标按钮与分段透镜）
/// - `.standard`：默认控件液态玻璃（轻磨砂 + 45° 双光源高光 + RGB 棱镜边缘色散）
/// - `.regular`：厚实磨砂液态玻璃（适合底部输入条、悬浮搜索栏与大卡片）
enum GlisseGlassVariant: Equatable {
    case clear
    case standard
    case regular
}

/// Glisse 光学表面薄膜叠加层（Metal `glisseGlassRim` 着色器，120Hz 零干扰原生实时毛玻璃背景采样）。
struct GlisseOpticalRimOverlay<S: Shape>: View {
    @Environment(\.colorScheme) private var scheme
    let shape: S
    let cornerRadius: CGFloat
    let rimShine: CGFloat
    let dispersion: CGFloat
    let lift: CGFloat
    let touchUnit: UnitPoint

    var body: some View {
        let cr = cornerRadius
        let darkFlag: Float = scheme == .dark ? 1.0 : 0.0
        let rs = Float(rimShine)
        let dp = Float(dispersion)
        let lf = Float(lift)
        let tx = Float(touchUnit.x)
        let ty = Float(touchUnit.y)
        Rectangle()
            .fill(Color.clear)
            .visualEffect { content, proxy in
                let sz = proxy.size
                let resolvedCorner = min(cr, min(sz.width, sz.height) * 0.5)
                return content.colorEffect(
                    ShaderLibrary.glisseGlassRim(
                        .float2(Float(sz.width), Float(sz.height)),
                        .float(Float(resolvedCorner)),
                        .float(darkFlag),
                        .float(rs),
                        .float(dp),
                        .float(lf),
                        .float2(tx, ty)
                    )
                )
            }
            .clipShape(shape)
            .allowsHitTesting(false)
    }
}

/// Glisse 级苹果液态玻璃悬浮容器修饰器：
/// - 底层保留 SwiftUI 原生实时毛玻璃（`.ultraThinMaterial` / `.thinMaterial`），120Hz 透出背后滚动内容与色彩；
/// - 中层叠加 Glisse 亮暗通透基色与顶部定向受光面；
/// - 顶层通过 Metal `glisseGlassRim` 实时渲染 45° 双光源菲涅尔亮边、RGB 光学棱镜色散镶边与立体厚玻璃内外阴影。
struct GrokFloatingGlassModifier<S: InsettableShape>: ViewModifier {
    @Environment(\.colorScheme) private var scheme
    let shape: S
    let cornerRadiusHint: CGFloat
    let variant: GlisseGlassVariant
    let shadowRadius: CGFloat
    let shadowY: CGFloat

    private var rimShineValue: CGFloat {
        switch variant {
        case .clear: return scheme == .dark ? 0.42 : 0.62
        case .standard: return scheme == .dark ? 0.34 : 0.56
        case .regular: return scheme == .dark ? 0.28 : 0.48
        }
    }

    private var dispersionValue: CGFloat {
        switch variant {
        case .clear: return 1.15
        case .standard: return 0.90
        case .regular: return 0.65
        }
    }

    func body(content: Content) -> some View {
        content
            .background {
                ZStack {
                    if variant == .regular {
                        shape.fill(.thinMaterial)
                    } else {
                        shape.fill(.ultraThinMaterial)
                    }

                    shape.fill(variant == .clear ? GrokTheme.glassClearTint(scheme) : GrokTheme.glassTint(scheme))

                    // Glisse 顶部/右下立体双面受光层次
                    shape.fill(
                        LinearGradient(
                            colors: [
                                Color.white.opacity(scheme == .dark ? (variant == .clear ? 0.16 : 0.11) : (variant == .clear ? 0.48 : 0.36)),
                                Color.white.opacity(0.0),
                                Color.white.opacity(scheme == .dark ? 0.05 : 0.14),
                            ],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )
                }
            }
            .clipShape(shape)
            .overlay {
                GlisseOpticalRimOverlay(
                    shape: shape,
                    cornerRadius: cornerRadiusHint,
                    rimShine: rimShineValue,
                    dispersion: dispersionValue,
                    lift: 0,
                    touchUnit: .center
                )
            }
            .overlay(
                shape
                    .strokeBorder(
                        LinearGradient(
                            colors: [
                                Color.white.opacity(scheme == .dark ? 0.38 : 0.92),
                                GrokTheme.glassBorder(scheme),
                                Color.white.opacity(scheme == .dark ? 0.18 : 0.42),
                            ],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        ),
                        lineWidth: 0.75
                    )
            )
            .shadow(color: GrokTheme.glassShadow(scheme), radius: shadowRadius, x: 0, y: shadowY)
            .shadow(color: Color.black.opacity(scheme == .dark ? 0.22 : 0.045), radius: 2, x: 0, y: 1)
    }
}

extension View {
    func grokFloatingGlass<S: InsettableShape>(
        in shape: S,
        variant: GlisseGlassVariant = .standard,
        cornerRadiusHint: CGFloat = 999,
        shadowRadius: CGFloat = 12,
        shadowY: CGFloat = 4
    ) -> some View {
        modifier(
            GrokFloatingGlassModifier(
                shape: shape,
                cornerRadiusHint: cornerRadiusHint,
                variant: variant,
                shadowRadius: shadowRadius,
                shadowY: shadowY
            )
        )
    }

    func grokFloatingGlass(
        cornerRadius: CGFloat,
        variant: GlisseGlassVariant = .standard,
        shadowRadius: CGFloat = 12,
        shadowY: CGFloat = 4
    ) -> some View {
        modifier(
            GrokFloatingGlassModifier(
                shape: RoundedRectangle(cornerRadius: cornerRadius, style: .continuous),
                cornerRadiusHint: cornerRadius,
                variant: variant,
                shadowRadius: shadowRadius,
                shadowY: shadowY
            )
        )
    }
}
