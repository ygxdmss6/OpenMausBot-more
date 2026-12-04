import SwiftUI
import UIKit

/// Glisse 标志性「可拖动折射透镜分段控制栏」（1:1 对齐 glisse.kelvinzhang.com TabBar / SegmentedControl）：
/// - 支持轻点切换，也支持直接按住选中胶囊左右顺滑拖拽；
/// - 拖拽抬升瞬间透镜胶囊按 Glisse 物理曲线膨大并变得晶莹通透，通过 Metal `glisseLensRefract` 真实弯曲折射、
///   放大下方标签文字，并呈现 RGB 彩虹色散与 45° 双光源菲涅尔亮边；
/// - 松手以 Glisse 解析弹簧 `[stiffness=1024, damping=58.9]` 丝滑吸附到目标分段。
struct GlisseSegmentedControl<Item: Identifiable & Equatable>: View {
    @Environment(\.colorScheme) private var scheme

    let items: [Item]
    @Binding var selection: Item
    let title: (Item) -> String
    var dotColor: ((Item) -> Color?)? = nil
    var horizontalPadding: CGFloat = 11
    var verticalPadding: CGFloat = 6.5

    @State private var containerSize: CGSize = .zero
    @State private var isDragging = false
    @State private var dragCenterX: CGFloat? = nil
    @State private var lastHoveredIndex: Int? = nil

    private var selectedIndex: Int {
        items.firstIndex(of: selection) ?? 0
    }

    private func centerX(for index: Int, width: CGFloat) -> CGFloat {
        let count = max(items.count, 1)
        let segW = width / CGFloat(count)
        return segW * (CGFloat(index) + 0.5)
    }

    var body: some View {
        let count = max(items.count, 1)
        let width = max(containerSize.width, 1)
        let height = max(containerSize.height, 1)
        let segW = width / CGFloat(count)
        let activeCenterX = dragCenterX ?? centerX(for: selectedIndex, width: width)
        let lift: CGFloat = isDragging ? 1.0 : 0.0

        // 拖动时胶囊向四周弹性膨大（对齐 Glisse --lg-lens-grow）
        let lensW = max(24, segW - 6 + (isDragging ? 12 : 0))
        let lensH = max(20, height - 6 + (isDragging ? 9 : 0))
        let darkFlag: Float = scheme == .dark ? 1.0 : 0.0
        let lensCX = Float(activeCenterX)
        let lensCY = Float(height * 0.5)
        let lensHW = Float(lensW * 0.5)
        let lensHH = Float(lensH * 0.5)
        let lensR = Float(lensH * 0.5)
        let liftF = Float(lift)
        let szW = Float(width)
        let szH = Float(height)

        ZStack(alignment: .leading) {
            // 底层背景与分段文字（在拖拽态直接被 Metal 7-Tap 透镜真实折射放大并产生 RGB 色散！）
            HStack(spacing: 0) {
                ForEach(Array(items.enumerated()), id: \.element.id) { idx, item in
                    let isSelected = idx == selectedIndex
                    HStack(spacing: 4) {
                        Text(title(item))
                            .font(.system(size: 13, weight: isSelected ? .semibold : .medium))
                            .lineLimit(1)
                        if let dot = dotColor?(item) {
                            Circle()
                                .fill(dot)
                                .frame(width: 5.5, height: 5.5)
                        }
                    }
                    .foregroundStyle(isSelected ? GrokTheme.primaryInk(scheme) : GrokTheme.secondaryInk(scheme))
                    .frame(maxWidth: .infinity)
                    .padding(.horizontal, horizontalPadding)
                    .padding(.vertical, verticalPadding)
                    .contentShape(Rectangle())
                }
            }
            .padding(3)
            .background {
                if !isDragging {
                    // 静止态精致液态玻璃高亮底丸（无离屏光栅化，保持 120Hz 锐利清晰）
                    Capsule()
                        .fill(
                            scheme == .dark
                                ? Color.white.opacity(0.15)
                                : Color.white.opacity(0.92)
                        )
                        .overlay {
                            GlisseOpticalRimOverlay(
                                shape: Capsule(),
                                cornerRadius: lensH * 0.5,
                                rimShine: scheme == .dark ? 0.45 : 0.65,
                                dispersion: 0.95,
                                lift: 0.25,
                                touchUnit: .topLeading
                            )
                        }
                        .shadow(color: Color.black.opacity(scheme == .dark ? 0.34 : 0.09), radius: 5, y: 1.5)
                        .frame(width: max(20, segW - 6), height: max(20, height - 6))
                        .position(x: activeCenterX, y: height * 0.5)
                }
            }
            .layerEffect(
                ShaderLibrary.glisseLensRefract(
                    .float2(szW, szH),
                    .float2(lensCX, lensCY),
                    .float2(lensHW, lensHH),
                    .float(lensR),
                    .float(0.55),
                    .float(0.95),
                    .float(1.65),
                    .float(1.12),
                    .float(darkFlag),
                    .float(scheme == .dark ? 0.46 : 0.68),
                    .float(liftF)
                ),
                maxSampleOffset: CGSize(width: 28, height: 28),
                isEnabled: isDragging && containerSize.width > 10 && containerSize.height > 10
            )
        }
        .background(
            GeometryReader { proxy in
                Color.clear
                    .onAppear { containerSize = proxy.size }
                    .onChange(of: proxy.size) { _, next in containerSize = next }
            }
        )
        .grokFloatingGlass(in: Capsule(), variant: .regular, cornerRadiusHint: 999, shadowRadius: 10, shadowY: 3)
        .contentShape(Capsule())
        .highPriorityGesture(
            DragGesture(minimumDistance: 0, coordinateSpace: .local)
                .onChanged { value in
                    guard !items.isEmpty, containerSize.width > 1 else { return }
                    let w = containerSize.width
                    let segWidth = w / CGFloat(items.count)
                    let minX = segWidth * 0.5
                    let maxX = w - segWidth * 0.5
                    let rawX = value.location.x
                    // Glisse 越界橡皮筋阻尼（overshoot / 5）
                    let clampedX: CGFloat
                    if rawX < minX {
                        clampedX = minX - (minX - rawX) * 0.18
                    } else if rawX > maxX {
                        clampedX = maxX + (rawX - maxX) * 0.18
                    } else {
                        clampedX = rawX
                    }

                    let idx = min(max(Int(rawX / max(segWidth, 1)), 0), items.count - 1)
                    if !isDragging {
                        Haptics.soft()
                    }
                    if lastHoveredIndex != idx {
                        if lastHoveredIndex != nil { Haptics.light() }
                        lastHoveredIndex = idx
                        selection = items[idx]
                    }

                    // 对齐 Glisse 拖拽弹簧 [stiffness=2500, damping=94]
                    withAnimation(.interpolatingSpring(stiffness: 2500, damping: 94)) {
                        isDragging = true
                        dragCenterX = clampedX
                    }
                }
                .onEnded { value in
                    guard !items.isEmpty, containerSize.width > 1 else { return }
                    let segWidth = containerSize.width / CGFloat(items.count)
                    let idx = min(max(Int(value.location.x / max(segWidth, 1)), 0), items.count - 1)
                    selection = items[idx]
                    lastHoveredIndex = nil
                    // 对齐 Glisse 释放吸附弹簧 [stiffness=1024, damping=58.9]
                    withAnimation(.interpolatingSpring(stiffness: 1024, damping: 58.9)) {
                        isDragging = false
                        dragCenterX = nil
                    }
                }
        )
    }
}

/// Glisse 标志性「按住化作晶莹折射玻璃透镜」开关（1:1 对齐 glisse.kelvinzhang.com Switch）：
/// - 静止态：纯白温润胶囊滑块，干净苹果原生质感；
/// - 手指按住或左右拖动瞬间：滑块放大越出轨道边缘，白色实心面淡出至 15%，化作一颗晶莹液态玻璃球透镜，
///   通过 Metal `glisseLensRefract` 真实折射放大下方绿色/灰色轨道并泛出 RGB 色散与 5 层厚玻璃立体高光！
struct GlisseLiquidSwitch: View {
    @Environment(\.colorScheme) private var scheme
    @Environment(\.isEnabled) private var isEnabled

    @Binding var isOn: Bool

    @State private var isPressed = false
    @State private var dragOffset: CGFloat = 0

    private let totalW: CGFloat = 62
    private let totalH: CGFloat = 36
    private let trackW: CGFloat = 54
    private let trackH: CGFloat = 30
    private let thumbRestW: CGFloat = 32
    private let thumbRestH: CGFloat = 24
    private let travel: CGFloat = 17

    var body: some View {
        let baseCenterX = totalW * 0.5 + (isOn ? travel * 0.5 : -travel * 0.5)
        let rawCenterX = baseCenterX + dragOffset
        let minCX = totalW * 0.5 - travel * 0.5
        let maxCX = totalW * 0.5 + travel * 0.5
        let clampedCX: CGFloat = {
            if rawCenterX < minCX { return minCX - (minCX - rawCenterX) * 0.16 }
            if rawCenterX > maxCX { return maxCX + (rawCenterX - maxCX) * 0.16 }
            return rawCenterX
        }()
        let progress = min(max((clampedCX - minCX) / max(maxCX - minCX, 1), 0), 1)

        // 抬升态滑块膨大越过轨道（对齐 Glisse 0.65 -> 0.90 缩放比例）
        let thumbW = isPressed ? thumbRestW * 1.24 : thumbRestW
        let thumbH = isPressed ? thumbRestH * 1.32 : thumbRestH
        let darkFlag: Float = scheme == .dark ? 1.0 : 0.0

        ZStack {
            // 轨道层（在按住态被 Metal 7-Tap 透镜直接弯曲折射放大 + RGB 色散！）
            ZStack {
                Capsule()
                    .fill(
                        progress > 0.5
                            ? Color(hex: 0x34C759)
                            : (scheme == .dark ? Color.white.opacity(0.22) : Color.black.opacity(0.16))
                    )
                    .overlay(
                        Capsule()
                            .strokeBorder(Color.black.opacity(scheme == .dark ? 0.28 : 0.08), lineWidth: 0.7)
                    )
                    .frame(width: trackW, height: trackH)
            }
            .frame(width: totalW, height: totalH)
            .layerEffect(
                ShaderLibrary.glisseLensRefract(
                    .float2(Float(totalW), Float(totalH)),
                    .float2(Float(clampedCX), Float(totalH * 0.5)),
                    .float2(Float(thumbW * 0.5), Float(thumbH * 0.5)),
                    .float(Float(thumbH * 0.5)),
                    .float(0.45),
                    .float(1.15),
                    .float(1.55),
                    .float(1.22),
                    .float(darkFlag),
                    .float(0.85),
                    .float(isPressed ? 1.0 : 0.0)
                ),
                maxSampleOffset: CGSize(width: 24, height: 24),
                isEnabled: isPressed
            )

            // 滑块实心白面（按住瞬间淡出至 0.16，显露出下方晶莹透明的折射玻璃透镜）
            Capsule()
                .fill(Color.white.opacity(isPressed ? 0.16 : 0.98))
                .overlay {
                    GlisseOpticalRimOverlay(
                        shape: Capsule(),
                        cornerRadius: thumbH * 0.5,
                        rimShine: isPressed ? 0.92 : 0.35,
                        dispersion: isPressed ? 1.45 : 0.35,
                        lift: isPressed ? 1.0 : 0.0,
                        touchUnit: .topLeading
                    )
                }
                .overlay(
                    Capsule()
                        .strokeBorder(
                            Color.white.opacity(isPressed ? 0.75 : 0.35),
                            lineWidth: isPressed ? 1.2 : 0.6
                        )
                )
                .shadow(color: Color.black.opacity(isPressed ? 0.24 : 0.16), radius: isPressed ? 9 : 3.5, y: isPressed ? 4 : 1.5)
                .frame(width: thumbW, height: thumbH)
                .position(x: clampedCX, y: totalH * 0.5)
        }
        .frame(width: totalW, height: totalH)
        .opacity(isEnabled ? 1.0 : 0.48)
        .contentShape(Rectangle())
        .highPriorityGesture(
            DragGesture(minimumDistance: 0, coordinateSpace: .local)
                .onChanged { value in
                    guard isEnabled else { return }
                    if !isPressed {
                        Haptics.soft()
                    }
                    // 对齐 Glisse Switch 抬升弹簧 [stiffness=2000, damping=80]
                    withAnimation(.interpolatingSpring(stiffness: 2000, damping: 80)) {
                        isPressed = true
                    }
                    dragOffset = value.translation.width
                }
                .onEnded { value in
                    guard isEnabled else { return }
                    let moved = abs(value.translation.width)
                    let nextState: Bool
                    if moved < 6 {
                        nextState = !isOn
                    } else {
                        nextState = progress >= 0.5
                    }
                    if nextState != isOn {
                        Haptics.light()
                    }
                    // 对齐 Glisse Switch 落位弹簧 [stiffness=1000, damping=80]
                    withAnimation(.interpolatingSpring(stiffness: 1000, damping: 80)) {
                        isOn = nextState
                        isPressed = false
                        dragOffset = 0
                    }
                }
        )
        .accessibilityElement(children: .ignore)
        .accessibilityAddTraits(.isButton)
        .accessibilityValue(isOn ? "开启" : "关闭")
    }
}

/// Glisse 实景液态玻璃把玩卡片（置于 App 设置页，1:1 复刻 glisse.kelvinzhang.com 主页互动透镜与组件展示）：
/// 手指按住上方液态球面透镜可在炫彩流体壁纸上 360° 自由拖动，实时欣赏 Metal 7-Tap 光谱色散、
/// 穹顶弯曲折射、中心放大与 45° 双光源亮边！
struct GlissePlaygroundCard: View {
    @Environment(\.colorScheme) private var scheme

    private struct DemoTab: Identifiable, Equatable {
        let id: String
        let label: String
    }

    private let demoTabs = [
        DemoTab(id: "chat", label: "对话"),
        DemoTab(id: "chrome", label: "Chrome"),
        DemoTab(id: "glass", label: "液态玻璃"),
    ]

    @State private var selectedDemoTab = DemoTab(id: "glass", label: "液态玻璃")
    @State private var demoSwitchOn = true
    @State private var lensNorm = CGPoint(x: 0.5, y: 0.48)
    @State private var isLifted = false
    @State private var canvasSize: CGSize = .zero

    var body: some View {
        let w = max(canvasSize.width, 1)
        let h = max(canvasSize.height, 1)
        let lensW: CGFloat = isLifted ? 114 : 104
        let lensH: CGFloat = isLifted ? 64 : 58
        let cx = min(max(lensNorm.x * w, lensW * 0.5 + 8), max(lensW * 0.5 + 8, w - lensW * 0.5 - 8))
        let cy = min(max(lensNorm.y * h, lensH * 0.5 + 8), max(lensH * 0.5 + 8, h - lensH * 0.5 - 8))

        VStack(alignment: .leading, spacing: 12) {
            ZStack {
                // 苹果风流体渐变光带壁纸（高对比光波，最直观展现边缘折射与 7-Tap RGB 色散）
                ZStack {
                    LinearGradient(
                        colors: [
                            Color(hex: 0x0B1026),
                            Color(hex: 0x261447),
                            Color(hex: 0xA83254),
                            Color(hex: 0xFF6B35),
                        ],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                    Circle()
                        .fill(
                            RadialGradient(
                                colors: [Color(hex: 0xFFBE0B).opacity(0.92), Color(hex: 0xFF5400).opacity(0.0)],
                                center: .center,
                                startRadius: 6,
                                endRadius: 110
                            )
                        )
                        .frame(width: 220, height: 220)
                        .offset(x: -56, y: -24)
                    Circle()
                        .fill(
                            RadialGradient(
                                colors: [Color(hex: 0x00F5D4).opacity(0.85), Color(hex: 0x00BBF9).opacity(0.0)],
                                center: .center,
                                startRadius: 6,
                                endRadius: 105
                            )
                        )
                        .frame(width: 210, height: 210)
                        .offset(x: 78, y: 26)
                    VStack(spacing: 4) {
                        Text("Liquid Glass")
                            .font(.system(size: 22, weight: .bold, design: .rounded))
                            .foregroundStyle(.white.opacity(0.92))
                        Text("按住并拖动这颗玻璃透镜感受真实折射与色散")
                            .font(.system(size: 11.5, weight: .medium))
                            .foregroundStyle(.white.opacity(0.78))
                    }
                }
                .frame(maxWidth: .infinity)
                .frame(height: 156)
                .layerEffect(
                    ShaderLibrary.glisseLensRefract(
                        .float2(Float(w), Float(h)),
                        .float2(Float(cx), Float(cy)),
                        .float2(Float(lensW * 0.5), Float(lensH * 0.5)),
                        .float(Float(lensH * 0.5)),
                        .float(0.55),
                        .float(1.75),
                        .float(1.65),
                        .float(1.28),
                        .float(scheme == .dark ? 1.0 : 0.0),
                        .float(0.88),
                        .float(isLifted ? 1.0 : 0.0)
                    ),
                    maxSampleOffset: CGSize(width: 44, height: 44),
                    isEnabled: canvasSize.width > 20 && canvasSize.height > 20
                )
            }
            .background(
                GeometryReader { proxy in
                    Color.clear
                        .onAppear { canvasSize = proxy.size }
                        .onChange(of: proxy.size) { _, next in canvasSize = next }
                }
            )
            .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
            .contentShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
            .highPriorityGesture(
                DragGesture(minimumDistance: 0, coordinateSpace: .local)
                    .onChanged { value in
                        guard canvasSize.width > 1, canvasSize.height > 1 else { return }
                        if !isLifted {
                            Haptics.soft()
                        }
                        let nx = min(max(value.location.x / canvasSize.width, 0.14), 0.86)
                        let ny = min(max(value.location.y / canvasSize.height, 0.22), 0.78)
                        withAnimation(.interpolatingSpring(stiffness: 515, damping: 27.3)) {
                            isLifted = true
                            lensNorm = CGPoint(x: nx, y: ny)
                        }
                    }
                    .onEnded { _ in
                        withAnimation(.interpolatingSpring(stiffness: 250, damping: 11.8)) {
                            isLifted = false
                        }
                    }
            )

            HStack(spacing: 12) {
                GlisseSegmentedControl(
                    items: demoTabs,
                    selection: $selectedDemoTab,
                    title: { $0.label },
                    horizontalPadding: 8,
                    verticalPadding: 6
                )
                GlisseLiquidSwitch(isOn: $demoSwitchOn)
            }
        }
        .padding(.vertical, 4)
    }
}
