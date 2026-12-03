import SwiftUI
import UIKit
import OpenMausBotCore

enum ComputerSheetTab: String, CaseIterable, Identifiable {
    case screen
    case browser
    case fleet

    var id: String { rawValue }
    var title: String {
        switch self {
        case .screen: return "屏幕"
        case .browser: return "浏览器"
        case .fleet: return "全部云机"
        }
    }
}

/// 1:1 复刻电脑版「Bot 屏幕与工作位置管理窗口」+「内置浏览器实时画面」+「全部云机总览」：
/// - 实时查看云端桌面 / VPS / 私有桌面 / 这台 Mac 桌面画面（SSE 实时帧 + 定时抓帧 + 全屏双指缩放）；
/// - 完整支持「这台 Mac」只读投屏伴侣与最近工作快照回退，附带一键配置与测试连接；
/// - 完整接入原版内置浏览器 SSE 实时画面与触控交互（点击、滚动、前后退、地址栏跳转、输入文字、接管控制）；
/// - 3×2 六宫格一键切换工作位置，全按钮覆盖苹果原生「液态玻璃随指拉成椭圆」灵动交互。
struct BotComputerSheet: View {
    @Environment(AppStore.self) private var store
    @Environment(\.colorScheme) private var scheme
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL

    @State private var selectedBotId: String
    @State private var activeTab: ComputerSheetTab

    // 当前 Bot 屏幕与状态
    @State private var loadingStatus = false
    @State private var computerStatus: BotComputerStatus?
    @State private var localVmStatus: LocalVmStatus?
    @State private var controlSnapshot: BotComputerControlSnapshot?
    @State private var previewImage: UIImage?
    @State private var previewBadge: String?
    @State private var capturingFrame = false
    @State private var actionBusyLabel: String?
    @State private var errorMessage: String?
    @State private var infoMessage: String?
    @State private var fullscreenImage: UIImage?
    @State private var fullscreenTitle: String = ""
    @State private var pendingLocalAutoConfirm = false
    @State private var controlLeaseId = UUID().uuidString

    // 这台 Mac 实时投屏状态与设置
    @State private var hostScreenConnected = false
    @State private var hostScreenLastError: String?
    @State private var showHostBridgeConfig = false
    @State private var draftHostScreenUrl = ""
    @State private var draftHostScreenToken = ""
    @State private var testingHostScreen = false

    // 内置浏览器实时交互流状态
    @State private var browserImage: UIImage?
    @State private var browserDeviceWidth: Int = 1280
    @State private var browserDeviceHeight: Int = 800
    @State private var browserViewerId: String?
    @State private var browserUrlText: String = ""
    @State private var browserControlling = false
    @State private var browserHeld = false
    @State private var browserWaitingReason: String?
    @State private var browserErrorText: String?
    @State private var browserStreamNonce = 0
    @State private var browserConnecting = false
    @State private var showBrowserTypePrompt = false
    @State private var browserTypeInput = ""
    @State private var browserTypePressEnter = true

    // 全部云机总览状态
    @State private var loadingFleet = false
    @State private var overviewRows: [BotComputerRow] = []
    @State private var boatsPayload: ManagedBoatsPayload?
    @State private var vpsPayload: ManagedVpsPayload?
    @State private var localVmInventory: LocalVmInventoryPayload?

    // 真实 Chrome 资料驻留新增槽位弹窗
    @State private var showCreateChromeSlotSheet = false
    @State private var draftChromeSlotLabel = ""
    @State private var draftChromeSlotId = ""
    @State private var draftChromeSlotAutoBind = true

    init(botId: String? = nil, initialTab: ComputerSheetTab = .screen) {
        _selectedBotId = State(initialValue: botId ?? "")
        _activeTab = State(initialValue: initialTab)
    }

    private var bot: WireBot? {
        if !selectedBotId.isEmpty, let match = store.bots.first(where: { $0.id == selectedBotId }) {
            return match
        }
        return store.heroBot ?? store.bots.first
    }

    /// 实际生效的工作位置（优先采用服务端计算出的 `surface`，未返回时退回 Bot 配置）
    private var resolvedSurface: String {
        if let explicit = bot?.computer, !explicit.isEmpty {
            return explicit
        }
        return computerStatus?.surface ?? "auto"
    }

    private var currentCloudBackend: String {
        bot?.cloudBackend ?? computerStatus?.backend ?? "box"
    }

    private var isCloudReady: Bool {
        guard resolvedSurface == "cloud" else { return false }
        if currentCloudBackend == "vps" {
            return computerStatus?.ready == true
        }
        let st = (computerStatus?.box?.state ?? computerStatus?.state ?? "").lowercased()
        return ["running", "ready", "started", "active"].contains(st)
    }

    private var isVmReady: Bool {
        resolvedSurface == "vm" && localVmStatus?.ready == true
    }

    private var isLocalSurface: Bool {
        resolvedSurface == "local"
    }

    private var canCaptureLiveScreen: Bool {
        isCloudReady || isVmReady
    }

    private var isControlHeld: Bool {
        controlSnapshot?.held == true
    }

    private var cloudConfigured: Bool {
        let boxReady = store.serverComputerConfig?.box?.configured == true || store.serverComputerConfig?.box?.included == true
        let vpsReady = store.serverComputerConfig?.vps?.configured == true
        return boxReady || vpsReady || computerStatus?.configured == true
    }

    private var sseLiveScreenImage: UIImage? {
        guard let bot else { return nil }
        return store.liveScreenFramesByBot[bot.id]?.image
    }

    private var displayedScreenImage: UIImage? {
        if canCaptureLiveScreen {
            return previewImage ?? sseLiveScreenImage
        }
        if isLocalSurface {
            return previewImage ?? sseLiveScreenImage
        }
        return sseLiveScreenImage ?? previewImage
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                topSegmentHeader

                switch activeTab {
                case .screen:
                    screenTabBody
                case .browser:
                    browserTabBody
                case .fleet:
                    fleetTabBody
                }
            }
            .background(GrokTheme.appBackground(scheme).ignoresSafeArea())
            .toolbar(.hidden, for: .navigationBar)
            .onAppear {
                store.setLiveScreensEnabled(true)
                draftHostScreenUrl = store.hostScreenUrl
                draftHostScreenToken = store.hostScreenToken
            }
            .onDisappear {
                store.setLiveScreensEnabled(false)
            }
            .task(id: "\(selectedBotId):\(activeTab.rawValue)") {
                if selectedBotId.isEmpty, let first = store.heroBot ?? store.bots.first {
                    selectedBotId = first.id
                }
                await store.loadBrowserIsolationState()
                switch activeTab {
                case .screen:
                    await reloadBotComputerState(alsoCapture: true)
                case .browser:
                    break
                case .fleet:
                    await reloadFleetInventory()
                }
            }
            // 云端桌面 / 私有桌面定时抓帧
            .task(id: "poll:\(selectedBotId):\(resolvedSurface):\(canCaptureLiveScreen):\(activeTab.rawValue)") {
                guard activeTab == .screen && canCaptureLiveScreen else { return }
                while !Task.isCancelled {
                    let intervalSec: UInt64 = (bot?.isWorking == true) ? 3 : 14
                    try? await Task.sleep(nanoseconds: intervalSec * 1_000_000_000)
                    if Task.isCancelled { break }
                    await captureFrame(silent: true)
                }
            }
            // 这台 Mac 实时投屏轮询
            .task(id: "hostPoll:\(selectedBotId):\(resolvedSurface):\(activeTab.rawValue):\(store.hostScreenUrl):\(store.hostScreenToken)") {
                guard activeTab == .screen && isLocalSurface else { return }
                await captureHostScreenFrame(silent: true)
                while !Task.isCancelled {
                    let intervalMs: UInt64 = hostScreenConnected
                        ? ((bot?.isWorking == true) ? 1_400 : 2_800)
                        : 7_500
                    try? await Task.sleep(nanoseconds: intervalMs * 1_000_000)
                    if Task.isCancelled { break }
                    await captureHostScreenFrame(silent: true)
                }
            }
            // 内置浏览器 SSE 实时交互流
            .task(id: "browserLive:\(selectedBotId):\(activeTab.rawValue):\(browserStreamNonce)") {
                guard activeTab == .browser, let currentBot = bot else { return }
                await runBrowserLiveStream(bot: currentBot)
            }
            .alert("切换到「这台 Mac」确认", isPresented: $pendingLocalAutoConfirm) {
                Button("取消", role: .cancel) {}
                Button("确认切换") {
                    Task { await applyPlaceSelection(mode: "local", acknowledgeLocalAuto: true) }
                }
            } message: {
                Text("当前 Bot 处于自动审批模式，切换到「这台 Mac」后它可以直接访问你电脑上的文件与应用。确认切换吗？")
            }
            .sheet(isPresented: $showHostBridgeConfig) {
                hostScreenConfigSheet
            }
            .sheet(isPresented: $showBrowserTypePrompt) {
                browserTypeInputSheet
            }
            .sheet(isPresented: $showCreateChromeSlotSheet) {
                createChromeSlotSheet
            }
            .fullScreenCover(isPresented: Binding(
                get: { fullscreenImage != nil },
                set: { if !$0 { fullscreenImage = nil } }
            )) {
                if let img = fullscreenImage {
                    LocalImageFullscreenViewer(image: img, title: fullscreenTitle)
                }
            }
        }
    }

    // MARK: - 顶部居中圆角分段栏（屏幕 / 浏览器 / 全部云机）

    private var topSegmentHeader: some View {
        HStack(spacing: 8) {
            GrokLiquidButton(pressScale: 1.09, maxStretch: 0.30, maxShift: 9) {
                Task {
                    await store.loadBrowserIsolationState()
                    switch activeTab {
                    case .screen:
                        await reloadBotComputerState(alsoCapture: true)
                    case .browser:
                        browserStreamNonce += 1
                    case .fleet:
                        await reloadFleetInventory()
                    }
                }
            } label: {
                Image(systemName: "arrow.clockwise")
                    .font(.system(size: 14.5, weight: .semibold))
                    .foregroundStyle(GrokTheme.secondaryInk(scheme))
                    .frame(width: 34, height: 34)
                    .grokFloatingGlass(cornerRadius: 17)
            }
            .accessibilityLabel("刷新")

            Spacer(minLength: 4)

            HStack(spacing: 3) {
                ForEach(ComputerSheetTab.allCases) { tab in
                    let active = activeTab == tab
                    GrokLiquidButton(pressScale: 1.06, maxStretch: 0.24, maxShift: 7, highlightCornerRadius: 999) {
                        withAnimation(.spring(response: 0.28, dampingFraction: 0.78)) {
                            activeTab = tab
                        }
                    } label: {
                        HStack(spacing: 4) {
                            Text(tab.title)
                                .font(.system(size: 13, weight: active ? .semibold : .medium))
                                .lineLimit(1)
                            if tab == .screen && (bot?.isWorking == true || isControlHeld || isCloudReady || isVmReady || hostScreenConnected) {
                                Circle()
                                    .fill(Color.green)
                                    .frame(width: 5.5, height: 5.5)
                            } else if tab == .browser && (browserImage != nil || browserControlling) {
                                Circle()
                                    .fill(browserControlling ? GrokTheme.accent : Color.green)
                                    .frame(width: 5.5, height: 5.5)
                            }
                        }
                        .foregroundStyle(active ? GrokTheme.primaryInk(scheme) : GrokTheme.secondaryInk(scheme))
                        .padding(.horizontal, 12)
                        .padding(.vertical, 6.5)
                        .background(active ? GrokTheme.appBackground(scheme) : Color.clear)
                        .clipShape(Capsule())
                        .shadow(color: active ? Color.black.opacity(scheme == .dark ? 0.28 : 0.08) : .clear, radius: 4, y: 1)
                    }
                }
            }
            .padding(3)
            .grokFloatingGlass(cornerRadius: 999)

            Spacer(minLength: 4)

            GrokLiquidButton(pressScale: 1.09, maxStretch: 0.30, maxShift: 9) {
                dismiss()
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 13.5, weight: .semibold))
                    .foregroundStyle(GrokTheme.secondaryInk(scheme))
                    .frame(width: 34, height: 34)
                    .grokFloatingGlass(cornerRadius: 17)
            }
            .accessibilityLabel("关闭")
        }
        .padding(.horizontal, 14)
        .padding(.top, 12)
        .padding(.bottom, 10)
    }

    // MARK: - 1. 「屏幕」标签页

    private var screenTabBody: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                if let bot {
                    screenPreviewSection(bot: bot)

                    if let errorMessage, !errorMessage.isEmpty {
                        HStack(spacing: 8) {
                            Image(systemName: "exclamationmark.triangle.fill")
                                .font(.system(size: 13))
                                .foregroundStyle(.red)
                            Text(errorMessage)
                                .font(.system(size: 12.5))
                                .foregroundStyle(.red)
                            Spacer()
                            Button {
                                self.errorMessage = nil
                            } label: {
                                Image(systemName: "xmark.circle.fill")
                                    .foregroundStyle(.red.opacity(0.65))
                            }
                            .buttonStyle(.grokLiquid(cornerRadius: 999))
                        }
                        .padding(.horizontal, 12)
                        .padding(.vertical, 9)
                        .background(Color.red.opacity(0.10))
                        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                    }

                    if let infoMessage, !infoMessage.isEmpty {
                        HStack(spacing: 8) {
                            Image(systemName: "checkmark.circle.fill")
                                .font(.system(size: 13))
                                .foregroundStyle(.green)
                            Text(infoMessage)
                                .font(.system(size: 12.5))
                                .foregroundStyle(GrokTheme.secondaryInk(scheme))
                            Spacer()
                        }
                        .padding(.horizontal, 12)
                        .padding(.vertical, 9)
                        .background(GrokTheme.cardSurface(scheme))
                        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                    }

                    if isControlHeld {
                        VStack(alignment: .leading, spacing: 8) {
                            HStack(spacing: 6) {
                                Circle().fill(Color.green).frame(width: 7, height: 7)
                                Text("你已接管 \(bot.name) 的电脑控制权")
                                    .font(.system(size: 13.5, weight: .semibold))
                                    .foregroundStyle(GrokTheme.primaryInk(scheme))
                            }
                            Text("操作期间 Bot 会保持暂停等待；完成后点下方按钮将控制权交还给 Bot。")
                                .font(.system(size: 12.5))
                                .foregroundStyle(GrokTheme.secondaryInk(scheme))
                            Button {
                                Task { await toggleTakeControl(take: false) }
                            } label: {
                                HStack(spacing: 6) {
                                    Image(systemName: "hand.raised.slash.fill")
                                    Text("交还控制给 \(bot.name)")
                                }
                                .font(.system(size: 13.5, weight: .semibold))
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 9.5)
                                .background(GrokTheme.accent)
                                .foregroundStyle(.white)
                                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                            }
                            .buttonStyle(.grokLiquid(cornerRadius: 12))
                            .disabled(actionBusyLabel != nil)
                        }
                        .padding(14)
                        .background(GrokTheme.accent.opacity(0.11))
                        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: 16, style: .continuous)
                                .stroke(GrokTheme.accent.opacity(0.32), lineWidth: 1)
                        )
                    }

                    if canCaptureLiveScreen {
                        computerQuickActionsRow(bot: bot)
                    } else if isLocalSurface {
                        localMacQuickActionsRow(bot: bot)
                    }

                    whereBotWorksCard(bot: bot)
                    chromeHomeIsolationCard(bot: bot)
                    browserToggleCard(bot: bot)
                } else {
                    Text("尚未加载到任何 Bot")
                        .font(.system(size: 14))
                        .foregroundStyle(GrokTheme.secondaryInk(scheme))
                        .frame(maxWidth: .infinity)
                        .padding(.top, 60)
                }
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 28)
        }
    }

    private func screenPreviewSection(bot: WireBot) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                HStack(spacing: 7) {
                    BotMascotView(
                        bot: bot,
                        localShapeId: store.localMascotShape(for: bot.id),
                        size: 20,
                        working: bot.isWorking
                    )
                    Text("\(bot.name) 的屏幕")
                        .font(.system(size: 14, weight: .medium))
                        .foregroundStyle(GrokTheme.secondaryInk(scheme))
                }
                Spacer()
                HStack(spacing: 5) {
                    if isControlHeld {
                        Circle().fill(Color.green).frame(width: 6, height: 6)
                        Text("已接管控制")
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(GrokTheme.primaryInk(scheme))
                    } else if isLocalSurface && hostScreenConnected {
                        Circle().fill(Color.green).frame(width: 6, height: 6)
                        Text("Mac 实时桌面")
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(GrokTheme.primaryInk(scheme))
                    } else {
                        Text(surfaceBadgeText)
                            .font(.system(size: 12))
                            .foregroundStyle(GrokTheme.tertiaryInk(scheme))
                    }
                }
            }

            ZStack {
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .fill(GrokTheme.cardSurface(scheme))

                if let img = displayedScreenImage {
                    Button {
                        fullscreenImage = img
                        fullscreenTitle = "\(bot.name) 的屏幕"
                    } label: {
                        ZStack {
                            Image(uiImage: img)
                                .resizable()
                                .aspectRatio(contentMode: .fit)
                                .frame(maxWidth: .infinity, maxHeight: .infinity)

                            VStack {
                                HStack {
                                    if let badge = previewBadge, !badge.isEmpty {
                                        HStack(spacing: 4) {
                                            if hostScreenConnected || canCaptureLiveScreen {
                                                Circle().fill(Color.green).frame(width: 5.5, height: 5.5)
                                            }
                                            Text(badge)
                                                .font(.system(size: 10.5, weight: .medium))
                                        }
                                        .foregroundStyle(.white)
                                        .padding(.horizontal, 8.5)
                                        .padding(.vertical, 4.5)
                                        .background(Color.black.opacity(0.60))
                                        .clipShape(Capsule())
                                    }
                                    Spacer()
                                    HStack(spacing: 4) {
                                        if capturingFrame {
                                            ProgressView().controlSize(.mini).tint(.white)
                                        } else {
                                            Image(systemName: "arrow.up.left.and.arrow.down.right")
                                                .font(.system(size: 10.5, weight: .semibold))
                                        }
                                        Text("全屏查看")
                                            .font(.system(size: 11, weight: .medium))
                                    }
                                    .foregroundStyle(.white)
                                    .padding(.horizontal, 9)
                                    .padding(.vertical, 5)
                                    .background(Color.black.opacity(0.62))
                                    .clipShape(Capsule())
                                }
                                Spacer()
                            }
                            .padding(10)
                        }
                    }
                    .buttonStyle(.grokLiquid(pressScale: 1.02, maxStretch: 0.08, maxShift: 4, cornerRadius: 16))
                } else {
                    screenPlaceholderContent(bot: bot)
                }
            }
            .aspectRatio(16.0 / 10.0, contentMode: .fit)
            .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .stroke(isControlHeld ? GrokTheme.accent : GrokTheme.hairline(scheme), lineWidth: isControlHeld ? 1.6 : 0.7)
            )
        }
    }

    @ViewBuilder
    private func screenPlaceholderContent(bot: WireBot) -> some View {
        VStack(spacing: 9) {
            if loadingStatus || actionBusyLabel != nil || (canCaptureLiveScreen && capturingFrame) {
                ProgressView()
                Text(actionBusyLabel ?? (canCaptureLiveScreen ? "正在获取实时画面…" : "正在检查电脑状态…"))
                    .font(.system(size: 13))
                    .foregroundStyle(GrokTheme.secondaryInk(scheme))
            } else if isLocalSurface {
                Image(systemName: "desktopcomputer")
                    .font(.system(size: 25))
                    .foregroundStyle(GrokTheme.accent)
                Text("当前正在使用你这台 Mac")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(GrokTheme.primaryInk(scheme))
                Text(hostScreenLastError ?? "在 Mac 双击启动只读桌面投屏伴侣后，即可在手机实时观看这台 Mac 的屏幕。")
                    .font(.system(size: 11.5))
                    .foregroundStyle(GrokTheme.secondaryInk(scheme))
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 16)
                    .lineLimit(3)
                HStack(spacing: 8) {
                    Button {
                        draftHostScreenUrl = store.hostScreenUrl
                        draftHostScreenToken = store.hostScreenToken
                        showHostBridgeConfig = true
                    } label: {
                        Label("配置 Mac 投屏", systemImage: "slider.horizontal.3")
                            .font(.system(size: 12.5, weight: .semibold))
                            .padding(.horizontal, 12)
                            .padding(.vertical, 7.5)
                            .background(GrokTheme.accent)
                            .foregroundStyle(.white)
                            .clipShape(Capsule())
                    }
                    .buttonStyle(.grokLiquid(cornerRadius: 999))

                    Button {
                        withAnimation(.spring(response: 0.28, dampingFraction: 0.78)) {
                            activeTab = .browser
                        }
                    } label: {
                        Label("看内置浏览器", systemImage: "globe")
                            .font(.system(size: 12.5, weight: .medium))
                            .padding(.horizontal, 12)
                            .padding(.vertical, 7.5)
                            .background(GrokTheme.raisedSurface(scheme))
                            .foregroundStyle(GrokTheme.primaryInk(scheme))
                            .clipShape(Capsule())
                    }
                    .buttonStyle(.grokLiquid(cornerRadius: 999))
                }
            } else if resolvedSurface == "cloud" {
                cloudPlaceholderView(bot: bot)
            } else if resolvedSurface == "vm" {
                vmPlaceholderView(bot: bot)
            } else if resolvedSurface == "browser" {
                Image(systemName: "globe")
                    .font(.system(size: 25))
                    .foregroundStyle(GrokTheme.accent)
                Text("当前正在使用内置浏览器")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(GrokTheme.primaryInk(scheme))
                Text("\(bot.name) 正在专属浏览器中浏览网页与操作，可随时切到实时交互画面观看或接管。")
                    .font(.system(size: 11.5))
                    .foregroundStyle(GrokTheme.secondaryInk(scheme))
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 16)
                Button {
                    withAnimation(.spring(response: 0.28, dampingFraction: 0.78)) {
                        activeTab = .browser
                    }
                } label: {
                    Label("查看实时浏览器画面", systemImage: "play.fill")
                        .font(.system(size: 12.5, weight: .semibold))
                        .padding(.horizontal, 14)
                        .padding(.vertical, 8)
                        .background(GrokTheme.accent)
                        .foregroundStyle(.white)
                        .clipShape(Capsule())
                }
                .buttonStyle(.grokLiquid(cornerRadius: 999))
            } else if resolvedSurface == "off" && bot.isUsingRealChromeHome {
                let slotLabel = store.chromeHomeDisplayLabel(for: bot)
                Image(systemName: "checkmark.shield.fill")
                    .font(.system(size: 27))
                    .foregroundStyle(.green)
                Text("已住进专属 Chrome「\(slotLabel.isEmpty ? "已绑定" : slotLabel)」")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(GrokTheme.primaryInk(scheme))
                    .multilineTextAlignment(.center)
                Text("物理鼠标控制已自动关闭，\(bot.name) 仅通过 CDP 操控该独立 Chrome 资料窗口，完全不会影响其他用 Mac 鼠标的 Bot。")
                    .font(.system(size: 11.5))
                    .foregroundStyle(GrokTheme.secondaryInk(scheme))
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 18)
            } else if resolvedSurface == "off" {
                Image(systemName: "power")
                    .font(.system(size: 26))
                    .foregroundStyle(GrokTheme.tertiaryInk(scheme))
                Text("已关闭电脑与浏览器")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(GrokTheme.primaryInk(scheme))
                Text("在下方选择「这台 Mac」「云端桌面」或「私有桌面」即可重新启用。")
                    .font(.system(size: 12))
                    .foregroundStyle(GrokTheme.secondaryInk(scheme))
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 18)
            } else {
                Image(systemName: "sparkles")
                    .font(.system(size: 25))
                    .foregroundStyle(GrokTheme.secondaryInk(scheme))
                Text("自动分配工作位置")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(GrokTheme.primaryInk(scheme))
                Text("发消息后服务端会自动选择内置浏览器、这台 Mac 或云端桌面；也可点上方「浏览器」直看网页实时流。")
                    .font(.system(size: 11.5))
                    .foregroundStyle(GrokTheme.secondaryInk(scheme))
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 18)
                Button {
                    withAnimation(.spring(response: 0.28, dampingFraction: 0.78)) {
                        activeTab = .browser
                    }
                } label: {
                    Label("打开实时浏览器画面", systemImage: "globe")
                        .font(.system(size: 12.5, weight: .medium))
                        .padding(.horizontal, 13)
                        .padding(.vertical, 7.5)
                        .background(GrokTheme.raisedSurface(scheme))
                        .foregroundStyle(GrokTheme.primaryInk(scheme))
                        .clipShape(Capsule())
                }
                .buttonStyle(.grokLiquid(cornerRadius: 999))
            }
        }
        .padding(14)
    }

    @ViewBuilder
    private func cloudPlaceholderView(bot: WireBot) -> some View {
        let stateStr = (computerStatus?.box?.state ?? computerStatus?.container ?? computerStatus?.state ?? "").lowercased()
        let isTeam = computerStatus?.teamComputer != nil
        if computerStatus?.configured == false && !isTeam {
            Image(systemName: "cloud")
                .font(.system(size: 26))
                .foregroundStyle(GrokTheme.tertiaryInk(scheme))
            Text(currentCloudBackend == "vps" ? "尚未配置自建 VPS" : "尚未配置 Boat 云端桌面")
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(GrokTheme.primaryInk(scheme))
            Text(currentCloudBackend == "vps"
                 ? "请先在电脑端设置里填写 VPS SSH 别名，或下方切换为其他工作位置。"
                 : "请先在电脑端设置里配置 Boat 密钥，或切换为自建 VPS / 这台 Mac。")
                .font(.system(size: 12))
                .foregroundStyle(GrokTheme.secondaryInk(scheme))
                .multilineTextAlignment(.center)
                .padding(.horizontal, 16)
        } else {
            let isAsleep = ["archived", "stopped", "sleeping", "paused"].contains(stateStr)
            Image(systemName: isAsleep ? "moon.zzz.fill" : "cloud.fill")
                .font(.system(size: 26))
                .foregroundStyle(GrokTheme.accent)
            Text(isAsleep ? "云端桌面正在休眠" : (computerStatus?.problem ?? "云端桌面尚未启动"))
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(GrokTheme.primaryInk(scheme))
            if !isTeam {
                Button {
                    Task { await runCloudProvision() }
                } label: {
                    Label(isAsleep ? "唤醒云端桌面" : "启动云端桌面", systemImage: "play.fill")
                        .font(.system(size: 13, weight: .semibold))
                        .padding(.horizontal, 14)
                        .padding(.vertical, 8)
                        .background(GrokTheme.accent)
                        .foregroundStyle(.white)
                        .clipShape(Capsule())
                }
                .buttonStyle(.grokLiquid(cornerRadius: 999))
                .disabled(actionBusyLabel != nil || bot.isWorking)
            }
        }
    }

    @ViewBuilder
    private func vmPlaceholderView(bot: WireBot) -> some View {
        let vm = localVmStatus
        let container = vm?.container ?? "missing"
        Image(systemName: "shippingbox")
            .font(.system(size: 26))
            .foregroundStyle(GrokTheme.secondaryInk(scheme))
        Text(container == "stopped" ? "私有桌面已停止" : (vm?.problem ?? "私有桌面未运行"))
            .font(.system(size: 14, weight: .semibold))
            .foregroundStyle(GrokTheme.primaryInk(scheme))
            .multilineTextAlignment(.center)
        if container == "stopped" || (vm?.mode == "per-bot" && vm?.image == true && vm?.create_supported == true) {
            Button {
                let action = container == "stopped" ? "start" : "run"
                Task { await runLocalVmLifecycle(action: action, sharedMode: vm?.mode != "per-bot") }
            } label: {
                Label(container == "stopped" ? "启动私有桌面" : "创建私有桌面", systemImage: "play.fill")
                    .font(.system(size: 13, weight: .semibold))
                    .padding(.horizontal, 14)
                    .padding(.vertical, 8)
                    .background(GrokTheme.accent)
                    .foregroundStyle(.white)
                    .clipShape(Capsule())
            }
            .buttonStyle(.grokLiquid(cornerRadius: 999))
            .disabled(actionBusyLabel != nil || bot.isWorking)
        }
    }

    // MARK: - 快捷操作栏

    private func localMacQuickActionsRow(bot: WireBot) -> some View {
        HStack(spacing: 8) {
            Button {
                Task { await captureHostScreenFrame(silent: false) }
            } label: {
                Label("刷新桌面", systemImage: "arrow.clockwise")
                    .font(.system(size: 13, weight: .medium))
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 9.5)
                    .background(GrokTheme.cardSurface(scheme))
                    .foregroundStyle(GrokTheme.primaryInk(scheme))
                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            }
            .buttonStyle(.grokLiquid(cornerRadius: 12))
            .disabled(capturingFrame)

            Button {
                draftHostScreenUrl = store.hostScreenUrl
                draftHostScreenToken = store.hostScreenToken
                showHostBridgeConfig = true
            } label: {
                Label(hostScreenConnected ? "投屏设置" : "配置投屏", systemImage: "slider.horizontal.3")
                    .font(.system(size: 13, weight: .semibold))
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 9.5)
                    .background(hostScreenConnected ? GrokTheme.cardSurface(scheme) : GrokTheme.accent)
                    .foregroundStyle(hostScreenConnected ? GrokTheme.primaryInk(scheme) : Color.white)
                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            }
            .buttonStyle(.grokLiquid(cornerRadius: 12))

            Button {
                withAnimation(.spring(response: 0.28, dampingFraction: 0.78)) {
                    activeTab = .browser
                }
            } label: {
                Label("浏览器", systemImage: "globe")
                    .font(.system(size: 13, weight: .medium))
                    .padding(.horizontal, 12)
                    .padding(.vertical, 9.5)
                    .background(GrokTheme.cardSurface(scheme))
                    .foregroundStyle(GrokTheme.primaryInk(scheme))
                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            }
            .buttonStyle(.grokLiquid(cornerRadius: 12))
        }
    }

    private func computerQuickActionsRow(bot: WireBot) -> some View {
        HStack(spacing: 8) {
            Button {
                Task { await captureFrame(silent: false) }
            } label: {
                Label("刷新", systemImage: "arrow.clockwise")
                    .font(.system(size: 13, weight: .medium))
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 9.5)
                    .background(GrokTheme.cardSurface(scheme))
                    .foregroundStyle(GrokTheme.primaryInk(scheme))
                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            }
            .buttonStyle(.grokLiquid(cornerRadius: 12))
            .disabled(capturingFrame || actionBusyLabel != nil)

            if !isControlHeld {
                Button {
                    Task { await toggleTakeControl(take: true) }
                } label: {
                    Label("接管控制", systemImage: "hand.raised.fill")
                        .font(.system(size: 13, weight: .semibold))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 9.5)
                        .background(GrokTheme.accent)
                        .foregroundStyle(.white)
                        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                }
                .buttonStyle(.grokLiquid(cornerRadius: 12))
                .disabled(actionBusyLabel != nil)
            }

            if isCloudReady || isVmReady {
                Button {
                    Task { await openRemoteDesktop() }
                } label: {
                    Label("远程桌面", systemImage: "arrow.up.right.square")
                        .font(.system(size: 13, weight: .medium))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 9.5)
                        .background(GrokTheme.cardSurface(scheme))
                        .foregroundStyle(GrokTheme.primaryInk(scheme))
                        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                }
                .buttonStyle(.grokLiquid(cornerRadius: 12))
                .disabled(actionBusyLabel != nil)
            }

            if isCloudReady && computerStatus?.teamComputer == nil {
                Button {
                    Task { await runCloudSleep() }
                } label: {
                    Label("休眠", systemImage: "moon.fill")
                        .font(.system(size: 13, weight: .medium))
                        .padding(.horizontal, 12)
                        .padding(.vertical, 9.5)
                        .background(GrokTheme.cardSurface(scheme))
                        .foregroundStyle(GrokTheme.secondaryInk(scheme))
                        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                }
                .buttonStyle(.grokLiquid(cornerRadius: 12))
                .disabled(actionBusyLabel != nil || bot.isWorking)
            } else if isVmReady && localVmStatus?.mode == "per-bot" {
                Button {
                    Task { await runLocalVmLifecycle(action: "stop", sharedMode: false) }
                } label: {
                    Label("停止", systemImage: "stop.fill")
                        .font(.system(size: 13, weight: .medium))
                        .padding(.horizontal, 12)
                        .padding(.vertical, 9.5)
                        .background(GrokTheme.cardSurface(scheme))
                        .foregroundStyle(GrokTheme.secondaryInk(scheme))
                        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                }
                .buttonStyle(.grokLiquid(cornerRadius: 12))
                .disabled(actionBusyLabel != nil || bot.isWorking)
            }
        }
    }

    // MARK: - 2. 「浏览器」实时可交互画面标签页（原版服务端原生支持）

    private var browserTabBody: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                if let bot {
                    // 顶部导航与地址栏
                    HStack(spacing: 6) {
                        Button {
                            Task { await postBrowserSimpleAction(type: "back") }
                        } label: {
                            Image(systemName: "chevron.left")
                                .font(.system(size: 13.5, weight: .semibold))
                                .foregroundStyle(GrokTheme.primaryInk(scheme))
                                .frame(width: 34, height: 34)
                                .background(GrokTheme.cardSurface(scheme))
                                .clipShape(Circle())
                        }
                        .buttonStyle(.grokLiquid(cornerRadius: 999))
                        .disabled(!browserControlling)
                        .opacity(browserControlling ? 1 : 0.45)

                        Button {
                            Task { await postBrowserSimpleAction(type: "forward") }
                        } label: {
                            Image(systemName: "chevron.right")
                                .font(.system(size: 13.5, weight: .semibold))
                                .foregroundStyle(GrokTheme.primaryInk(scheme))
                                .frame(width: 34, height: 34)
                                .background(GrokTheme.cardSurface(scheme))
                                .clipShape(Circle())
                        }
                        .buttonStyle(.grokLiquid(cornerRadius: 999))
                        .disabled(!browserControlling)
                        .opacity(browserControlling ? 1 : 0.45)

                        Button {
                            Task {
                                if browserControlling {
                                    await postBrowserSimpleAction(type: "reload")
                                } else {
                                    browserStreamNonce += 1
                                }
                            }
                        } label: {
                            Image(systemName: "arrow.clockwise")
                                .font(.system(size: 13, weight: .semibold))
                                .foregroundStyle(GrokTheme.primaryInk(scheme))
                                .frame(width: 34, height: 34)
                                .background(GrokTheme.cardSurface(scheme))
                                .clipShape(Circle())
                        }
                        .buttonStyle(.grokLiquid(cornerRadius: 999))

                        HStack(spacing: 6) {
                            Image(systemName: "globe")
                                .font(.system(size: 12))
                                .foregroundStyle(GrokTheme.tertiaryInk(scheme))
                            TextField("输入网址后回车跳转", text: $browserUrlText)
                                .font(.system(size: 13))
                                .foregroundStyle(GrokTheme.primaryInk(scheme))
                                .textInputAutocapitalization(.never)
                                .autocorrectionDisabled(true)
                                .keyboardType(.URL)
                                .submitLabel(.go)
                                .disabled(!browserControlling)
                                .onSubmit {
                                    let raw = browserUrlText.trimmingCharacters(in: .whitespacesAndNewlines)
                                    guard !raw.isEmpty else { return }
                                    let target = raw.contains("://") ? raw : "https://\(raw)"
                                    Task { await postBrowserActionDict(["type": "navigate", "url": target]) }
                                }
                        }
                        .padding(.horizontal, 11)
                        .frame(height: 34)
                        .background(GrokTheme.cardSurface(scheme))
                        .clipShape(Capsule())
                    }

                    // 实时浏览器画框（接管控制后可直接点击画面操作！）
                    ZStack {
                        RoundedRectangle(cornerRadius: 16, style: .continuous)
                            .fill(GrokTheme.cardSurface(scheme))

                        if let img = browserImage {
                            GeometryReader { geo in
                                ZStack {
                                    Image(uiImage: img)
                                        .resizable()
                                        .aspectRatio(contentMode: .fit)
                                        .frame(width: geo.size.width, height: geo.size.height)
                                        .contentShape(Rectangle())
                                        .onTapGesture { location in
                                            if browserControlling {
                                                let pt = mapTapToBrowserDevice(
                                                    location: location,
                                                    containerSize: geo.size,
                                                    imageSize: img.size,
                                                    deviceWidth: browserDeviceWidth,
                                                    deviceHeight: browserDeviceHeight
                                                )
                                                Haptics.light()
                                                Task { await sendBrowserClick(x: pt.x, y: pt.y) }
                                            } else {
                                                fullscreenImage = img
                                                fullscreenTitle = "\(bot.name) 的浏览器"
                                            }
                                        }

                                    VStack {
                                        HStack {
                                            HStack(spacing: 5) {
                                                Circle()
                                                    .fill(browserControlling ? GrokTheme.accent : Color.green)
                                                    .frame(width: 6, height: 6)
                                                Text(browserControlling ? "已接管 · 轻点画面即可点击" : "实时同步中")
                                                    .font(.system(size: 10.5, weight: .medium))
                                            }
                                            .foregroundStyle(.white)
                                            .padding(.horizontal, 9)
                                            .padding(.vertical, 4.5)
                                            .background(Color.black.opacity(0.62))
                                            .clipShape(Capsule())

                                            Spacer()

                                            GrokLiquidButton(pressScale: 1.07, maxStretch: 0.22, maxShift: 6) {
                                                fullscreenImage = img
                                                fullscreenTitle = "\(bot.name) 的浏览器"
                                            } label: {
                                                HStack(spacing: 4) {
                                                    Image(systemName: "arrow.up.left.and.arrow.down.right")
                                                        .font(.system(size: 10.5, weight: .semibold))
                                                    Text("全屏")
                                                        .font(.system(size: 11, weight: .medium))
                                                }
                                                .foregroundStyle(.white)
                                                .padding(.horizontal, 9)
                                                .padding(.vertical, 5)
                                                .background(Color.black.opacity(0.62))
                                                .clipShape(Capsule())
                                            }
                                        }
                                        Spacer()
                                    }
                                    .padding(10)
                                }
                            }
                        } else {
                            VStack(spacing: 10) {
                                if browserConnecting {
                                    ProgressView()
                                    Text("正在连接 \(bot.name) 的实时浏览器画面…")
                                        .font(.system(size: 13))
                                        .foregroundStyle(GrokTheme.secondaryInk(scheme))
                                } else if let waitReason = browserWaitingReason {
                                    ProgressView()
                                    Text("正在等待浏览器画面（\(waitReason)）…")
                                        .font(.system(size: 13))
                                        .foregroundStyle(GrokTheme.secondaryInk(scheme))
                                } else {
                                    Image(systemName: "globe")
                                        .font(.system(size: 26))
                                        .foregroundStyle(GrokTheme.accent)
                                    Text(browserErrorText ?? "\(bot.name) 尚未打开浏览器页面")
                                        .font(.system(size: 13.5, weight: .semibold))
                                        .foregroundStyle(GrokTheme.primaryInk(scheme))
                                        .multilineTextAlignment(.center)
                                        .padding(.horizontal, 16)
                                    Text("当 Bot 浏览网页或你点下方「接管控制」唤醒浏览器时，实时画面会自动呈现在这里。")
                                        .font(.system(size: 12))
                                        .foregroundStyle(GrokTheme.secondaryInk(scheme))
                                        .multilineTextAlignment(.center)
                                        .padding(.horizontal, 20)
                                    Button {
                                        browserStreamNonce += 1
                                    } label: {
                                        Label("重新连接画面", systemImage: "arrow.clockwise")
                                            .font(.system(size: 12.5, weight: .semibold))
                                            .padding(.horizontal, 14)
                                            .padding(.vertical, 8)
                                            .background(GrokTheme.accent)
                                            .foregroundStyle(.white)
                                            .clipShape(Capsule())
                                    }
                                    .buttonStyle(.grokLiquid(cornerRadius: 999))
                                }
                            }
                            .padding(16)
                        }
                    }
                    .aspectRatio(
                        max(1.2, min(2.0, CGFloat(browserDeviceWidth) / CGFloat(max(1, browserDeviceHeight)))),
                        contentMode: .fit
                    )
                    .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 16, style: .continuous)
                            .stroke(browserControlling ? GrokTheme.accent : GrokTheme.hairline(scheme), lineWidth: browserControlling ? 1.6 : 0.7)
                    )

                    // 浏览器控制与交互工具条
                    HStack(spacing: 8) {
                        Button {
                            Task {
                                await postBrowserSimpleAction(type: browserControlling ? "release" : "take")
                            }
                        } label: {
                            Label(
                                browserControlling ? "交还给 \(bot.name)" : "接管浏览器控制",
                                systemImage: browserControlling ? "hand.raised.slash.fill" : "hand.raised.fill"
                            )
                            .font(.system(size: 13, weight: .semibold))
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 10)
                            .background(browserControlling ? GrokTheme.cardSurface(scheme) : GrokTheme.accent)
                            .foregroundStyle(browserControlling ? GrokTheme.primaryInk(scheme) : Color.white)
                            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                        }
                        .buttonStyle(.grokLiquid(cornerRadius: 12))
                        .disabled(browserViewerId == nil)

                        if browserControlling {
                            Button {
                                browserTypeInput = ""
                                showBrowserTypePrompt = true
                            } label: {
                                Label("输入", systemImage: "keyboard")
                                    .font(.system(size: 13, weight: .medium))
                                    .padding(.horizontal, 12)
                                    .padding(.vertical, 10)
                                    .background(GrokTheme.cardSurface(scheme))
                                    .foregroundStyle(GrokTheme.primaryInk(scheme))
                                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                            }
                            .buttonStyle(.grokLiquid(cornerRadius: 12))

                            Button {
                                Task { await sendBrowserWheel(deltaY: -360) }
                            } label: {
                                Image(systemName: "arrow.up")
                                    .font(.system(size: 13.5, weight: .semibold))
                                    .frame(width: 38, height: 38)
                                    .background(GrokTheme.cardSurface(scheme))
                                    .foregroundStyle(GrokTheme.primaryInk(scheme))
                                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                            }
                            .buttonStyle(.grokLiquid(cornerRadius: 12))

                            Button {
                                Task { await sendBrowserWheel(deltaY: 360) }
                            } label: {
                                Image(systemName: "arrow.down")
                                    .font(.system(size: 13.5, weight: .semibold))
                                    .frame(width: 38, height: 38)
                                    .background(GrokTheme.cardSurface(scheme))
                                    .foregroundStyle(GrokTheme.primaryInk(scheme))
                                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                            }
                            .buttonStyle(.grokLiquid(cornerRadius: 12))
                        } else {
                            Button {
                                Task { await postBrowserSimpleAction(type: "restart") }
                            } label: {
                                Label("重启", systemImage: "arrow.counterclockwise")
                                    .font(.system(size: 13, weight: .medium))
                                    .padding(.horizontal, 12)
                                    .padding(.vertical, 10)
                                    .background(GrokTheme.cardSurface(scheme))
                                    .foregroundStyle(GrokTheme.secondaryInk(scheme))
                                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                            }
                            .buttonStyle(.grokLiquid(cornerRadius: 12))
                        }
                    }

                    if browserHeld && !browserControlling {
                        Text("另一台设备正在接管此浏览器，点击「接管浏览器控制」可切换至本机。")
                            .font(.system(size: 12))
                            .foregroundStyle(GrokTheme.secondaryInk(scheme))
                    }
                } else {
                    Text("尚未加载到任何 Bot")
                        .font(.system(size: 14))
                        .foregroundStyle(GrokTheme.secondaryInk(scheme))
                        .frame(maxWidth: .infinity)
                        .padding(.top, 60)
                }
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 28)
        }
    }

    // MARK: - 3. 「{Bot名} 的工作位置」3×2 六宫格

    private struct PlaceChoice: Identifiable {
        let id: String
        let mode: String?
        let title: String
        let subtitle: String?
        let icon: String
    }

    private func placeChoices(for bot: WireBot) -> [PlaceChoice] {
        let hostName = store.serverComputerConfig?.computerName?.trimmingCharacters(in: .whitespacesAndNewlines)
        let localLabel = (hostName?.isEmpty == false) ? hostName! : "这台 Mac"
        return [
            PlaceChoice(id: "auto", mode: nil, title: "自动", subtitle: nil, icon: "sparkles"),
            PlaceChoice(id: "cloud", mode: "cloud", title: "云端桌面", subtitle: cloudConfigured ? (currentCloudBackend == "vps" ? "VPS" : "Boat") : "请先配置", icon: "cloud"),
            PlaceChoice(id: "vm", mode: "vm", title: "私有桌面", subtitle: nil, icon: "shippingbox"),
            PlaceChoice(id: "local", mode: "local", title: localLabel, subtitle: nil, icon: "desktopcomputer"),
            PlaceChoice(id: "browser", mode: "browser", title: "浏览器", subtitle: nil, icon: "globe"),
            PlaceChoice(id: "off", mode: "off", title: "关闭", subtitle: nil, icon: "power"),
        ]
    }

    private func whereBotWorksCard(bot: WireBot) -> some View {
        let choices = placeChoices(for: bot)
        let columns = [
            GridItem(.flexible(), spacing: 8),
            GridItem(.flexible(), spacing: 8),
            GridItem(.flexible(), spacing: 8),
        ]

        return VStack(alignment: .leading, spacing: 12) {
            Text("\(bot.name) 的工作位置")
                .font(.system(size: 15.5, weight: .semibold))
                .foregroundStyle(GrokTheme.primaryInk(scheme))

            LazyVGrid(columns: columns, spacing: 8) {
                ForEach(choices) { choice in
                    let isSelected = (choice.mode == nil && (bot.computer == nil || bot.computer?.isEmpty == true))
                        || (choice.mode != nil && bot.computer == choice.mode)
                    Button {
                        guard !isSelected else { return }
                        if choice.mode == "local" && bot.approvalMode == "auto" {
                            pendingLocalAutoConfirm = true
                        } else {
                            Task { await applyPlaceSelection(mode: choice.mode, acknowledgeLocalAuto: false) }
                        }
                    } label: {
                        VStack(spacing: 6) {
                            Image(systemName: choice.icon)
                                .font(.system(size: 16.5, weight: isSelected ? .semibold : .regular))
                                .foregroundStyle(isSelected ? GrokTheme.accent : GrokTheme.secondaryInk(scheme))
                            Text(choice.title)
                                .font(.system(size: 12.5, weight: isSelected ? .semibold : .medium))
                                .foregroundStyle(isSelected ? GrokTheme.primaryInk(scheme) : GrokTheme.secondaryInk(scheme))
                                .lineLimit(1)
                            if let sub = choice.subtitle {
                                Text(sub)
                                    .font(.system(size: 10.5))
                                    .foregroundStyle(GrokTheme.tertiaryInk(scheme))
                                    .lineLimit(1)
                            }
                        }
                        .frame(maxWidth: .infinity, minHeight: 68)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 8)
                        .background(isSelected ? GrokTheme.accent.opacity(0.12) : GrokTheme.appBackground(scheme).opacity(0.6))
                        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: 12, style: .continuous)
                                .stroke(isSelected ? GrokTheme.accent.opacity(0.7) : GrokTheme.hairline(scheme), lineWidth: isSelected ? 1.3 : 0.7)
                        )
                    }
                    .buttonStyle(.grokLiquid(pressScale: 1.05, maxStretch: 0.20, maxShift: 6, cornerRadius: 12))
                    .disabled(actionBusyLabel != nil)
                }
            }

            Text(selectedPlaceDescription(for: bot))
                .font(.system(size: 12.5))
                .foregroundStyle(GrokTheme.secondaryInk(scheme))
                .fixedSize(horizontal: false, vertical: true)

            if bot.computer == "cloud" {
                VStack(alignment: .leading, spacing: 6) {
                    Text("云电脑服务源")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(GrokTheme.tertiaryInk(scheme))
                    Picker(
                        "云电脑服务源",
                        selection: Binding(
                            get: { currentCloudBackend },
                            set: { next in
                                guard next != currentCloudBackend else { return }
                                Task { await switchCloudBackend(next) }
                            }
                        )
                    ) {
                        Text("Boat 云端桌面").tag("box")
                        Text("自建 VPS").tag("vps")
                    }
                    .pickerStyle(.segmented)
                    .disabled(actionBusyLabel != nil || bot.isWorking)
                }
                .padding(.top, 2)
            }
        }
        .padding(14)
        .background(GrokTheme.cardSurface(scheme))
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
    }

    private func selectedPlaceDescription(for bot: WireBot) -> String {
        switch bot.computer {
        case nil:
            return "按任务需要，自动使用内置浏览器、这台电脑上的私有桌面或这台电脑的屏幕。"
        case "cloud":
            return currentCloudBackend == "vps"
                ? "\(bot.name) 会在你配置的自建 VPS 容器桌面中独立工作，不占用本机屏幕。"
                : "\(bot.name) 会在专属的 Boat 云端桌面中独立工作，不占用你本机的键鼠和屏幕。"
        case "vm":
            return "\(bot.name) 会在你电脑本地的隔离容器私有桌面中运行，保护宿主机环境。"
        case "local":
            return "\(bot.name) 可以在这里使用你的文件和应用程序；开启 Mac 桌面投屏伴侣后即可在手机实时观看。"
        case "browser":
            return "\(bot.name) 只使用自带的专属浏览器读取网页和填写表单。"
        case "off":
            return "已关闭电脑和浏览器工具，\(bot.name) 仅进行纯对话与已授权接口操作。"
        default:
            return "\(bot.name) 可以在这里使用你的文件和应用程序。"
        }
    }

    private var surfaceBadgeText: String {
        if let bot, bot.isUsingRealChromeHome && bot.computer != "local" {
            let label = store.chromeHomeDisplayLabel(for: bot)
            return label.isEmpty ? "Chrome 驻留" : "Chrome · \(label)"
        }
        switch resolvedSurface {
        case "local": return "这台电脑"
        case "cloud": return currentCloudBackend == "vps" ? "自建 VPS" : "云端桌面"
        case "vm": return "私有桌面"
        case "browser": return "内置浏览器"
        case "off": return "已关闭"
        default: return "自动"
        }
    }

    // MARK: - 3.5 防抢鼠标 · 专属 Chrome 资料驻留与原生多资料浏览器

    private func chromeHomeIsolationCard(bot: WireBot) -> some View {
        let chromeSlots = store.chromeHomeServers
        let nativeProfiles = store.browserProfiles
        let isRealChromeIsolated = bot.isUsingRealChromeHome && bot.computer != "local"
        let isNativeBrowserIsolated = bot.computer == "browser"
        let isMouseCrowded = bot.computer == "local" && store.localMacBotsCount > 1

        let badgeTitle: String
        let badgeColor: Color
        if isRealChromeIsolated {
            badgeTitle = "真实 Chrome · 零抢鼠标"
            badgeColor = .green
        } else if isNativeBrowserIsolated {
            badgeTitle = "内置浏览器 · 零抢鼠标"
            badgeColor = GrokTheme.accent
        } else if isMouseCrowded {
            badgeTitle = "与 \(store.localMacBotsCount - 1) 个 Bot 共用鼠标"
            badgeColor = .orange
        } else if bot.computer == "local" {
            badgeTitle = "使用物理 Mac 鼠标"
            badgeColor = .orange
        } else {
            badgeTitle = "可按需隔离浏览器"
            badgeColor = GrokTheme.secondaryInk(scheme)
        }

        return VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                Image(systemName: "shield.lefthalf.filled")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(isRealChromeIsolated ? Color.green : GrokTheme.accent)
                Text("防抢鼠标 · Chrome / 浏览器驻留")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(GrokTheme.primaryInk(scheme))
                    .lineLimit(1)
                Spacer(minLength: 4)
                Text(badgeTitle)
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(badgeColor)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3.5)
                    .background(badgeColor.opacity(0.14))
                    .clipShape(Capsule())
                    .lineLimit(1)
            }

            if bot.isUsingRealChromeHome && bot.computer == "local" {
                HStack(spacing: 8) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .font(.system(size: 13))
                        .foregroundStyle(.orange)
                    Text("已绑定 Chrome 资料槽，但尚未关闭物理 Mac 鼠标，可能仍会和其他 Bot 抢鼠标。")
                        .font(.system(size: 12))
                        .foregroundStyle(GrokTheme.secondaryInk(scheme))
                        .fixedSize(horizontal: false, vertical: true)
                    Button {
                        if let name = bot.chromeHomeMcpName {
                            Task { await bindBotToChromeHome(mcpName: name, label: store.chromeHomeDisplayLabel(for: bot)) }
                        }
                    } label: {
                        Text("关闭鼠标")
                            .font(.system(size: 11.5, weight: .semibold))
                            .padding(.horizontal, 10)
                            .padding(.vertical, 5.5)
                            .background(Color.orange)
                            .foregroundStyle(.white)
                            .clipShape(Capsule())
                    }
                    .buttonStyle(.grokLiquid(cornerRadius: 999))
                    .disabled(actionBusyLabel != nil)
                }
                .padding(10)
                .background(Color.orange.opacity(0.11))
                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            } else if isRealChromeIsolated, let boundMcp = bot.chromeHomeMcpName {
                let matched = chromeSlots.first(where: { $0.name == boundMcp })
                let label = store.chromeHomeDisplayLabel(for: bot)
                HStack(spacing: 10) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("当前已住进「\(label)」")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(GrokTheme.primaryInk(scheme))
                        Text(matched?.chromeHomePort != nil
                             ? "专属可见 Chrome 窗口 · 端口 :\(matched!.chromeHomePort!) · 物理鼠标已禁用"
                             : "专属真实 Chrome 窗口 · 物理鼠标已禁用")
                            .font(.system(size: 11.5))
                            .foregroundStyle(GrokTheme.secondaryInk(scheme))
                    }
                    Spacer()
                    Button {
                        Task { await unbindBotChromeHome() }
                    } label: {
                        Text("解除驻留")
                            .font(.system(size: 12, weight: .medium))
                            .padding(.horizontal, 10)
                            .padding(.vertical, 6)
                            .background(GrokTheme.raisedSurface(scheme))
                            .foregroundStyle(GrokTheme.primaryInk(scheme))
                            .clipShape(Capsule())
                    }
                    .buttonStyle(.grokLiquid(cornerRadius: 999))
                    .disabled(actionBusyLabel != nil)
                }
                .padding(10)
                .background(Color.green.opacity(0.10))
                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            }

            // 轨道二：真实 Chrome 资料驻留槽
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text("真实 Chrome 资料槽（独立窗口 · 零抢鼠标）")
                        .font(.system(size: 12.5, weight: .semibold))
                        .foregroundStyle(GrokTheme.secondaryInk(scheme))
                    Spacer()
                    if store.chromeHomeTemplate != nil {
                        Button {
                            draftChromeSlotLabel = ""
                            draftChromeSlotId = ""
                            draftChromeSlotAutoBind = true
                            showCreateChromeSlotSheet = true
                        } label: {
                            Label("新增槽位", systemImage: "plus")
                                .font(.system(size: 11.5, weight: .semibold))
                                .padding(.horizontal, 9)
                                .padding(.vertical, 4.5)
                                .background(GrokTheme.accent.opacity(0.14))
                                .foregroundStyle(GrokTheme.accent)
                                .clipShape(Capsule())
                        }
                        .buttonStyle(.grokLiquid(cornerRadius: 999))
                        .disabled(actionBusyLabel != nil)
                    }
                }

                if chromeSlots.isEmpty {
                    Text("在 Mac 上双击仓库中的 scripts/start-chrome-bot-homes.command 初始化首个真实 Chrome 资料槽后，即可在此一键把只需操控网页的 Bot 住进专属 Chrome 窗口，彻底不抢物理鼠标。")
                        .font(.system(size: 12))
                        .foregroundStyle(GrokTheme.tertiaryInk(scheme))
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(10)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(GrokTheme.appBackground(scheme).opacity(0.55))
                        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                } else {
                    VStack(spacing: 7) {
                        ForEach(chromeSlots) { srv in
                            let isCurrentSlot = bot.chromeHomeMcpName == srv.name
                            let residents = store.bots
                                .filter { $0.chromeHomeMcpName == srv.name }
                                .map(\.name)
                            HStack(spacing: 10) {
                                Image(systemName: isCurrentSlot ? "checkmark.circle.fill" : "macwindow")
                                    .font(.system(size: 16, weight: .medium))
                                    .foregroundStyle(isCurrentSlot ? Color.green : GrokTheme.secondaryInk(scheme))
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(srv.chromeHomeLabel)
                                        .font(.system(size: 13.5, weight: .semibold))
                                        .foregroundStyle(GrokTheme.primaryInk(scheme))
                                        .lineLimit(1)
                                    let portPart = srv.chromeHomePort.map { ":\($0)" } ?? srv.chromeHomeSlot
                                    let residentPart = residents.isEmpty ? "空闲" : "住户：\(residents.joined(separator: "、"))"
                                    Text("端口 \(portPart) · \(residentPart)")
                                        .font(.system(size: 11.5))
                                        .foregroundStyle(GrokTheme.secondaryInk(scheme))
                                        .lineLimit(1)
                                }
                                Spacer(minLength: 4)
                                Button {
                                    Task {
                                        if isCurrentSlot {
                                            await unbindBotChromeHome()
                                        } else {
                                            await bindBotToChromeHome(mcpName: srv.name, label: srv.chromeHomeLabel)
                                        }
                                    }
                                } label: {
                                    Text(isCurrentSlot ? "已住此槽" : "住进此槽")
                                        .font(.system(size: 12, weight: .semibold))
                                        .padding(.horizontal, 11)
                                        .padding(.vertical, 6)
                                        .background(isCurrentSlot ? Color.green.opacity(0.16) : GrokTheme.accent)
                                        .foregroundStyle(isCurrentSlot ? Color.green : Color.white)
                                        .clipShape(Capsule())
                                }
                                .buttonStyle(.grokLiquid(cornerRadius: 999))
                                .disabled(actionBusyLabel != nil)
                            }
                            .padding(.horizontal, 11)
                            .padding(.vertical, 9)
                            .background(isCurrentSlot ? Color.green.opacity(0.08) : GrokTheme.appBackground(scheme).opacity(0.6))
                            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                            .overlay(
                                RoundedRectangle(cornerRadius: 12, style: .continuous)
                                    .stroke(isCurrentSlot ? Color.green.opacity(0.45) : GrokTheme.hairline(scheme), lineWidth: isCurrentSlot ? 1.2 : 0.7)
                            )
                        }
                    }
                }
            }

            Divider().opacity(0.45)

            // 轨道一：原生内置多资料浏览器
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text("原生内置浏览器资料（手机可直接点屏）")
                        .font(.system(size: 12.5, weight: .semibold))
                        .foregroundStyle(GrokTheme.secondaryInk(scheme))
                    Spacer()
                    if isNativeBrowserIsolated {
                        Button {
                            withAnimation(.spring(response: 0.28, dampingFraction: 0.78)) {
                                activeTab = .browser
                            }
                        } label: {
                            Label("去看屏", systemImage: "play.fill")
                                .font(.system(size: 11.5, weight: .semibold))
                                .padding(.horizontal, 9)
                                .padding(.vertical, 4.5)
                                .background(GrokTheme.accent.opacity(0.14))
                                .foregroundStyle(GrokTheme.accent)
                                .clipShape(Capsule())
                        }
                        .buttonStyle(.grokLiquid(cornerRadius: 999))
                    }
                }

                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        let isDefaultSelected = isNativeBrowserIsolated && (bot.browserProfile == nil || bot.browserProfile?.isEmpty == true)
                        Button {
                            Task { await bindBotToNativeBrowserProfile(profileId: nil, displayName: "默认独立槽") }
                        } label: {
                            HStack(spacing: 5) {
                                Image(systemName: isDefaultSelected ? "checkmark.circle.fill" : "globe")
                                    .font(.system(size: 12))
                                Text("默认独立槽")
                                    .font(.system(size: 12.5, weight: isDefaultSelected ? .semibold : .medium))
                            }
                            .padding(.horizontal, 11)
                            .padding(.vertical, 7)
                            .background(isDefaultSelected ? GrokTheme.accent : GrokTheme.appBackground(scheme).opacity(0.65))
                            .foregroundStyle(isDefaultSelected ? Color.white : GrokTheme.primaryInk(scheme))
                            .clipShape(Capsule())
                            .overlay(
                                Capsule().stroke(isDefaultSelected ? Color.clear : GrokTheme.hairline(scheme), lineWidth: 0.7)
                            )
                        }
                        .buttonStyle(.grokLiquid(cornerRadius: 999))
                        .disabled(actionBusyLabel != nil)

                        ForEach(nativeProfiles) { profile in
                            let selected = isNativeBrowserIsolated && bot.browserProfile == profile.id
                            Button {
                                Task { await bindBotToNativeBrowserProfile(profileId: profile.id, displayName: profile.name) }
                            } label: {
                                HStack(spacing: 5) {
                                    Image(systemName: selected ? "checkmark.circle.fill" : "person.crop.circle")
                                        .font(.system(size: 12))
                                    Text(profile.name)
                                        .font(.system(size: 12.5, weight: selected ? .semibold : .medium))
                                }
                                .padding(.horizontal, 11)
                                .padding(.vertical, 7)
                                .background(selected ? GrokTheme.accent : GrokTheme.appBackground(scheme).opacity(0.65))
                                .foregroundStyle(selected ? Color.white : GrokTheme.primaryInk(scheme))
                                .clipShape(Capsule())
                                .overlay(
                                    Capsule().stroke(selected ? Color.clear : GrokTheme.hairline(scheme), lineWidth: 0.7)
                                )
                            }
                            .buttonStyle(.grokLiquid(cornerRadius: 999))
                            .disabled(actionBusyLabel != nil)
                        }
                    }
                    .padding(.vertical, 1)
                }

                if nativeProfiles.isEmpty {
                    Text("提示：点「默认独立槽」即可立即切入内置浏览器防抢鼠标；如需多个原生命名资料，可在 Mac 向导新建后刷新。")
                        .font(.system(size: 11.5))
                        .foregroundStyle(GrokTheme.tertiaryInk(scheme))
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        .padding(14)
        .background(GrokTheme.cardSurface(scheme))
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
    }

    private func browserToggleCard(bot: WireBot) -> some View {
        let enabled = bot.browser != false && (store.serverComputerConfig?.features?.browser != false)
        return HStack(spacing: 12) {
            Image(systemName: "globe")
                .font(.system(size: 16, weight: .medium))
                .foregroundStyle(GrokTheme.secondaryInk(scheme))
            VStack(alignment: .leading, spacing: 2) {
                Text("\(bot.name) 的内置浏览器")
                    .font(.system(size: 14, weight: .medium))
                    .foregroundStyle(GrokTheme.primaryInk(scheme))
                Text(enabled ? "允许访问网页、阅读内容与辅助填表" : "已关闭该 Bot 的内置浏览器")
                    .font(.system(size: 12))
                    .foregroundStyle(GrokTheme.secondaryInk(scheme))
            }
            Spacer()
            Toggle(
                "",
                isOn: Binding(
                    get: { bot.browser != false },
                    set: { next in
                        Task { await toggleBrowser(next) }
                    }
                )
            )
            .labelsHidden()
            .disabled(actionBusyLabel != nil)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
        .background(GrokTheme.cardSurface(scheme))
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
    }

    // MARK: - 4. 「全部云机」总览标签页

    private var fleetTabBody: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                if loadingFleet && overviewRows.isEmpty {
                    ProgressView("正在同步云电脑与 Bot 工作位置…")
                        .frame(maxWidth: .infinity)
                        .padding(.top, 56)
                } else {
                    fleetSection(title: "云端桌面（Boat）", icon: "cloud.fill") {
                        let boats = boatsPayload?.instances ?? []
                        if boats.isEmpty {
                            Text(boatsPayload?.configured == true ? "暂无运行或已创建的云端桌面实例。" : "未配置 Boat 云端桌面（在电脑端设置配置后即可在这里统一开关与休眠）。")
                                .font(.system(size: 13))
                                .foregroundStyle(GrokTheme.secondaryInk(scheme))
                        } else {
                            ForEach(boats) { item in
                                HStack(spacing: 10) {
                                    VStack(alignment: .leading, spacing: 3) {
                                        Text(item.ownerName ?? item.name)
                                            .font(.system(size: 14.5, weight: .semibold))
                                            .foregroundStyle(GrokTheme.primaryInk(scheme))
                                        Text("\(item.name) · \(localizedMachineState(item.state))")
                                            .font(.system(size: 12))
                                            .foregroundStyle(GrokTheme.secondaryInk(scheme))
                                    }
                                    Spacer()
                                    let running = ["running", "ready", "started", "active"].contains(item.state.lowercased())
                                    if running {
                                        Button("休眠") {
                                            Task { await sleepBoatFromFleet(boxId: item.boxId) }
                                        }
                                        .font(.system(size: 12.5, weight: .medium))
                                        .padding(.horizontal, 11)
                                        .padding(.vertical, 5.5)
                                        .background(GrokTheme.raisedSurface(scheme))
                                        .foregroundStyle(GrokTheme.primaryInk(scheme))
                                        .clipShape(Capsule())
                                        .buttonStyle(.grokLiquid(cornerRadius: 999))
                                        .disabled(item.inUse == true || actionBusyLabel != nil)
                                    }
                                }
                                .padding(.vertical, 4)
                            }
                        }
                    }

                    if let vpsList = vpsPayload?.instances, !vpsList.isEmpty {
                        fleetSection(title: "自建 VPS 云电脑", icon: "server.rack") {
                            ForEach(vpsList) { item in
                                HStack {
                                    VStack(alignment: .leading, spacing: 3) {
                                        Text(item.ownerName ?? item.name ?? item.containerName)
                                            .font(.system(size: 14.5, weight: .semibold))
                                            .foregroundStyle(GrokTheme.primaryInk(scheme))
                                        Text("\(item.alias ?? "默认服务器") · \(item.running == true ? "运行中" : localizedMachineState(item.state ?? "stopped"))")
                                            .font(.system(size: 12))
                                            .foregroundStyle(GrokTheme.secondaryInk(scheme))
                                    }
                                    Spacer()
                                }
                                .padding(.vertical, 3)
                            }
                        }
                    }

                    if let vmList = localVmInventory?.instances, !vmList.isEmpty {
                        fleetSection(title: "私有桌面（Local VM）", icon: "shippingbox.fill") {
                            ForEach(vmList) { item in
                                HStack {
                                    VStack(alignment: .leading, spacing: 3) {
                                        Text(item.botName ?? item.targetKey ?? "私有桌面")
                                            .font(.system(size: 14.5, weight: .semibold))
                                            .foregroundStyle(GrokTheme.primaryInk(scheme))
                                        Text(item.ready == true ? "就绪" : localizedMachineState(item.container ?? "stopped"))
                                            .font(.system(size: 12))
                                            .foregroundStyle(GrokTheme.secondaryInk(scheme))
                                    }
                                    Spacer()
                                }
                                .padding(.vertical, 3)
                            }
                        }
                    }

                    if !store.chromeHomeServers.isEmpty {
                        fleetSection(title: "真实 Chrome 资料驻留槽（零抢鼠标）", icon: "macwindow.on.rectangle") {
                            ForEach(store.chromeHomeServers) { srv in
                                let residents = store.bots.filter { $0.chromeHomeMcpName == srv.name }.map(\.name)
                                HStack(spacing: 10) {
                                    VStack(alignment: .leading, spacing: 3) {
                                        Text(srv.chromeHomeLabel)
                                            .font(.system(size: 14.5, weight: .semibold))
                                            .foregroundStyle(GrokTheme.primaryInk(scheme))
                                        let portStr = srv.chromeHomePort.map { "127.0.0.1:\($0)" } ?? srv.name
                                        let resStr = residents.isEmpty ? "暂无住户" : "住户：\(residents.joined(separator: "、"))"
                                        Text("\(portStr) · \(resStr)")
                                            .font(.system(size: 12))
                                            .foregroundStyle(GrokTheme.secondaryInk(scheme))
                                    }
                                    Spacer()
                                    Text("零抢鼠标")
                                        .font(.system(size: 11, weight: .semibold))
                                        .foregroundStyle(.green)
                                        .padding(.horizontal, 8)
                                        .padding(.vertical, 3)
                                        .background(Color.green.opacity(0.14))
                                        .clipShape(Capsule())
                                }
                                .padding(.vertical, 3)
                            }
                        }
                    }

                    if store.localMacBotsCount > 1 {
                        HStack(spacing: 8) {
                            Image(systemName: "exclamationmark.triangle.fill")
                                .font(.system(size: 13.5))
                                .foregroundStyle(.orange)
                            Text("当前有 \(store.localMacBotsCount) 个 Bot 同时共用这台 Mac 物理鼠标，点选下方网页型 Bot 可一键住进专属 Chrome 或内置浏览器。")
                                .font(.system(size: 12))
                                .foregroundStyle(GrokTheme.secondaryInk(scheme))
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        .padding(12)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(Color.orange.opacity(0.11))
                        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                    }

                    fleetSection(title: "全部 Bot 工作位置（点选切换管理）", icon: "desktopcomputer") {
                        let rowByBot = Dictionary(
                            overviewRows.filter { $0.threadId == nil }.map { ($0.botId, $0) },
                            uniquingKeysWith: { first, _ in first }
                        )
                        ForEach(store.bots) { b in
                            let row = rowByBot[b.id]
                            let placeLabel = store.computerPlaceShortLabel(for: b)
                            let autoResolved = row?.autoKind.map(localizedKind)
                            let stateLabel = row.map { localizedMachineState($0.state) }

                            Button {
                                selectedBotId = b.id
                                withAnimation(.spring(response: 0.28, dampingFraction: 0.78)) {
                                    activeTab = .screen
                                }
                            } label: {
                                HStack(spacing: 11) {
                                    BotMascotView(
                                        bot: b,
                                        localShapeId: store.localMascotShape(for: b.id),
                                        size: 32,
                                        working: b.isWorking
                                    )
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(b.name)
                                            .font(.system(size: 14.5, weight: .semibold))
                                            .foregroundStyle(GrokTheme.primaryInk(scheme))
                                        Text(
                                            autoResolved != nil && b.computer == nil && !b.isUsingRealChromeHome
                                                ? "自动 → \(autoResolved!)" + (stateLabel.map { " · \($0)" } ?? "")
                                                : placeLabel + (stateLabel.map { " · \($0)" } ?? "")
                                        )
                                        .font(.system(size: 12))
                                        .foregroundStyle(GrokTheme.secondaryInk(scheme))
                                    }
                                    Spacer()
                                    if b.isIsolatedBrowserOnly {
                                        Text("零抢鼠标")
                                            .font(.system(size: 10.5, weight: .semibold))
                                            .foregroundStyle(.green)
                                            .padding(.horizontal, 7)
                                            .padding(.vertical, 2.5)
                                            .background(Color.green.opacity(0.14))
                                            .clipShape(Capsule())
                                    }
                                    if b.id == bot?.id {
                                        Text("当前")
                                            .font(.system(size: 11.5, weight: .semibold))
                                            .foregroundStyle(GrokTheme.accent)
                                            .padding(.horizontal, 8)
                                            .padding(.vertical, 3)
                                            .background(GrokTheme.accent.opacity(0.14))
                                            .clipShape(Capsule())
                                    }
                                    Image(systemName: "chevron.right")
                                        .font(.system(size: 12, weight: .semibold))
                                        .foregroundStyle(GrokTheme.tertiaryInk(scheme))
                                }
                                .padding(.vertical, 4)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.grokLiquid(pressScale: 1.025, maxStretch: 0.12, maxShift: 5, cornerRadius: 12))
                        }
                    }
                }
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 28)
        }
    }

    private func fleetSection<Content: View>(title: String, icon: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 6) {
                Image(systemName: icon)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(GrokTheme.accent)
                Text(title)
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(GrokTheme.primaryInk(scheme))
            }
            VStack(alignment: .leading, spacing: 8) {
                content()
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(14)
            .background(GrokTheme.cardSurface(scheme))
            .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        }
    }

    // MARK: - 弹窗：Mac 桌面投屏伴侣设置

    private var hostScreenConfigSheet: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("如何开启这台 Mac 实时桌面查看")
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundStyle(GrokTheme.primaryInk(scheme))
                        Text("1. 在 Mac 上双击仓库中的 scripts/start-mac-screen-bridge.command；\n2. 首次启动在「系统设置 → 隐私与安全性 → 录屏与系统录音」允许终端；\n3. 将终端里显示的投屏口令粘贴到下方（若和服务器在同一局域网，地址留空会自动探测 :8801）。")
                            .font(.system(size: 12.5))
                            .foregroundStyle(GrokTheme.secondaryInk(scheme))
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .padding(14)
                    .background(GrokTheme.cardSurface(scheme))
                    .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))

                    VStack(alignment: .leading, spacing: 8) {
                        Text("投屏服务地址（可选，留空自动探测同主机 :8801）")
                            .font(.system(size: 12.5, weight: .medium))
                            .foregroundStyle(GrokTheme.secondaryInk(scheme))
                        TextField("例如 http://192.168.x.x:8801 或隧道地址", text: $draftHostScreenUrl)
                            .font(.system(size: 14))
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled(true)
                            .keyboardType(.URL)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 10)
                            .background(GrokTheme.cardSurface(scheme))
                            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                    }

                    VStack(alignment: .leading, spacing: 8) {
                        Text("投屏鉴权口令（Bearer Token）")
                            .font(.system(size: 12.5, weight: .medium))
                            .foregroundStyle(GrokTheme.secondaryInk(scheme))
                        SecureField("粘贴终端显示的投屏口令", text: $draftHostScreenToken)
                            .font(.system(size: 14))
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled(true)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 10)
                            .background(GrokTheme.cardSurface(scheme))
                            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                    }

                    Button {
                        Task {
                            testingHostScreen = true
                            store.saveHostScreenConfig(url: draftHostScreenUrl, token: draftHostScreenToken)
                            await captureHostScreenFrame(silent: false)
                            testingHostScreen = false
                            if hostScreenConnected {
                                showHostBridgeConfig = false
                            }
                        }
                    } label: {
                        HStack(spacing: 8) {
                            if testingHostScreen {
                                ProgressView().tint(.white)
                            }
                            Text(testingHostScreen ? "正在连接 Mac 屏幕…" : "保存并立即连接桌面")
                                .font(.system(size: 14.5, weight: .semibold))
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 12)
                        .background(GrokTheme.accent)
                        .foregroundStyle(.white)
                        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                    }
                    .buttonStyle(.grokLiquid(cornerRadius: 14))
                    .disabled(testingHostScreen)

                    if let err = hostScreenLastError, !err.isEmpty {
                        Text(err)
                            .font(.system(size: 12.5))
                            .foregroundStyle(.red)
                    }
                }
                .padding(16)
            }
            .background(GrokTheme.appBackground(scheme).ignoresSafeArea())
            .navigationTitle("Mac 桌面投屏设置")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("关闭") { showHostBridgeConfig = false }
                }
            }
        }
        .presentationDetents([.medium, .large])
    }

    // MARK: - 弹窗：向内置浏览器输入文字

    private var browserTypeInputSheet: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: 14) {
                Text("向当前聚焦的网页输入框发送文字")
                    .font(.system(size: 13.5))
                    .foregroundStyle(GrokTheme.secondaryInk(scheme))
                TextField("请输入要发送的内容", text: $browserTypeInput)
                    .font(.system(size: 15))
                    .padding(.horizontal, 12)
                    .padding(.vertical, 10)
                    .background(GrokTheme.cardSurface(scheme))
                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                Toggle("输入完成后按回车（Enter）", isOn: $browserTypePressEnter)
                    .font(.system(size: 14))
                Button {
                    let text = browserTypeInput
                    let pressEnter = browserTypePressEnter
                    showBrowserTypePrompt = false
                    Task { await sendBrowserTypedText(text, pressEnter: pressEnter) }
                } label: {
                    Text("发送到浏览器")
                        .font(.system(size: 14.5, weight: .semibold))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 11)
                        .background(GrokTheme.accent)
                        .foregroundStyle(.white)
                        .clipShape(RoundedRectangle(cornerRadius: 13, style: .continuous))
                }
                .buttonStyle(.grokLiquid(cornerRadius: 13))
                .disabled(browserTypeInput.isEmpty && !browserTypePressEnter)
                Spacer()
            }
            .padding(16)
            .background(GrokTheme.appBackground(scheme).ignoresSafeArea())
            .navigationTitle("输入文字")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { showBrowserTypePrompt = false }
                }
            }
        }
        .presentationDetents([.fraction(0.36)])
    }

    // MARK: - 弹窗：新建真实 Chrome 资料驻留槽

    private var createChromeSlotSheet: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: 14) {
                Text("基于本机已初始化的伴侣模板新建一个独立可见 Chrome 资料槽，自动分配空闲 127.0.0.1 调试端口。")
                    .font(.system(size: 12.5))
                    .foregroundStyle(GrokTheme.secondaryInk(scheme))
                    .fixedSize(horizontal: false, vertical: true)

                VStack(alignment: .leading, spacing: 6) {
                    Text("资料槽名称")
                        .font(.system(size: 12.5, weight: .medium))
                        .foregroundStyle(GrokTheme.secondaryInk(scheme))
                    TextField("例如 研发 Chrome / 资料A", text: $draftChromeSlotLabel)
                        .font(.system(size: 14.5))
                        .padding(.horizontal, 12)
                        .padding(.vertical, 10)
                        .background(GrokTheme.cardSurface(scheme))
                        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                }

                VStack(alignment: .leading, spacing: 6) {
                    Text("英文槽位 ID（可选，留空自动生成）")
                        .font(.system(size: 12.5, weight: .medium))
                        .foregroundStyle(GrokTheme.secondaryInk(scheme))
                    TextField("例如 work / research", text: $draftChromeSlotId)
                        .font(.system(size: 14.5))
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled(true)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 10)
                        .background(GrokTheme.cardSurface(scheme))
                        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                }

                if let bot {
                    Toggle("创建后立即让「\(bot.name)」住进此槽并关闭物理鼠标", isOn: $draftChromeSlotAutoBind)
                        .font(.system(size: 13.5))
                }

                Button {
                    let label = draftChromeSlotLabel.trimmingCharacters(in: .whitespacesAndNewlines)
                    let slotRaw = draftChromeSlotId.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? label : draftChromeSlotId
                    let autoBind = draftChromeSlotAutoBind
                    showCreateChromeSlotSheet = false
                    Task { await createAndOptionallyBindChromeSlot(slotRaw: slotRaw, label: label, autoBind: autoBind) }
                } label: {
                    Text("创建资料槽")
                        .font(.system(size: 14.5, weight: .semibold))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 11.5)
                        .background(GrokTheme.accent)
                        .foregroundStyle(.white)
                        .clipShape(RoundedRectangle(cornerRadius: 13, style: .continuous))
                }
                .buttonStyle(.grokLiquid(cornerRadius: 13))
                .disabled(draftChromeSlotLabel.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || actionBusyLabel != nil)

                Spacer()
            }
            .padding(16)
            .background(GrokTheme.appBackground(scheme).ignoresSafeArea())
            .navigationTitle("新建 Chrome 资料槽")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { showCreateChromeSlotSheet = false }
                }
            }
        }
        .presentationDetents([.medium])
    }

    // MARK: - 网络动作与状态同步

    private func reloadBotComputerState(alsoCapture: Bool) async {
        guard let bot else { return }
        loadingStatus = true
        errorMessage = nil
        defer { loadingStatus = false }

        async let compTask = try? store.fetchBotComputerStatus(botId: bot.id, threadId: bot.threadId)
        async let ctrlTask = try? store.fetchBotComputerControl(botId: bot.id, threadId: bot.threadId)
        let (comp, ctrl) = await (compTask, ctrlTask)
        computerStatus = comp
        controlSnapshot = ctrl

        let effective = (bot.computer?.isEmpty == false) ? bot.computer! : (comp?.surface ?? "auto")
        if effective == "vm" {
            localVmStatus = try? await store.fetchBotLocalVmStatus(botId: bot.id, threadId: bot.threadId)
        } else {
            localVmStatus = nil
        }

        if alsoCapture && canCaptureLiveScreen {
            await captureFrame(silent: true)
        } else if alsoCapture && effective == "local" {
            await captureHostScreenFrame(silent: true)
        } else if !canCaptureLiveScreen && effective != "local" {
            previewImage = nil
            previewBadge = nil
        }
    }

    private func captureFrame(silent: Bool) async {
        guard let bot, canCaptureLiveScreen else { return }
        capturingFrame = true
        defer { capturingFrame = false }
        do {
            let img: UIImage?
            if isVmReady {
                img = try await store.captureBotLocalVmScreenshot(botId: bot.id, threadId: bot.threadId)
            } else {
                img = try await store.captureBotComputerScreenshot(botId: bot.id, threadId: bot.threadId)
            }
            if let img {
                previewImage = img
                previewBadge = isVmReady ? "私有桌面实时画面" : "云端桌面实时画面"
                if !silent { errorMessage = nil }
            }
        } catch {
            if !silent {
                errorMessage = "获取实时画面失败：\(error.localizedDescription)"
            }
        }
    }

    private func captureHostScreenFrame(silent: Bool) async {
        guard let bot else { return }
        capturingFrame = true
        defer { capturingFrame = false }
        do {
            if let img = try await store.captureHostScreen() {
                previewImage = img
                previewBadge = "Mac 实时桌面"
                hostScreenConnected = true
                hostScreenLastError = nil
                if !silent {
                    errorMessage = nil
                    infoMessage = "已连接 Mac 实时桌面"
                }
                return
            }
        } catch {
            hostScreenConnected = false
            hostScreenLastError = error.localizedDescription
            if !silent {
                errorMessage = "未能连接 Mac 桌面投屏：\(error.localizedDescription)"
            }
        }

        // 投屏未开启时，优先回退展示该线程最新一条 screen 快照，不让画框空白
        if previewImage == nil, let snap = store.latestScreenMessage(for: bot.threadId) {
            if let inlinePng = snap.png, !inlinePng.isEmpty, let img = store.decodeBase64Image(inlinePng) {
                previewImage = img
                previewBadge = "最近工作快照"
            } else {
                let path = store.screenMessageImagePath(threadId: bot.threadId, messageId: snap.id)
                if let img = await store.loadImage(path: path) {
                    previewImage = img
                    previewBadge = "最近工作快照"
                }
            }
        }
    }

    // MARK: - 内置浏览器 SSE 实时流与触控事件

    private func runBrowserLiveStream(bot: WireBot) async {
        browserConnecting = true
        browserErrorText = nil
        browserWaitingReason = nil
        guard let stream = await store.openBrowserLiveStream(botId: bot.id, threadId: bot.threadId) else {
            browserConnecting = false
            browserErrorText = "尚未连接到服务器"
            return
        }
        do {
            for try await event in stream {
                if Task.isCancelled { break }
                browserConnecting = false
                switch event {
                case .ready(let viewerId):
                    browserViewerId = viewerId
                    browserErrorText = nil
                case .frame(let seq, let data, _, let w, let h):
                    browserDeviceWidth = w
                    browserDeviceHeight = h
                    browserWaitingReason = nil
                    browserErrorText = nil
                    if let img = store.decodeBase64Image(data) {
                        browserImage = img
                    }
                    if let vid = browserViewerId {
                        Task {
                            try? await store.sendBrowserAction(
                                botId: bot.id,
                                threadId: bot.threadId,
                                body: ["type": "ack", "viewerId": vid, "seq": seq]
                            )
                        }
                    }
                case .control(let held, _, let controlling):
                    browserHeld = held
                    browserControlling = controlling
                case .url(let url):
                    if !url.isEmpty {
                        browserUrlText = url
                    }
                case .tabs:
                    break
                case .waiting(let reason):
                    browserWaitingReason = reason
                case .error(let message, _, _):
                    browserErrorText = message
                case .heartbeat:
                    break
                }
            }
        } catch {
            if !Task.isCancelled {
                browserConnecting = false
                browserErrorText = error.localizedDescription
            }
        }
    }

    private func postBrowserSimpleAction(type: String) async {
        var payload: [String: Any] = ["type": type]
        if let vid = browserViewerId {
            payload["viewerId"] = vid
        }
        await postBrowserActionDict(payload)
    }

    private func postBrowserActionDict(_ dict: [String: Any]) async {
        guard let bot else { return }
        var payload = dict
        if payload["viewerId"] == nil, let vid = browserViewerId {
            payload["viewerId"] = vid
        }
        do {
            try await store.sendBrowserAction(botId: bot.id, threadId: bot.threadId, body: payload)
        } catch {
            browserErrorText = error.localizedDescription
            Haptics.warning()
        }
    }

    private func mapTapToBrowserDevice(
        location: CGPoint,
        containerSize: CGSize,
        imageSize: CGSize,
        deviceWidth: Int,
        deviceHeight: Int
    ) -> CGPoint {
        guard containerSize.width > 1, containerSize.height > 1,
              imageSize.width > 1, imageSize.height > 1 else {
            return CGPoint(x: Double(deviceWidth) * 0.5, y: Double(deviceHeight) * 0.5)
        }
        let imgAspect = imageSize.width / imageSize.height
        let boxAspect = containerSize.width / containerSize.height
        let renderedWidth: CGFloat
        let renderedHeight: CGFloat
        if imgAspect > boxAspect {
            renderedWidth = containerSize.width
            renderedHeight = containerSize.width / imgAspect
        } else {
            renderedHeight = containerSize.height
            renderedWidth = containerSize.height * imgAspect
        }
        let offsetX = (containerSize.width - renderedWidth) * 0.5
        let offsetY = (containerSize.height - renderedHeight) * 0.5
        let normX = min(max((location.x - offsetX) / max(renderedWidth, 1), 0), 1)
        let normY = min(max((location.y - offsetY) / max(renderedHeight, 1), 0), 1)
        return CGPoint(
            x: (normX * CGFloat(deviceWidth)).rounded(),
            y: (normY * CGFloat(deviceHeight)).rounded()
        )
    }

    private func sendBrowserClick(x: CGFloat, y: CGFloat) async {
        let ix = Int(x)
        let iy = Int(y)
        await postBrowserActionDict([
            "type": "input_mouse",
            "event": "mousePressed",
            "x": ix,
            "y": iy,
            "button": "left",
            "clickCount": 1,
        ])
        await postBrowserActionDict([
            "type": "input_mouse",
            "event": "mouseReleased",
            "x": ix,
            "y": iy,
            "button": "left",
            "clickCount": 1,
        ])
    }

    private func sendBrowserWheel(deltaY: Int) async {
        await postBrowserActionDict([
            "type": "input_mouse",
            "event": "mouseWheel",
            "x": browserDeviceWidth / 2,
            "y": browserDeviceHeight / 2,
            "deltaX": 0,
            "deltaY": deltaY,
        ])
    }

    private func sendBrowserTypedText(_ text: String, pressEnter: Bool) async {
        if !text.isEmpty {
            await postBrowserActionDict([
                "type": "input_keyboard",
                "event": "char",
                "text": text,
            ])
        }
        if pressEnter {
            await postBrowserActionDict([
                "type": "input_keyboard",
                "event": "keyDown",
                "key": "Enter",
                "code": "Enter",
            ])
            await postBrowserActionDict([
                "type": "input_keyboard",
                "event": "keyUp",
                "key": "Enter",
                "code": "Enter",
            ])
        }
    }

    // MARK: - 工作位置与云机控制

    private func applyPlaceSelection(mode: String?, acknowledgeLocalAuto: Bool) async {
        guard let bot else { return }
        actionBusyLabel = "正在切换工作位置…"
        errorMessage = nil
        infoMessage = nil
        defer { actionBusyLabel = nil }
        do {
            try await store.updateBotComputer(
                botId: bot.id,
                computer: mode,
                clearComputer: mode == nil,
                browser: mode == "browser" ? true : nil,
                acknowledgeLocalAuto: acknowledgeLocalAuto ? true : nil
            )
            previewImage = nil
            previewBadge = nil
            await reloadBotComputerState(alsoCapture: true)
        } catch {
            errorMessage = error.localizedDescription
            Haptics.warning()
        }
    }

    private func switchCloudBackend(_ backend: String) async {
        guard let bot else { return }
        actionBusyLabel = "正在切换云电脑后端…"
        errorMessage = nil
        defer { actionBusyLabel = nil }
        do {
            try await store.updateBotComputer(botId: bot.id, cloudBackend: backend)
            previewImage = nil
            previewBadge = nil
            await reloadBotComputerState(alsoCapture: true)
        } catch {
            errorMessage = error.localizedDescription
            Haptics.warning()
        }
    }

    private func toggleBrowser(_ enabled: Bool) async {
        guard let bot else { return }
        actionBusyLabel = "正在更新浏览器设置…"
        errorMessage = nil
        defer { actionBusyLabel = nil }
        do {
            try await store.updateBotComputer(botId: bot.id, browser: enabled)
        } catch {
            errorMessage = error.localizedDescription
            Haptics.warning()
        }
    }

    private func bindBotToChromeHome(mcpName: String, label: String) async {
        guard let bot else { return }
        actionBusyLabel = "正在让 \(bot.name) 住进专属 Chrome…"
        errorMessage = nil
        infoMessage = nil
        defer { actionBusyLabel = nil }
        do {
            try await store.assignBotToChromeHome(botId: bot.id, mcpServerName: mcpName, disablePhysicalMouse: true)
            previewImage = nil
            previewBadge = nil
            infoMessage = "已将 \(bot.name) 住进「\(label)」，物理鼠标已自动关闭（零抢鼠标）"
            await reloadBotComputerState(alsoCapture: false)
        } catch {
            errorMessage = error.localizedDescription
            Haptics.warning()
        }
    }

    private func unbindBotChromeHome() async {
        guard let bot else { return }
        actionBusyLabel = "正在解除 Chrome 驻留…"
        errorMessage = nil
        infoMessage = nil
        defer { actionBusyLabel = nil }
        do {
            try await store.releaseBotFromChromeHome(botId: bot.id, restoreComputer: nil)
            infoMessage = "已解除 \(bot.name) 的 Chrome 资料驻留，工作位置已切回「自动」"
            await reloadBotComputerState(alsoCapture: false)
        } catch {
            errorMessage = error.localizedDescription
            Haptics.warning()
        }
    }

    private func bindBotToNativeBrowserProfile(profileId: String?, displayName: String) async {
        guard let bot else { return }
        actionBusyLabel = "正在切换内置浏览器资料…"
        errorMessage = nil
        infoMessage = nil
        defer { actionBusyLabel = nil }
        do {
            try await store.assignBotToNativeBrowserProfile(botId: bot.id, profileId: profileId)
            previewImage = nil
            previewBadge = nil
            infoMessage = "已为 \(bot.name) 启用原生浏览器「\(displayName)」（零抢鼠标）"
            await reloadBotComputerState(alsoCapture: false)
        } catch {
            errorMessage = error.localizedDescription
            Haptics.warning()
        }
    }

    private func createAndOptionallyBindChromeSlot(slotRaw: String, label: String, autoBind: Bool) async {
        actionBusyLabel = "正在创建 Chrome 资料槽…"
        errorMessage = nil
        infoMessage = nil
        defer { actionBusyLabel = nil }
        do {
            let created = try await store.createChromeHomeSlotFromMobile(slotRaw: slotRaw, label: label)
            if autoBind, let bot {
                try await store.assignBotToChromeHome(botId: bot.id, mcpServerName: created.name, disablePhysicalMouse: true)
                infoMessage = "已新建「\(created.chromeHomeLabel)」并让 \(bot.name) 住进此槽（零抢鼠标）"
                await reloadBotComputerState(alsoCapture: false)
            } else {
                infoMessage = "已新建 Chrome 资料槽「\(created.chromeHomeLabel)」"
            }
        } catch {
            errorMessage = error.localizedDescription
            Haptics.warning()
        }
    }

    private func runCloudProvision() async {
        guard let bot else { return }
        actionBusyLabel = "正在启动 / 唤醒云端桌面…"
        errorMessage = nil
        infoMessage = nil
        defer { actionBusyLabel = nil }
        do {
            let status = try await store.runBotComputerAction(botId: bot.id, action: "provision")
            computerStatus = status
            infoMessage = "云端桌面已就绪"
            await reloadBotComputerState(alsoCapture: true)
        } catch {
            errorMessage = error.localizedDescription
            Haptics.warning()
        }
    }

    private func runCloudSleep() async {
        guard let bot else { return }
        actionBusyLabel = "正在让云端桌面休眠…"
        errorMessage = nil
        infoMessage = nil
        defer { actionBusyLabel = nil }
        do {
            let status = try await store.runBotComputerAction(botId: bot.id, action: "sleep")
            computerStatus = status
            previewImage = nil
            previewBadge = nil
            infoMessage = "云端桌面已进入休眠"
            await reloadBotComputerState(alsoCapture: false)
        } catch {
            errorMessage = error.localizedDescription
            Haptics.warning()
        }
    }

    private func runLocalVmLifecycle(action: String, sharedMode: Bool) async {
        guard let bot else { return }
        actionBusyLabel = action == "stop" ? "正在停止私有桌面…" : "正在启动私有桌面…"
        errorMessage = nil
        infoMessage = nil
        defer { actionBusyLabel = nil }
        do {
            let status = try await store.runBotLocalVmAction(botId: bot.id, action: action, sharedMode: sharedMode)
            localVmStatus = status
            if action == "stop" {
                previewImage = nil
                previewBadge = nil
            }
            await reloadBotComputerState(alsoCapture: action != "stop")
        } catch {
            errorMessage = error.localizedDescription
            Haptics.warning()
        }
    }

    private func toggleTakeControl(take: Bool) async {
        guard let bot else { return }
        actionBusyLabel = take ? "正在接管控制权…" : "正在交还控制权…"
        errorMessage = nil
        defer { actionBusyLabel = nil }
        do {
            let snap = try await store.setBotComputerControl(
                botId: bot.id,
                threadId: bot.threadId,
                action: take ? "take" : "release",
                controlLeaseId: controlLeaseId
            )
            controlSnapshot = snap
            Haptics.success()
        } catch {
            errorMessage = error.localizedDescription
            Haptics.warning()
        }
    }

    private func openRemoteDesktop() async {
        guard let bot else { return }
        actionBusyLabel = "正在打开远程桌面…"
        errorMessage = nil
        defer { actionBusyLabel = nil }
        do {
            if !isControlHeld {
                let snap = try await store.setBotComputerControl(
                    botId: bot.id,
                    threadId: bot.threadId,
                    action: "take",
                    controlLeaseId: controlLeaseId
                )
                controlSnapshot = snap
            }
            let url: URL?
            if isVmReady {
                url = try await store.joinBotLocalVmURL(
                    botId: bot.id,
                    threadId: bot.threadId,
                    controlLeaseId: controlLeaseId
                )
            } else {
                url = try await store.joinBotComputerURL(botId: bot.id, threadId: bot.threadId)
            }
            if let url {
                openURL(url)
            } else {
                errorMessage = "服务端未返回远程桌面地址"
            }
        } catch {
            errorMessage = error.localizedDescription
            Haptics.warning()
        }
    }

    private func reloadFleetInventory() async {
        loadingFleet = true
        defer { loadingFleet = false }
        async let rowsTask = try? store.fetchBotComputersOverview()
        async let boatsTask = try? store.fetchManagedBoats()
        async let vpsTask = try? store.fetchManagedVps()
        async let vmTask = try? store.fetchLocalVmInventory()
        let (r, b, v, l) = await (rowsTask, boatsTask, vpsTask, vmTask)
        overviewRows = r?.rows ?? []
        boatsPayload = b
        vpsPayload = v
        localVmInventory = l
    }

    private func sleepBoatFromFleet(boxId: String) async {
        actionBusyLabel = "正在休眠云端桌面…"
        defer { actionBusyLabel = nil }
        do {
            try await store.sleepManagedBoat(boxId: boxId)
            await reloadFleetInventory()
        } catch {
            errorMessage = error.localizedDescription
            Haptics.warning()
        }
    }

    private func localizedKind(_ kind: String) -> String {
        switch kind {
        case "local": return "这台 Mac"
        case "cloud": return "云端桌面"
        case "vps": return "自建 VPS"
        case "vm": return "私有桌面"
        case "browser": return "浏览器"
        case "off": return "关闭"
        default: return "自动"
        }
    }

    private func localizedMachineState(_ state: String) -> String {
        switch state.lowercased() {
        case "ready", "running", "active", "started": return "就绪"
        case "starting", "booting", "creating": return "启动中"
        case "asleep", "archived", "stopped", "sleeping", "paused": return "休眠中"
        case "none", "missing": return "未创建"
        case "unreachable", "error", "failed": return "不可达"
        default: return "未知"
        }
    }
}

/// 本地实时截屏 / 快照全屏双指缩放查看器。
struct LocalImageFullscreenViewer: View {
    @Environment(\.dismiss) private var dismiss
    let image: UIImage
    let title: String

    @State private var scale: CGFloat = 1.0

    var body: some View {
        NavigationStack {
            ZStack {
                Color.black.ignoresSafeArea()
                Image(uiImage: image)
                    .resizable()
                    .aspectRatio(contentMode: .fit)
                    .scaleEffect(scale)
                    .gesture(
                        MagnifyGesture()
                            .onChanged { value in
                                scale = max(1, min(value.magnification, 4))
                            }
                            .onEnded { _ in
                                withAnimation(.spring(duration: 0.25)) {
                                    if scale < 1.05 { scale = 1 }
                                }
                            }
                    )
            }
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("关闭") { dismiss() }
                        .foregroundStyle(.white)
                }
            }
        }
    }
}
