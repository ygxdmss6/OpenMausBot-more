import SwiftUI
import UIKit

/// 苹果 iOS 26 / Grok Bot 风格「液态玻璃随手指拉成椭圆」物理形变数学引擎。
/// 无论手指往 360° 哪个方向拉扯，按钮都会沿手指拖拽轴线拉伸、垂直轴泊松守恒收窄，
/// 使圆形与胶囊按钮自然形变为晶莹饱满的液态椭圆，松手后以果冻弹簧灵动回弹。
struct LiquidMorphState: Equatable {
    var isPressed: Bool = false
    var translation: CGSize = .zero
    var touchUnit: UnitPoint = .center

    static let rest = LiquidMorphState()

    /// 橡皮筋非线性阻尼曲线：拉得越远阻力越大，绝不飞出屏幕。
    static func rubber(_ delta: CGFloat, limit: CGFloat, stiffness: CGFloat) -> CGFloat {
        let sign: CGFloat = delta < 0 ? -1 : 1
        return sign * limit * (1 - exp(-abs(delta) / stiffness))
    }

    /// 计算 360° 任意角度沿拖拽方向拉伸成椭圆的 2D 仿射变换矩阵。
    func affineTransform(
        size: CGSize,
        pressScale: CGFloat = 1.07,
        maxStretch: CGFloat = 0.28,
        maxShift: CGFloat = 11.0
    ) -> CGAffineTransform {
        guard isPressed, size.width > 1, size.height > 1 else { return .identity }
        let dx = translation.width
        let dy = translation.height
        let dist = hypot(dx, dy)
        let angle = dist > 0.5 ? atan2(dy, dx) : 0

        let stretchFactor = 1.0 + maxStretch * (1.0 - exp(-dist / 42.0))
        let sx = pressScale * stretchFactor
        // 泊松体积守恒挤压：垂直拖拽方向轻微收细，形成真实水滴椭圆感
        let sy = pressScale / sqrt(stretchFactor)

        let shiftX = Self.rubber(dx, limit: maxShift, stiffness: 52.0)
        let shiftY = Self.rubber(dy, limit: maxShift, stiffness: 52.0)

        let cx = size.width * 0.5
        let cy = size.height * 0.5

        // SwiftUI / CoreGraphics 左乘顺序：先中心归零 → 旋到拉伸轴 → 拉伸/挤压 → 旋回 → 恢复中心并随指滑移
        var t = CGAffineTransform.identity
        t = t.translatedBy(x: cx + shiftX, y: cy + shiftY)
        if dist > 0.5 {
            t = t.rotated(by: angle)
            t = t.scaledBy(x: sx, y: sy)
            t = t.rotated(by: -angle)
        } else {
            t = t.scaledBy(x: pressScale, y: pressScale)
        }
        t = t.translatedBy(x: -cx, y: -cy)
        return t
    }
}

/// 液态玻璃交互容器（独立悬浮按钮 / 顶栏圆钮 / 底栏胶囊 / 弹窗头按钮专用，支持零延迟 360° 自由拉成椭圆）。
struct GrokLiquidButton<Label: View>: View {
    @Environment(\.colorScheme) private var scheme
    @Environment(\.isEnabled) private var isEnabled

    let pressScale: CGFloat
    let maxStretch: CGFloat
    let maxShift: CGFloat
    let highlightCornerRadius: CGFloat
    let action: () -> Void
    let label: () -> Label

    @State private var morph = LiquidMorphState.rest
    @State private var viewSize: CGSize = .zero
    @State private var didHaptic = false

    init(
        pressScale: CGFloat = 1.075,
        maxStretch: CGFloat = 0.30,
        maxShift: CGFloat = 11.0,
        highlightCornerRadius: CGFloat = 999,
        action: @escaping () -> Void,
        @ViewBuilder label: @escaping () -> Label
    ) {
        self.pressScale = pressScale
        self.maxStretch = maxStretch
        self.maxShift = maxShift
        self.highlightCornerRadius = highlightCornerRadius
        self.action = action
        self.label = label
    }

    var body: some View {
        let transform = morph.affineTransform(
            size: viewSize,
            pressScale: pressScale,
            maxStretch: maxStretch,
            maxShift: maxShift
        )

        label()
            .overlay {
                if morph.isPressed {
                    RoundedRectangle(cornerRadius: highlightCornerRadius, style: .continuous)
                        .fill(
                            RadialGradient(
                                colors: [
                                    Color.white.opacity(scheme == .dark ? 0.24 : 0.46),
                                    Color.white.opacity(0.0),
                                ],
                                center: morph.touchUnit,
                                startRadius: 2,
                                endRadius: max(viewSize.width, viewSize.height) * 0.78
                            )
                        )
                        .allowsHitTesting(false)
                }
            }
            .background(
                GeometryReader { proxy in
                    Color.clear
                        .onAppear { viewSize = proxy.size }
                        .onChange(of: proxy.size) { _, newSize in viewSize = newSize }
                }
            )
            .projectionEffect(ProjectionTransform(transform))
            .zIndex(morph.isPressed ? 20 : 0)
            .contentShape(Rectangle())
            .highPriorityGesture(
                DragGesture(minimumDistance: 0, coordinateSpace: .local)
                    .onChanged { value in
                        guard isEnabled else { return }
                        if !didHaptic {
                            didHaptic = true
                            Haptics.soft()
                        }
                        let w = max(viewSize.width, 1)
                        let h = max(viewSize.height, 1)
                        let ux = min(max(value.location.x / w, 0), 1)
                        let uy = min(max(value.location.y / h, 0), 1)
                        withAnimation(.interactiveSpring(response: 0.17, dampingFraction: 0.72)) {
                            morph = LiquidMorphState(
                                isPressed: true,
                                translation: value.translation,
                                touchUnit: UnitPoint(x: ux, y: uy)
                            )
                        }
                    }
                    .onEnded { value in
                        let dist = hypot(value.translation.width, value.translation.height)
                        let shouldTrigger = isEnabled && dist < 82
                        didHaptic = false
                        withAnimation(.spring(response: 0.36, dampingFraction: 0.50, blendDuration: 0.06)) {
                            morph = .rest
                        }
                        if shouldTrigger {
                            action()
                        }
                    }
            )
            .accessibilityAddTraits(.isButton)
    }
}

/// 液态玻璃弹性 `ButtonStyle`（适用于 ScrollView / List 内的全部普通按钮与卡片，绝不卡死滚动）：
/// - 轻点时果冻微膨 + 指尖镜面高光闪亮；
/// - 按住微移时同样呈现随指拉伸的椭圆液态形变，松手 Q 弹回弹；
/// - 纵向滑屏时自动交给 ScrollView 顺滑滚动。
struct GrokLiquidPressStyle: ButtonStyle {
    var pressScale: CGFloat = 1.055
    var maxStretch: CGFloat = 0.22
    var maxShift: CGFloat = 7.5
    var cornerRadius: CGFloat = 16
    var haptics: Bool = true

    func makeBody(configuration: Configuration) -> some View {
        LiquidPressBody(
            configuration: configuration,
            pressScale: pressScale,
            maxStretch: maxStretch,
            maxShift: maxShift,
            cornerRadius: cornerRadius,
            haptics: haptics
        )
    }

    private struct LiquidPressBody: View {
        @Environment(\.colorScheme) private var scheme
        let configuration: Configuration
        let pressScale: CGFloat
        let maxStretch: CGFloat
        let maxShift: CGFloat
        let cornerRadius: CGFloat
        let haptics: Bool

        @State private var viewSize: CGSize = .zero
        @State private var dragTranslation: CGSize = .zero
        @State private var touchUnit: UnitPoint = .center

        var body: some View {
            let pressed = configuration.isPressed
            let morph = LiquidMorphState(
                isPressed: pressed,
                translation: pressed ? dragTranslation : .zero,
                touchUnit: touchUnit
            )
            let transform = morph.affineTransform(
                size: viewSize,
                pressScale: pressScale,
                maxStretch: maxStretch,
                maxShift: maxShift
            )

            configuration.label
                .overlay {
                    if pressed {
                        RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                            .fill(
                                RadialGradient(
                                    colors: [
                                        Color.white.opacity(scheme == .dark ? 0.20 : 0.36),
                                        Color.white.opacity(0.0),
                                    ],
                                    center: touchUnit,
                                    startRadius: 2,
                                    endRadius: max(viewSize.width, viewSize.height) * 0.78
                                )
                            )
                            .allowsHitTesting(false)
                    }
                }
                .background {
                    // 仅在真正按压时测量尺寸，静置与高速滑屏时零 GeometryReader 开销、零二次布局重排
                    if pressed {
                        GeometryReader { proxy in
                            Color.clear
                                .onAppear {
                                    if viewSize != proxy.size { viewSize = proxy.size }
                                }
                                .onChange(of: proxy.size) { _, newSize in
                                    if viewSize != newSize { viewSize = newSize }
                                }
                        }
                    }
                }
                .projectionEffect(ProjectionTransform(transform))
                .animation(
                    pressed
                        ? .interactiveSpring(response: 0.16, dampingFraction: 0.74)
                        : .spring(response: 0.36, dampingFraction: 0.52, blendDuration: 0.06),
                    value: pressed
                )
                .animation(.interactiveSpring(response: 0.16, dampingFraction: 0.74), value: dragTranslation)
                .onChange(of: pressed) { _, isNowPressed in
                    if isNowPressed {
                        if haptics { Haptics.soft() }
                    } else {
                        dragTranslation = .zero
                        touchUnit = .center
                    }
                }
                .simultaneousGesture(
                    DragGesture(minimumDistance: 0, coordinateSpace: .local)
                        .onChanged { value in
                            guard pressed else { return }
                            let w = max(viewSize.width, 1)
                            let h = max(viewSize.height, 1)
                            dragTranslation = value.translation
                            touchUnit = UnitPoint(
                                x: min(max(value.location.x / w, 0), 1),
                                y: min(max(value.location.y / h, 0), 1)
                            )
                        }
                        .onEnded { _ in
                            dragTranslation = .zero
                        }
                )
        }
    }
}

extension ButtonStyle where Self == GrokLiquidPressStyle {
    static var grokLiquid: GrokLiquidPressStyle { GrokLiquidPressStyle() }

    static func grokLiquid(
        pressScale: CGFloat = 1.055,
        maxStretch: CGFloat = 0.22,
        maxShift: CGFloat = 7.5,
        cornerRadius: CGFloat = 16,
        haptics: Bool = true
    ) -> GrokLiquidPressStyle {
        GrokLiquidPressStyle(
            pressScale: pressScale,
            maxStretch: maxStretch,
            maxShift: maxShift,
            cornerRadius: cornerRadius,
            haptics: haptics
        )
    }
}

/// 为 `Menu`、`PhotosPicker` 等无法直接包裹 `GrokLiquidButton` 的原生控件提供同样的按压拉成椭圆动效（不拦截系统弹窗事件）。
struct GrokLiquidTouchModifier: ViewModifier {
    @Environment(\.colorScheme) private var scheme
    let pressScale: CGFloat
    let maxStretch: CGFloat
    let maxShift: CGFloat
    let cornerRadius: CGFloat

    @State private var morph = LiquidMorphState.rest
    @State private var viewSize: CGSize = .zero
    @State private var didHaptic = false

    func body(content: Content) -> some View {
        let transform = morph.affineTransform(
            size: viewSize,
            pressScale: pressScale,
            maxStretch: maxStretch,
            maxShift: maxShift
        )
        content
            .overlay {
                if morph.isPressed {
                    RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                        .fill(
                            RadialGradient(
                                colors: [
                                    Color.white.opacity(scheme == .dark ? 0.24 : 0.44),
                                    Color.white.opacity(0.0),
                                ],
                                center: morph.touchUnit,
                                startRadius: 2,
                                endRadius: max(viewSize.width, viewSize.height) * 0.78
                            )
                        )
                        .allowsHitTesting(false)
                }
            }
            .background(
                GeometryReader { proxy in
                    Color.clear
                        .onAppear { viewSize = proxy.size }
                        .onChange(of: proxy.size) { _, newSize in viewSize = newSize }
                }
            )
            .projectionEffect(ProjectionTransform(transform))
            .simultaneousGesture(
                DragGesture(minimumDistance: 0, coordinateSpace: .local)
                    .onChanged { value in
                        if !didHaptic {
                            didHaptic = true
                            Haptics.soft()
                        }
                        let w = max(viewSize.width, 1)
                        let h = max(viewSize.height, 1)
                        withAnimation(.interactiveSpring(response: 0.16, dampingFraction: 0.72)) {
                            morph = LiquidMorphState(
                                isPressed: true,
                                translation: value.translation,
                                touchUnit: UnitPoint(
                                    x: min(max(value.location.x / w, 0), 1),
                                    y: min(max(value.location.y / h, 0), 1)
                                )
                            )
                        }
                    }
                    .onEnded { _ in
                        didHaptic = false
                        withAnimation(.spring(response: 0.36, dampingFraction: 0.50, blendDuration: 0.06)) {
                            morph = .rest
                        }
                    }
            )
    }
}

extension View {
    func grokLiquidTouch(
        pressScale: CGFloat = 1.075,
        maxStretch: CGFloat = 0.28,
        maxShift: CGFloat = 10.0,
        cornerRadius: CGFloat = 999
    ) -> some View {
        modifier(
            GrokLiquidTouchModifier(
                pressScale: pressScale,
                maxStretch: maxStretch,
                maxShift: maxShift,
                cornerRadius: cornerRadius
            )
        )
    }
}
