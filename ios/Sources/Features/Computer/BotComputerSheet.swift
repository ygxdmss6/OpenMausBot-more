import SwiftUI
import UIKit
import OpenMausBotCore

enum ComputerSheetTab: String, CaseIterable, Identifiable {
    case screen
    case fleet

    var id: String { rawValue }
    var title: String {
        switch self {
        case .screen: return "屏幕"
        case .fleet: return "全部云机"
        }
    }
}

/// 1:1 复刻电脑版「Bot 屏幕与工作位置管理窗口」+「全部云机总览」：
/// - 实时查看云端桌面 / VPS / 私有桌面画面（支持定时刷新与全屏双指缩放）；
/// - 3×2 六宫格一键切换工作位置（自动 / 云端桌面 / 私有桌面 / 这台 Mac / 浏览器 / 关闭）及 Boat/VPS 后端；
/// - 一键启动/唤醒/休眠云电脑、接管控制/交还控制、打开远程桌面；
/// - 全部云机总览页支持统一查看所有 Bot 所在电脑及云端桌面实例并一键休眠省费。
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
    @State private var capturingFrame = false
    @State private var actionBusyLabel: String?
    @State private var errorMessage: String?
    @State private var infoMessage: String?
    @State private var showFullscreenPreview = false
    @State private var pendingLocalAutoConfirm = false
    @State private var controlLeaseId = UUID().uuidString

    // 全部云机总览状态
    @State private var loadingFleet = false
    @State private var overviewRows: [BotComputerRow] = []
    @State private var boatsPayload: ManagedBoatsPayload?
    @State private var vpsPayload: ManagedVpsPayload?
    @State private var localVmInventory: LocalVmInventoryPayload?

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

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                // 电脑版同款居中圆角分段胶囊切换（屏幕 / 全部云机）
                topSegmentHeader

                if activeTab == .screen {
                    screenTabBody
                } else {
                    fleetTabBody
                }
            }
            .background(GrokTheme.appBackground(scheme).ignoresSafeArea())
            .toolbar(.hidden, for: .navigationBar)
            .task(id: "\(selectedBotId):\(activeTab.rawValue)") {
                if selectedBotId.isEmpty, let first = store.heroBot ?? store.bots.first {
                    selectedBotId = first.id
                }
                await store.loadServerComputerConfig()
                if activeTab == .screen {
                    await reloadBotComputerState(alsoCapture: true)
                } else {
                    await reloadFleetInventory()
                }
            }
            .task(id: "poll:\(selectedBotId):\(resolvedSurface):\(canCaptureLiveScreen):\(activeTab.rawValue)") {
                guard activeTab == .screen && canCaptureLiveScreen else { return }
                while !Task.isCancelled {
                    let intervalSec: UInt64 = (bot?.isWorking == true) ? 4 : 18
                    try? await Task.sleep(nanoseconds: intervalSec * 1_000_000_000)
                    if Task.isCancelled { break }
                    await captureFrame(silent: true)
                }
            }
            .alert("切换到「这台 Mac」确认", isPresented: $pendingLocalAutoConfirm) {
                Button("取消", role: .cancel) {}
                Button("确认切换") {
                    Task { await applyPlaceSelection(mode: "local", acknowledgeLocalAuto: true) }
                }
            } message: {
                Text("当前 Bot 处于自动审批模式，切换到「这台 Mac」后它可以直接访问你电脑上的文件与应用。确认切换吗？")
            }
            .fullScreenCover(isPresented: $showFullscreenPreview) {
                if let img = previewImage {
                    LocalImageFullscreenViewer(image: img, title: "\(bot?.name ?? "Bot") 的屏幕")
                }
            }
        }
    }

    // MARK: - 顶部居中圆角分段栏（对齐电脑版截图）

    private var topSegmentHeader: some View {
        HStack {
            Button {
                Task {
                    if activeTab == .screen {
                        await reloadBotComputerState(alsoCapture: true)
                    } else {
                        await reloadFleetInventory()
                    }
                }
            } label: {
                Image(systemName: "arrow.clockwise")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(GrokTheme.secondaryInk(scheme))
                    .frame(width: 34, height: 34)
                    .background(GrokTheme.cardSurface(scheme))
                    .clipShape(Circle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("刷新")

            Spacer()

            HStack(spacing: 4) {
                ForEach(ComputerSheetTab.allCases) { tab in
                    let active = activeTab == tab
                    Button {
                        Haptics.light()
                        withAnimation(.easeInOut(duration: 0.16)) {
                            activeTab = tab
                        }
                    } label: {
                        HStack(spacing: 5) {
                            Text(tab.title)
                                .font(.system(size: 13.5, weight: active ? .semibold : .medium))
                            if tab == .screen && (bot?.isWorking == true || isControlHeld || isCloudReady || isVmReady) {
                                Circle()
                                    .fill(Color.green)
                                    .frame(width: 6, height: 6)
                            }
                        }
                        .foregroundStyle(active ? GrokTheme.primaryInk(scheme) : GrokTheme.secondaryInk(scheme))
                        .padding(.horizontal, 14)
                        .padding(.vertical, 6)
                        .background(active ? GrokTheme.appBackground(scheme) : Color.clear)
                        .clipShape(Capsule())
                        .shadow(color: active ? Color.black.opacity(scheme == .dark ? 0.25 : 0.06) : .clear, radius: 4, y: 1)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(3)
            .background(GrokTheme.cardSurface(scheme))
            .clipShape(Capsule())

            Spacer()

            Button {
                dismiss()
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(GrokTheme.secondaryInk(scheme))
                    .frame(width: 34, height: 34)
                    .background(GrokTheme.cardSurface(scheme))
                    .clipShape(Circle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("关闭")
        }
        .padding(.horizontal, 16)
        .padding(.top, 12)
        .padding(.bottom, 10)
    }

    // MARK: - 「屏幕」标签页（1:1 复刻截图结构）

    private var screenTabBody: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                if let bot {
                    // 1. 「{Bot名} 的屏幕」实时预览区
                    screenPreviewSection(bot: bot)

                    // 报错 / 提示条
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
                            .buttonStyle(.plain)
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

                    // 已接管控制横幅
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
                                .padding(.vertical, 9)
                                .background(GrokTheme.accent)
                                .foregroundStyle(.white)
                                .clipShape(RoundedRectangle(cornerRadius: 11, style: .continuous))
                            }
                            .buttonStyle(.plain)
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

                    // 快捷操作栏（刷新画面 / 接管控制 / 打开远程桌面 / 休眠或停止）
                    if canCaptureLiveScreen {
                        computerQuickActionsRow(bot: bot)
                    }

                    // 2. 「{Bot名} 的工作位置」3×2 六宫格（1:1 复刻截图！）
                    whereBotWorksCard(bot: bot)

                    // 3. 「内置浏览器开关」卡片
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

    // MARK: - 1. 实时屏幕预览画框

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

                if let img = previewImage, canCaptureLiveScreen {
                    Button {
                        showFullscreenPreview = true
                    } label: {
                        ZStack(alignment: .topTrailing) {
                            Image(uiImage: img)
                                .resizable()
                                .aspectRatio(contentMode: .fit)
                                .frame(maxWidth: .infinity, maxHeight: .infinity)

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
                            .padding(10)
                        }
                    }
                    .buttonStyle(.plain)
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
        VStack(spacing: 10) {
            if loadingStatus || actionBusyLabel != nil || (canCaptureLiveScreen && capturingFrame) {
                ProgressView()
                Text(actionBusyLabel ?? (canCaptureLiveScreen ? "正在获取实时画面…" : "正在检查电脑状态…"))
                    .font(.system(size: 13))
                    .foregroundStyle(GrokTheme.secondaryInk(scheme))
            } else if resolvedSurface == "local" {
                Image(systemName: "desktopcomputer")
                    .font(.system(size: 26))
                    .foregroundStyle(GrokTheme.accent)
                Text("当前正在使用你这台 Mac")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(GrokTheme.primaryInk(scheme))
                Text("\(bot.name) 可直接使用你 Mac 上的窗口、应用与文件。本机实时屏幕预览仅在电脑端采集显示。")
                    .font(.system(size: 12))
                    .foregroundStyle(GrokTheme.secondaryInk(scheme))
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 18)
            } else if resolvedSurface == "cloud" {
                cloudPlaceholderView(bot: bot)
            } else if resolvedSurface == "vm" {
                vmPlaceholderView(bot: bot)
            } else if resolvedSurface == "browser" {
                Image(systemName: "globe")
                    .font(.system(size: 26))
                    .foregroundStyle(GrokTheme.accent)
                Text("当前仅使用内置浏览器")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(GrokTheme.primaryInk(scheme))
                Text("\(bot.name) 会通过内置浏览器访问网页与填写表单，不占用完整桌面。")
                    .font(.system(size: 12))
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
                    .font(.system(size: 26))
                    .foregroundStyle(GrokTheme.secondaryInk(scheme))
                Text("自动分配工作位置")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(GrokTheme.primaryInk(scheme))
                Text("发消息后服务端会按任务需要自动选择内置浏览器、这台 Mac 或云端桌面。")
                    .font(.system(size: 12))
                    .foregroundStyle(GrokTheme.secondaryInk(scheme))
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 18)
            }
        }
        .padding(16)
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
                .buttonStyle(.plain)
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
            .buttonStyle(.plain)
            .disabled(actionBusyLabel != nil || bot.isWorking)
        }
    }

    // MARK: - 快捷操作栏

    private func computerQuickActionsRow(bot: WireBot) -> some View {
        HStack(spacing: 8) {
            Button {
                Haptics.light()
                Task { await captureFrame(silent: false) }
            } label: {
                Label("刷新", systemImage: "arrow.clockwise")
                    .font(.system(size: 13, weight: .medium))
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 9)
                    .background(GrokTheme.cardSurface(scheme))
                    .foregroundStyle(GrokTheme.primaryInk(scheme))
                    .clipShape(RoundedRectangle(cornerRadius: 11, style: .continuous))
            }
            .buttonStyle(.plain)
            .disabled(capturingFrame || actionBusyLabel != nil)

            if !isControlHeld {
                Button {
                    Haptics.medium()
                    Task { await toggleTakeControl(take: true) }
                } label: {
                    Label("接管控制", systemImage: "hand.raised.fill")
                        .font(.system(size: 13, weight: .semibold))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 9)
                        .background(GrokTheme.accent)
                        .foregroundStyle(.white)
                        .clipShape(RoundedRectangle(cornerRadius: 11, style: .continuous))
                }
                .buttonStyle(.plain)
                .disabled(actionBusyLabel != nil)
            }

            if isCloudReady {
                Button {
                    Haptics.light()
                    Task { await openRemoteDesktop() }
                } label: {
                    Label("远程桌面", systemImage: "arrow.up.right.square")
                        .font(.system(size: 13, weight: .medium))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 9)
                        .background(GrokTheme.cardSurface(scheme))
                        .foregroundStyle(GrokTheme.primaryInk(scheme))
                        .clipShape(RoundedRectangle(cornerRadius: 11, style: .continuous))
                }
                .buttonStyle(.plain)
                .disabled(actionBusyLabel != nil)

                if computerStatus?.teamComputer == nil {
                    Button {
                        Haptics.medium()
                        Task { await runCloudSleep() }
                    } label: {
                        Label("休眠", systemImage: "moon.fill")
                            .font(.system(size: 13, weight: .medium))
                            .padding(.horizontal, 12)
                            .padding(.vertical, 9)
                            .background(GrokTheme.cardSurface(scheme))
                            .foregroundStyle(GrokTheme.secondaryInk(scheme))
                            .clipShape(RoundedRectangle(cornerRadius: 11, style: .continuous))
                    }
                    .buttonStyle(.plain)
                    .disabled(actionBusyLabel != nil || bot.isWorking)
                }
            } else if isVmReady && localVmStatus?.mode == "per-bot" {
                Button {
                    Haptics.medium()
                    Task { await runLocalVmLifecycle(action: "stop", sharedMode: false) }
                } label: {
                    Label("停止", systemImage: "stop.fill")
                        .font(.system(size: 13, weight: .medium))
                        .padding(.horizontal, 12)
                        .padding(.vertical, 9)
                        .background(GrokTheme.cardSurface(scheme))
                        .foregroundStyle(GrokTheme.secondaryInk(scheme))
                        .clipShape(RoundedRectangle(cornerRadius: 11, style: .continuous))
                }
                .buttonStyle(.plain)
                .disabled(actionBusyLabel != nil || bot.isWorking)
            }
        }
    }

    // MARK: - 2. 「{Bot名} 的工作位置」3×2 六宫格卡片（1:1 对齐电脑版截图）

    private struct PlaceChoice: Identifiable {
        let id: String
        let mode: String? // nil 表示自动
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
                        Haptics.light()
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
                    .buttonStyle(.plain)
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
            return "\(bot.name) 可以在这里使用你的文件和应用程序。"
        case "browser":
            return "\(bot.name) 只使用自带的专属浏览器读取网页和填写表单。"
        case "off":
            return "已关闭电脑和浏览器工具，\(bot.name) 仅进行纯对话与已授权接口操作。"
        default:
            return "\(bot.name) 可以在这里使用你的文件和应用程序。"
        }
    }

    private var surfaceBadgeText: String {
        switch resolvedSurface {
        case "local": return "这台电脑"
        case "cloud": return currentCloudBackend == "vps" ? "自建 VPS" : "云端桌面"
        case "vm": return "私有桌面"
        case "browser": return "内置浏览器"
        case "off": return "已关闭"
        default: return "自动"
        }
    }

    // MARK: - 3. 内置浏览器开关卡片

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

    // MARK: - 「全部云机」总览标签页

    private var fleetTabBody: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                if loadingFleet && overviewRows.isEmpty {
                    ProgressView("正在同步云电脑与 Bot 工作位置…")
                        .frame(maxWidth: .infinity)
                        .padding(.top, 56)
                } else {
                    // 1. Boat 云端桌面实例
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
                                        .padding(.vertical, 5)
                                        .background(GrokTheme.raisedSurface(scheme))
                                        .foregroundStyle(GrokTheme.primaryInk(scheme))
                                        .clipShape(Capsule())
                                        .buttonStyle(.plain)
                                        .disabled(item.inUse == true || actionBusyLabel != nil)
                                    }
                                }
                                .padding(.vertical, 4)
                            }
                        }
                    }

                    // 2. 自建 VPS & 私有桌面实例（有数据时展示）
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

                    // 3. 全部 Bot 当前工作位置一览（轻点任意 Bot 立即切过去管理）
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
                                Haptics.light()
                                selectedBotId = b.id
                                withAnimation(.easeInOut(duration: 0.16)) {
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
                                            autoResolved != nil && b.computer == nil
                                                ? "自动 → \(autoResolved!)" + (stateLabel.map { " · \($0)" } ?? "")
                                                : placeLabel + (stateLabel.map { " · \($0)" } ?? "")
                                        )
                                        .font(.system(size: 12))
                                        .foregroundStyle(GrokTheme.secondaryInk(scheme))
                                    }
                                    Spacer()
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
                            .buttonStyle(.plain)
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
        } else if !canCaptureLiveScreen {
            previewImage = nil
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
                if !silent { errorMessage = nil }
            }
        } catch {
            if !silent {
                errorMessage = "获取实时画面失败：\(error.localizedDescription)"
            }
        }
    }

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
            if action == "stop" { previewImage = nil }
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
            if let url = try await store.joinBotComputerURL(botId: bot.id, threadId: bot.threadId) {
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

/// 本地实时截屏全屏双指缩放查看器。
private struct LocalImageFullscreenViewer: View {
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
