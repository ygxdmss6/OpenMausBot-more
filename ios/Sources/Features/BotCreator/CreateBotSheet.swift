import SwiftUI
import OpenMausBotCore

/// 「创建新 Bot」原生 Sheet（1:1 复刻中央实时预览 + 居中取名框 + 5+5+3 十三款有机造型 + 6×2 十二色盘 + 底部全宽创建胶囊）。
struct CreateBotSheet: View {
    @Environment(AppStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var scheme

    let onCreated: (WireBot) -> Void
    let onSwitchToNewGroup: () -> Void

    @State private var name = ""
    @State private var selectedShape: MascotSilhouette = .clover
    @State private var selectedSwatch: BotPaletteSwatch = BotPaletteSwatch.all[10] // 默认醒目玫红粉，如设计图
    @State private var floatPhase = false
    @State private var creating = false
    @State private var errorMessage: String?
    @FocusState private var nameFocused: Bool

    private let row1Shapes: [MascotSilhouette] = [.circle, .cloud, .squircle, .fourPoint, .clover]
    private let row2Shapes: [MascotSilhouette] = [.heart, .flower, .drop, .capsule, .triangle]
    private let row3Shapes: [MascotSilhouette] = [.shield, .star, .hexagon]

    private let colorRow1 = Array(BotPaletteSwatch.all.prefix(6))
    private let colorRow2 = Array(BotPaletteSwatch.all.suffix(6))

    private var trimmedName: String {
        name.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    var body: some View {
        VStack(spacing: 0) {
            // 顶栏：左侧关闭圆钮 + 居中标题 + 右侧轻量「建群聊」切换入口
            ZStack {
                Text("创建新 Bot")
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(GrokTheme.primaryInk(scheme))

                HStack {
                    GrokLiquidButton(pressScale: 1.09, maxStretch: 0.30, maxShift: 11) {
                        Haptics.light()
                        dismiss()
                    } label: {
                        Image(systemName: "xmark")
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundStyle(GrokTheme.primaryInk(scheme))
                            .frame(width: 38, height: 38)
                            .grokFloatingGlass(in: Circle(), shadowRadius: 8, shadowY: 2)
                    }

                    Spacer()

                    GrokLiquidButton(pressScale: 1.08, maxStretch: 0.28, maxShift: 10) {
                        Haptics.light()
                        onSwitchToNewGroup()
                    } label: {
                        HStack(spacing: 4) {
                            Image(systemName: "person.2")
                                .font(.system(size: 12.5, weight: .semibold))
                            Text("建群聊")
                                .font(.system(size: 13, weight: .semibold))
                        }
                        .foregroundStyle(GrokTheme.secondaryInk(scheme))
                        .padding(.horizontal, 12)
                        .padding(.vertical, 7)
                        .grokFloatingGlass(in: Capsule(), shadowRadius: 8, shadowY: 2)
                    }
                }
            }
            .padding(.horizontal, 18)
            .padding(.top, 16)

            ScrollView(showsIndicators: false) {
                VStack(spacing: 24) {
                    // 中央灵动大号实时预览区（附带三颗柔和悬浮小粒子）
                    previewHero
                        .padding(.top, 26)
                        .padding(.bottom, 8)

                    // 居中圆角取名输入框
                    TextField("为 Bot 取个名字", text: $name)
                        .focused($nameFocused)
                        .font(.system(size: 17, weight: .medium))
                        .multilineTextAlignment(.center)
                        .foregroundStyle(GrokTheme.primaryInk(scheme))
                        .submitLabel(.done)
                        .padding(.horizontal, 18)
                        .frame(height: 52)
                        .background(GrokTheme.cardSurface(scheme))
                        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                        .padding(.horizontal, 22)

                    // 13 款有机几何造型选择器（5 + 5 + 3 居中排布）
                    VStack(spacing: 14) {
                        shapeRow(row1Shapes)
                        shapeRow(row2Shapes)
                        shapeRow(row3Shapes)
                    }
                    .padding(.top, 4)

                    // 12 款配色色盘（6 × 2 居中排布）
                    VStack(spacing: 16) {
                        swatchRow(colorRow1)
                        swatchRow(colorRow2)
                    }
                    .padding(.top, 4)

                    if let errorMessage {
                        Text(errorMessage)
                            .font(.system(size: 13.5))
                            .foregroundStyle(.red)
                            .multilineTextAlignment(.center)
                            .padding(.horizontal, 24)
                    }
                }
                .padding(.bottom, 24)
            }
            .scrollDismissesKeyboard(.interactively)

            // 底部全宽圆角胶囊「创建」主按钮（液态随指形变）
            GrokLiquidButton(pressScale: 1.045, maxStretch: 0.18, maxShift: 8) {
                Task { await submitCreate() }
            } label: {
                HStack(spacing: 8) {
                    if creating {
                        ProgressView()
                            .tint(trimmedName.isEmpty ? .white : (scheme == .dark ? .black : .white))
                    }
                    Text(creating ? "正在创建…" : "创建")
                        .font(.system(size: 17, weight: .semibold))
                }
                .frame(maxWidth: .infinity)
                .frame(height: 54)
                .background(createButtonBackground)
                .foregroundStyle(createButtonForeground)
                .clipShape(Capsule())
            }
            .disabled(creating || trimmedName.isEmpty)
            .padding(.horizontal, 22)
            .padding(.top, 8)
            .padding(.bottom, 18)
        }
        .background(GrokTheme.appBackground(scheme).ignoresSafeArea())
        .presentationDragIndicator(.hidden)
        .presentationCornerRadius(32)
        .onAppear {
            withAnimation(.easeInOut(duration: 2.2).repeatForever(autoreverses: true)) {
                floatPhase = true
            }
        }
    }

    // MARK: - 预览舞台

    private var previewHero: some View {
        ZStack {
            // 柔和悬浮氛围小粒子
            Circle()
                .fill(selectedSwatch.color.opacity(0.65))
                .frame(width: 11, height: 11)
                .offset(x: 42, y: floatPhase ? -36 : -28)
            Circle()
                .fill(selectedSwatch.color.opacity(0.45))
                .frame(width: 8, height: 8)
                .offset(x: 34, y: floatPhase ? 34 : 42)
            Circle()
                .fill(selectedSwatch.color.opacity(0.55))
                .frame(width: 9, height: 9)
                .offset(x: -44, y: floatPhase ? 8 : -2)

            BotMascotView(
                silhouette: selectedShape,
                swatch: selectedSwatch,
                size: 86,
                working: creating
            )
            .scaleEffect(floatPhase ? 1.03 : 0.98)
            .shadow(color: selectedSwatch.color.opacity(0.22), radius: 18, y: 8)
            .animation(.spring(response: 0.34, dampingFraction: 0.68), value: selectedShape)
            .animation(.easeInOut(duration: 0.2), value: selectedSwatch)
        }
        .frame(height: 118)
    }

    // MARK: - 造型行与色盘行

    private func shapeRow(_ items: [MascotSilhouette]) -> some View {
        HStack(spacing: 12) {
            ForEach(items) { shape in
                let active = selectedShape == shape
                Button {
                    Haptics.light()
                    withAnimation(.spring(response: 0.28, dampingFraction: 0.72)) {
                        selectedShape = shape
                    }
                } label: {
                    ZStack {
                        if active {
                            OrganicMascotShape(silhouette: shape)
                                .stroke(GrokTheme.tertiaryInk(scheme).opacity(0.55), lineWidth: 2.5)
                                .frame(width: 52, height: 52)
                        }
                        BotMascotView(
                            silhouette: shape,
                            swatch: selectedSwatch,
                            size: 40
                        )
                    }
                    .frame(width: 54, height: 54)
                    .scaleEffect(active ? 1.06 : 1.0)
                }
                .buttonStyle(.grokLiquid(pressScale: 1.12, maxStretch: 0.28, maxShift: 8, cornerRadius: 999))
            }
        }
    }

    private func swatchRow(_ swatches: [BotPaletteSwatch]) -> some View {
        HStack(spacing: 18) {
            ForEach(swatches) { swatch in
                let active = selectedSwatch == swatch
                Button {
                    Haptics.light()
                    withAnimation(.easeInOut(duration: 0.16)) {
                        selectedSwatch = swatch
                    }
                } label: {
                    ZStack {
                        if active {
                            Circle()
                                .stroke(GrokTheme.tertiaryInk(scheme).opacity(0.65), lineWidth: 2)
                                .frame(width: 40, height: 40)
                        }
                        Circle()
                            .fill(swatch.color)
                            .frame(width: 31, height: 31)
                            .overlay(
                                Circle()
                                    .stroke(Color.black.opacity(scheme == .dark ? 0.2 : 0.08), lineWidth: 0.6)
                            )
                    }
                    .frame(width: 40, height: 40)
                }
                .buttonStyle(.grokLiquid(pressScale: 1.14, maxStretch: 0.30, maxShift: 8, cornerRadius: 999))
            }
        }
    }

    private var createButtonBackground: Color {
        if trimmedName.isEmpty {
            return scheme == .dark ? Color.white.opacity(0.18) : Color(hex: 0x7E828A)
        }
        return GrokTheme.primaryInk(scheme)
    }

    private var createButtonForeground: Color {
        if trimmedName.isEmpty {
            return Color.white.opacity(0.92)
        }
        return scheme == .dark ? Color.black : Color.white
    }

    private func submitCreate() async {
        guard !trimmedName.isEmpty else { return }
        creating = true
        errorMessage = nil
        nameFocused = false
        defer { creating = false }

        do {
            let bot = try await store.createBot(
                name: trimmedName,
                color: selectedSwatch.mausColor,
                mascotBody: selectedShape.serverBodyId,
                localShapeId: selectedShape.rawValue,
                mascotBodyColor: selectedSwatch.hex,
                mascotFaceColor: selectedSwatch.faceIsDark ? "black" : "white"
            )
            dismiss()
            onCreated(bot)
        } catch {
            errorMessage = error.localizedDescription
            Haptics.warning()
        }
    }
}
