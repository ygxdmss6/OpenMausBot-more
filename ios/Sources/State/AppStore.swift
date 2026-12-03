import AVFoundation
import Foundation
import Observation
import SwiftUI
import UIKit
import OpenMausBotCore

enum ConnectionState: Equatable {
    case disconnected
    case connecting
    case connected
    case reconnecting(String?)
}

enum ChatTarget: Hashable, Identifiable {
    case bot(String)
    case group(String)

    var id: String {
        switch self {
        case .bot(let id): return "bot:\(id)"
        case .group(let id): return "group:\(id)"
        }
    }
}

/// 当 Bot 正在发言时用户追加的补充消息（已上传至服务端排队，支持自动插话、打断立刻发或撤回编辑）。
struct PendingQueuedMessage: Identifiable, Equatable {
    var id: String { queueId }
    let queueId: String
    let threadId: String
    let text: String
    let sendId: String?
    var steering: Bool = false
    var hint: String? = nil
}

/// 发送失败暂存项：绝不静默丢弃用户消息，保留原文与原 `sendId` 支持一键幂等重发或回填编辑。
struct FailedSendItem: Identifiable, Equatable {
    var id: String { sendId }
    let sendId: String
    let target: ChatTarget
    let threadId: String
    let text: String
    let attachments: [ParsedInlineAttachment]
    let replyToId: String?
    let mentions: [String]?
    let errorMessage: String
    let createdAt: Double
}

@Observable
@MainActor
final class AppStore {
    // MARK: - 持久化偏好与服务器档案

    private let keychain = KeychainStore()
    private let profilesKey = "omb.ios.profiles.v1"
    private let activeProfileKey = "omb.ios.activeProfileId.v1"
    private let appearanceKey = "omb.ios.appearance.v1"
    private let heroBotKey = "omb.ios.heroBotId.v1"
    private let localShapesKey = "omb.ios.localMascotShapes.v1"
    private let hostScreenUrlKey = "omb.ios.hostScreenUrl.v1"
    private let hostScreenTokenKeychainId = "omb.ios.hostScreenToken.v1"

    struct LiveScreenFrame {
        let image: UIImage
        let surface: String?
        let at: Date
    }

    var hostScreenUrl: String = ""
    var hostScreenToken: String = ""
    var liveScreenFramesByBot: [String: LiveScreenFrame] = [:]
    private var liveScreensEnabled: Bool = false

    var profiles: [ServerProfile] = []
    var activeProfileId: String?
    var appearance: AppAppearance = .system {
        didSet { UserDefaults.standard.set(appearance.rawValue, forKey: appearanceKey) }
    }
    var preferredHeroBotId: String? {
        didSet { UserDefaults.standard.set(preferredHeroBotId, forKey: heroBotKey) }
    }
    var localMascotShapes: [String: String] = [:]

    // MARK: - 关联应用与连接器状态

    var connectorCatalog: [ToolkitCard] = []
    var connectorStates: [String: ConnectorServiceState] = [:]
    var connectorSuggestions: [ToolkitCard] = []
    var mcpServers: [MCPServerSummary] = []
    var connectorsConfigured: Bool = true
    var loadingConnectors: Bool = false

    var connectedAppsCount: Int {
        let connectorCount = connectorStates.values.filter(\.connected).count
        let mcpCount = mcpServers.filter { $0.connected == true || $0.status?.lowercased() == "connected" }.count
        return connectorCount + mcpCount
    }

    var heroBot: WireBot? {
        if let preferredHeroBotId, let match = bots.first(where: { $0.id == preferredHeroBotId }) {
            return match
        }
        if let pinned = bots.first(where: { $0.pinned == true }) {
            return pinned
        }
        return bots.first
    }

    // MARK: - 核心业务状态

    var connectionState: ConnectionState = .disconnected
    var bots: [WireBot] = []
    var groups: [WireGroup] = []
    var sections: [String] = []
    var instances: [WireInstance] = []
    var loadingInstances: Bool = false
    var activeEndpointURL: String?
    var activeEndpointRTTMs: Int?
    var pendingThinkingThreads: Set<String> = []
    var pendingQueuedByThread: [String: [PendingQueuedMessage]] = [:]
    var failedSendsByThread: [String: [FailedSendItem]] = [:]
    var serverComputerConfig: ServerComputerConfig?
    var messagesByThread: [String: [WireMessage]] = [:]
    var hasMoreByThread: [String: Bool] = [:]
    var loadingOlderThreads: Set<String> = []
    var liveRevision: Int = 0
    /// 按会话 threadId 精准隔离的流式修订号，避免后台其他群发言拖累当前聊天页高频重绘。
    var liveRevisionByThread: [String: Int] = [:]

    func threadRevision(for threadId: String) -> Int {
        liveRevisionByThread[threadId] ?? 0
    }

    private func bumpThreadRevision(_ threadId: String) {
        guard !threadId.isEmpty else { return }
        liveRevisionByThread[threadId, default: 0] += 1
    }

    var availableInstances: [WireInstance] {
        let ready = instances.filter(\.isAvailable)
        return ready.isEmpty ? instances : ready
    }

    /// 统计除当前对话外其他所有未读对话数量（用于聊天页左上角返回胶囊黑圆数字角标）。
    func otherUnreadCount(excluding target: ChatTarget) -> Int {
        var total = 0
        for group in groups where group.dm != true && group.unread {
            if case .group(let currentId) = target, currentId == group.id { continue }
            total += 1
        }
        for bot in bots where bot.unread {
            if case .bot(let currentId) = target, currentId == bot.id { continue }
            total += 1
        }
        return total
    }

    // 配对深度链接暂存
    var pendingInvite: PairingInvite?
    var bannerError: String?

    // 音频播放状态
    var speakingMessageId: String?

    private var apiClient: APIClient?
    private let liveEngine = ConcurrentLiveReplyEngine()
    private var sseTask: Task<Void, Never>?
    private var liveFlushTask: Task<Void, Never>?
    private var pendingLiveFlushThreads: Set<String> = []
    private var sseCursor: String?
    private var imageCache = NSCache<NSString, UIImage>()
    private var inlineBase64ImageCache = NSCache<NSString, UIImage>()
    private var inFlightImages: [String: Task<UIImage?, Never>] = [:]
    private var audioPlayer: AVAudioPlayer?

    var activeProfile: ServerProfile? {
        profiles.first(where: { $0.id == activeProfileId }) ?? profiles.first
    }

    var isPaired: Bool {
        guard let profile = activeProfile else { return false }
        return keychain.loadToken(for: profile.id) != nil
    }

    init() {
        imageCache.countLimit = 160
        inlineBase64ImageCache.countLimit = 48
        loadPersistedProfiles()
        if let savedAppearance = UserDefaults.standard.string(forKey: appearanceKey),
           let parsed = AppAppearance(rawValue: savedAppearance) {
            appearance = parsed
        }
        preferredHeroBotId = UserDefaults.standard.string(forKey: heroBotKey)
        if let savedShapes = UserDefaults.standard.dictionary(forKey: localShapesKey) as? [String: String] {
            localMascotShapes = savedShapes
        }
        hostScreenUrl = UserDefaults.standard.string(forKey: hostScreenUrlKey) ?? ""
        hostScreenToken = keychain.loadToken(for: hostScreenTokenKeychainId) ?? ""
    }

    func saveHostScreenConfig(url: String, token: String) {
        let cleanUrl = url.trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanToken = token.trimmingCharacters(in: .whitespacesAndNewlines)
        hostScreenUrl = cleanUrl
        hostScreenToken = cleanToken
        UserDefaults.standard.set(cleanUrl, forKey: hostScreenUrlKey)
        if cleanToken.isEmpty {
            keychain.deleteToken(for: hostScreenTokenKeychainId)
        } else {
            try? keychain.saveToken(cleanToken, for: hostScreenTokenKeychainId)
        }
    }

    func setLiveScreensEnabled(_ enabled: Bool) {
        guard liveScreensEnabled != enabled else { return }
        liveScreensEnabled = enabled
        if apiClient != nil && sseTask != nil {
            startEventStreamLoop()
        }
    }

    func localMascotShape(for botId: String) -> String? {
        localMascotShapes[botId]
    }

    func saveLocalMascotShape(_ shapeId: String, for botId: String) {
        localMascotShapes[botId] = shapeId
        UserDefaults.standard.set(localMascotShapes, forKey: localShapesKey)
    }

    func setHeroBot(_ botId: String) async {
        preferredHeroBotId = botId
        Haptics.light()
        guard let client = apiClient else { return }
        if let updated = try? await client.patchBot(botId: botId, pinned: true),
           let idx = bots.firstIndex(where: { $0.id == updated.id }) {
            bots[idx] = updated
        }
    }

    func createBot(
        name: String,
        color: MausColor,
        mascotBody: String,
        localShapeId: String,
        mascotBodyColor: String,
        mascotFaceColor: String?
    ) async throws -> WireBot {
        guard let client = apiClient else { throw OpenMausBotAPIError.unauthorized("尚未连接服务器") }
        let created = try await client.createBot(
            name: name,
            color: color,
            mascotBody: mascotBody,
            mascotBodyColor: mascotBodyColor,
            mascotFaceColor: mascotFaceColor
        )
        saveLocalMascotShape(localShapeId, for: created.id)
        if !bots.contains(where: { $0.id == created.id }) {
            bots.insert(created, at: 0)
        }
        Haptics.success()
        return created
    }

    func loadConnectors(fresh: Bool = false) async {
        guard let client = apiClient else { return }
        loadingConnectors = true
        defer { loadingConnectors = false }

        async let catalogTask = try? client.fetchConnectorCatalog()
        async let connectedTask = try? client.fetchConnectedConnectors(fresh: fresh)
        async let suggestionsTask = try? client.fetchConnectorSuggestions()
        async let mcpTask = try? client.fetchMCPServers()

        if let catalog = await catalogTask {
            connectorCatalog = catalog.cards
            connectorsConfigured = catalog.configured ?? true
        }
        if let connected = await connectedTask {
            connectorStates = connected.services
            if let cfg = connected.configured {
                connectorsConfigured = cfg
            }
        }
        if let suggestions = await suggestionsTask, let cards = suggestions.cards {
            connectorSuggestions = cards
        }
        if let servers = await mcpTask {
            mcpServers = servers
        }
    }

    func startAuthorizeConnector(slug: String) async throws -> URL? {
        guard let client = apiClient else { throw OpenMausBotAPIError.unauthorized("尚未连接服务器") }
        let response = try await client.authorizeConnector(slug: slug)
        if let raw = response.url, let url = URL(string: raw) {
            return url
        }
        if let error = response.error, !error.isEmpty {
            throw OpenMausBotAPIError.serverError(status: 400, message: error)
        }
        return nil
    }

    func disconnectConnector(slug: String, accountId: String? = nil) async throws {
        guard let client = apiClient else { throw OpenMausBotAPIError.unauthorized("尚未连接服务器") }
        try await client.disconnectConnector(slug: slug, accountId: accountId)
        await loadConnectors(fresh: true)
        Haptics.light()
    }

    func lastActivityTimestamp(for target: ChatTarget) -> Double {
        switch target {
        case .bot(let id):
            guard let bot = bots.first(where: { $0.id == id }) else { return 0 }
            if let msgAt = messagesByThread[bot.threadId]?.last(where: { $0.kind == "text" || $0.kind == "options" })?.at {
                return msgAt
            }
            return bot.tasks?.compactMap(\.updatedAt).max() ?? 0
        case .group(let id):
            guard let group = groups.first(where: { $0.id == id }) else { return 0 }
            if let msgAt = messagesByThread[group.threadId]?.last(where: { $0.kind == "text" || $0.kind == "options" })?.at {
                return msgAt
            }
            return group.tasks?.compactMap(\.updatedAt).max() ?? group.createdAt ?? 0
        }
    }

    // MARK: - 模型切换、全员提速与局域网竞速直连

    func loadInstances(fresh: Bool = false) async {
        guard let client = apiClient else { return }
        loadingInstances = true
        defer { loadingInstances = false }
        if let list = try? await client.fetchInstances(fresh: fresh) {
            instances = list
        }
    }

    func updateBotModel(botId: String, selection: ModelSelection) async throws {
        guard let client = apiClient else { throw OpenMausBotAPIError.unauthorized("尚未连接服务器") }
        let threadId = bots.first(where: { $0.id == botId })?.threadId
        if let updated = try await client.setBotModel(botId: botId, selection: selection, threadId: threadId),
           let idx = bots.firstIndex(where: { $0.id == updated.id }) {
            bots[idx] = updated
        } else if let idx = bots.firstIndex(where: { $0.id == botId }) {
            let old = bots[idx]
            bots[idx] = WireBot(
                id: old.id,
                threadId: old.threadId,
                mainThreadId: old.mainThreadId,
                name: old.name,
                title: old.title,
                description: old.description,
                color: old.color,
                mascotExpression: old.mascotExpression,
                mascotBody: old.mascotBody,
                mascotBodyColor: old.mascotBodyColor,
                mascotFaceColor: old.mascotFaceColor,
                avatarUrl: old.avatarUrl,
                unread: old.unread,
                busy: old.busy,
                activity: old.activity,
                waitingForTeammates: old.waitingForTeammates,
                pinned: old.pinned,
                hidden: old.hidden,
                section: old.section,
                voice: old.voice,
                computer: old.computer,
                cloudBackend: old.cloudBackend,
                browser: old.browser,
                browserProfile: old.browserProfile,
                mcpServers: old.mcpServers,
                approvalMode: old.approvalMode,
                autoStartVps: old.autoStartVps,
                modelSelection: selection,
                tasks: old.tasks,
                messages: old.messages,
                hasMore: old.hasMore
            )
        }
        Haptics.success()
    }

    /// 为指定 Bot 推导极速挡配置（Codex 优先切 `+priority` Fast 模型 + 指定 effort；Antigravity 切指定 variant）。
    func recommendedFastSelection(for bot: WireBot, targetLevel: String = "medium") -> ModelSelection? {
        guard let current = bot.modelSelection else { return nil }
        let inst = instances.first(where: { $0.instanceId == current.instanceId })
        let options = inst?.models?.options ?? []

        // 优先尝试同名 +priority 极速通道（如 gpt-6.1-sol -> gpt-6.1-sol+priority）
        let fastCandidateId = current.model.hasSuffix("+priority") ? current.model : "\(current.model)+priority"
        let matchedFastOption = options.first(where: { $0.id == fastCandidateId })
        let chosenOption = matchedFastOption ?? options.first(where: { $0.id == current.model })
        let nextModelId = matchedFastOption?.id ?? current.model

        if let variants = chosenOption?.variants, !variants.isEmpty {
            let picked = variants.first(where: { $0.id == targetLevel })?.id
                ?? variants.first(where: { $0.id == "medium" })?.id
                ?? variants.first?.id
            return ModelSelection(instanceId: current.instanceId, model: nextModelId, effort: nil, variant: picked)
        }

        let efforts = chosenOption?.effortLevels ?? inst?.capabilities?.effortLevels ?? []
        if !efforts.isEmpty {
            let picked = efforts.first(where: { $0 == targetLevel })
                ?? efforts.first(where: { $0 == "medium" })
                ?? efforts.first
            return ModelSelection(instanceId: current.instanceId, model: nextModelId, effort: picked, variant: nil)
        }

        return ModelSelection(
            instanceId: current.instanceId,
            model: nextModelId,
            effort: current.effort != nil ? targetLevel : nil,
            variant: current.variant != nil ? targetLevel : nil
        )
    }

    func applyFastSpeedToAllBots(targetLevel: String = "medium") async -> Int {
        if instances.isEmpty {
            await loadInstances()
        }
        var updatedCount = 0
        for bot in bots {
            guard let fast = recommendedFastSelection(for: bot, targetLevel: targetLevel),
                  fast != bot.modelSelection else {
                continue
            }
            if (try? await updateBotModel(botId: bot.id, selection: fast)) != nil {
                updatedCount += 1
            }
        }
        return updatedCount
    }

    func displayModelBadge(for bot: WireBot) -> String {
        guard let sel = bot.modelSelection else { return "选择模型" }
        let inst = instances.first(where: { $0.instanceId == sel.instanceId })
        let label = inst?.models?.options.first(where: { $0.id == sel.model })?.label ?? sel.model
        let levelRaw = sel.variant ?? sel.effort
        if let levelRaw, !levelRaw.isEmpty {
            return "\(label) · \(Self.speedLabel(for: levelRaw))"
        }
        return label
    }

    static func speedLabel(for level: String) -> String {
        switch level.lowercased() {
        case "low": return "极速"
        case "medium": return "均衡"
        case "high": return "深度"
        case "xhigh": return "超深"
        case "max", "ultra": return "极限"
        default: return level
        }
    }

    /// 为当前服务器添加或更新局域网高速直连备用地址，并立即触发并发竞速切换。
    func addFallbackEndpoint(_ rawAddress: String) async throws {
        guard let normalized = PairingInvite.normalizeServerURL(rawAddress) else {
            throw OpenMausBotAPIError.invalidURL
        }
        guard var profile = activeProfile,
              let idx = profiles.firstIndex(where: { $0.id == profile.id }),
              let token = keychain.loadToken(for: profile.id) else {
            throw OpenMausBotAPIError.unauthorized("尚未连接服务器")
        }
        let targetStr = normalized.absoluteString
        if profile.baseURL.lowercased() != targetStr.lowercased() {
            profile.fallbackURLs.removeAll { $0.lowercased() == targetStr.lowercased() }
            profile.fallbackURLs.insert(targetStr, at: 0)
            profiles[idx] = profile
            persistProfiles()
        }
        await connect(profile: profile, token: token)
    }

    func removeFallbackEndpoint(_ urlString: String) {
        guard var profile = activeProfile,
              let idx = profiles.firstIndex(where: { $0.id == profile.id }) else { return }
        profile.fallbackURLs.removeAll { $0 == urlString }
        profiles[idx] = profile
        persistProfiles()
    }

    func reselectFastestEndpoint() async {
        guard let profile = activeProfile, let token = keychain.loadToken(for: profile.id) else { return }
        await connect(profile: profile, token: token)
    }

    private func scheduleLiveFlush(for threadId: String) {
        if !threadId.isEmpty {
            pendingLiveFlushThreads.insert(threadId)
        }
        guard liveFlushTask == nil else { return }
        liveFlushTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 65_000_000) // 65ms 按会话合并节流，120Hz 顺滑不掉帧
            await MainActor.run {
                guard let self else { return }
                self.liveFlushTask = nil
                let dirty = self.pendingLiveFlushThreads
                self.pendingLiveFlushThreads.removeAll()
                for tid in dirty {
                    self.liveRevisionByThread[tid, default: 0] += 1
                }
            }
        }
    }

    // MARK: - 启动与生命周期

    func bootstrap() async {
        guard let profile = activeProfile, let token = keychain.loadToken(for: profile.id) else {
            connectionState = .disconnected
            return
        }
        await connect(profile: profile, token: token)
    }

    func handleIncomingURL(_ url: URL) {
        if let invite = PairingInvite.parse(url.absoluteString) {
            pendingInvite = invite
        }
    }

    func handleScenePhase(_ phase: ScenePhase) {
        switch phase {
        case .active:
            if isPaired {
                Task {
                    await reconnectIfNeeded()
                    try? await refreshSnapshot()
                }
            }
        case .background:
            sseTask?.cancel()
            sseTask = nil
        default:
            break
        }
    }

    // MARK: - 配对与切换服务器

    func pair(baseURL: URL, fallbackURLs: [URL] = [], code: String, name: String? = nil) async throws {
        let candidates = [baseURL] + fallbackURLs
        let chosen = await APIClient.selectReachableURL(from: candidates) ?? baseURL
        let client = APIClient(baseURL: chosen)
        let deviceName = UIDevice.current.name
        let response = try await client.pair(code: code.trimmingCharacters(in: .whitespacesAndNewlines), deviceName: deviceName)

        let profileName = (name?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false)
            ? name!
            : (response.serverName ?? chosen.host ?? "OpenMausBot")

        let profile = ServerProfile(
            name: profileName,
            baseURL: chosen.absoluteString,
            fallbackURLs: candidates.map(\.absoluteString).filter { $0 != chosen.absoluteString },
            deviceId: response.device?.id
        )
        try keychain.saveToken(response.token, for: profile.id)

        profiles.removeAll { $0.baseURL.lowercased() == profile.baseURL.lowercased() }
        profiles.insert(profile, at: 0)
        activeProfileId = profile.id
        persistProfiles()
        pendingInvite = nil
        Haptics.success()

        await connect(profile: profile, token: response.token)
    }

    func switchServer(_ profile: ServerProfile) async {
        guard let token = keychain.loadToken(for: profile.id) else { return }
        activeProfileId = profile.id
        persistProfiles()
        sseCursor = nil
        liveEngine.reset()
        messagesByThread.removeAll()
        pendingQueuedByThread.removeAll()
        failedSendsByThread.removeAll()
        serverComputerConfig = nil
        await connect(profile: profile, token: token)
    }

    func signOutCurrentServer() {
        sseTask?.cancel()
        sseTask = nil
        sseCursor = nil
        if let profile = activeProfile {
            keychain.deleteToken(for: profile.id)
            profiles.removeAll { $0.id == profile.id }
            activeProfileId = profiles.first?.id
            persistProfiles()
        }
        apiClient = nil
        bots = []
        groups = []
        messagesByThread = [:]
        pendingQueuedByThread = [:]
        failedSendsByThread = [:]
        serverComputerConfig = nil
        hasMoreByThread = [:]
        liveEngine.reset()
        connectionState = .disconnected
    }

    func clearImageCache() {
        imageCache.removeAllObjects()
        inlineBase64ImageCache.removeAllObjects()
    }

    // MARK: - 连接与 SSE 实时同步

    private func connect(profile: ServerProfile, token: String) async {
        sseTask?.cancel()
        sseTask = nil
        connectionState = .connecting

        let candidates = profile.allCandidateURLs
        let chosen = await APIClient.selectReachableURL(from: candidates) ?? URL(string: profile.baseURL)!
        let client = APIClient(baseURL: chosen, token: token)
        self.apiClient = client
        self.activeEndpointURL = chosen.absoluteString
        self.activeEndpointRTTMs = await client.measureHealthRTT()

        do {
            try await refreshSnapshot()
            startEventStreamLoop()
            Task { await self.loadInstances() }
            Task { await self.loadBrowserIsolationState() }
        } catch let error as OpenMausBotAPIError {
            if case .unauthorized(let msg) = error {
                bannerError = msg
                connectionState = .disconnected
            } else {
                bannerError = error.localizedDescription
                connectionState = .reconnecting(error.localizedDescription)
                startEventStreamLoop()
            }
        } catch {
            bannerError = error.localizedDescription
            connectionState = .reconnecting(error.localizedDescription)
            startEventStreamLoop()
        }
    }

    func reconnectIfNeeded() async {
        guard let profile = activeProfile, let token = keychain.loadToken(for: profile.id) else { return }
        if let client = apiClient {
            // 后台切回前台或 Wi-Fi/5G 切换时探测当前线路存活；若失联且存在备用线路，立即自动竞速切线！
            let rtt = await client.measureHealthRTT()
            if rtt != nil {
                activeEndpointRTTMs = rtt
                startEventStreamLoop()
            } else {
                await connect(profile: profile, token: token)
            }
        } else {
            await connect(profile: profile, token: token)
        }
    }

    func refreshSnapshot() async throws {
        guard let client = apiClient else { return }
        let snapshot = try await client.fetchBotsAndGroups(messagesLimit: 40, tail: 1)
        bots = snapshot.bots.filter { $0.hidden != true }
        groups = snapshot.groups
        sections = snapshot.sections ?? []
        for bot in bots {
            if let msgs = bot.messages {
                mergeTranscript(threadId: bot.threadId, incoming: msgs, hasMore: bot.hasMore)
            }
        }
        for group in groups {
            if let msgs = group.messages {
                mergeTranscript(threadId: group.threadId, incoming: msgs, hasMore: group.hasMore)
            }
        }
        connectionState = .connected
        bannerError = nil
    }

    private func startEventStreamLoop() {
        sseTask?.cancel()
        sseTask = Task { [weak self] in
            var backoffNs: UInt64 = 1_000_000_000
            while !Task.isCancelled {
                guard let self, let client = self.apiClient else { return }
                do {
                    let stream = await client.openEventStream(since: self.sseCursor, includeScreens: self.liveScreensEnabled)
                    for try await envelope in stream {
                        if Task.isCancelled { break }
                        backoffNs = 1_000_000_000
                        if let id = envelope.id, !id.isEmpty {
                            self.sseCursor = id
                        }
                        await self.handleFrame(envelope.frame)
                    }
                    if !Task.isCancelled {
                        self.connectionState = .reconnecting("连接中断，正在重连…")
                        try? await Task.sleep(nanoseconds: backoffNs)
                        backoffNs = min(backoffNs * 2, 12_000_000_000)
                    }
                } catch let error as OpenMausBotAPIError {
                    if case .unauthorized(let msg) = error {
                        self.bannerError = msg
                        self.connectionState = .disconnected
                        return
                    }
                    self.connectionState = .reconnecting(error.localizedDescription)
                    try? await Task.sleep(nanoseconds: backoffNs)
                    backoffNs = min(backoffNs * 2, 12_000_000_000)
                } catch {
                    if Task.isCancelled { break }
                    self.connectionState = .reconnecting("网络波动，重连中…")
                    try? await Task.sleep(nanoseconds: backoffNs)
                    backoffNs = min(backoffNs * 2, 12_000_000_000)
                }
            }
        }
    }

    private func handleFrame(_ frame: ServerFrame) async {
        switch frame {
        case .hello(let cursor, let resumed):
            if !cursor.isEmpty { sseCursor = cursor }
            connectionState = .connected
            bannerError = nil
            if !resumed {
                liveEngine.markStreamGap()
                liveRevision += 1
                for tid in liveRevisionByThread.keys {
                    liveRevisionByThread[tid, default: 0] += 1
                }
                try? await refreshSnapshot()
            }

        case .message(let threadId, let message):
            if !message.isUser {
                pendingThinkingThreads.remove(threadId)
            } else {
                consumePendingQueuedIfMatched(threadId: threadId, message: message)
            }
            liveEngine.noteSavedMessage(threadId: threadId, message: message)
            appendOrReplaceMessage(threadId: threadId, message: message)
            bumpThreadRevision(threadId)

        case .messagePatch(let threadId, let message):
            appendOrReplaceMessage(threadId: threadId, message: message)
            bumpThreadRevision(threadId)

        case .bot(let updated):
            if updated.hidden == true {
                bots.removeAll { $0.id == updated.id }
                return
            }
            if let idx = bots.firstIndex(where: { $0.id == updated.id }) {
                bots[idx] = updated
            } else {
                bots.insert(updated, at: 0)
            }
            if let msgs = updated.messages {
                mergeTranscript(threadId: updated.threadId, incoming: msgs, hasMore: updated.hasMore)
            }

        case .botDeleted(let botId):
            bots.removeAll { $0.id == botId }

        case .group(let updated):
            if let idx = groups.firstIndex(where: { $0.id == updated.id }) {
                groups[idx] = updated
            } else {
                groups.insert(updated, at: 0)
            }
            if let msgs = updated.messages {
                mergeTranscript(threadId: updated.threadId, incoming: msgs, hasMore: updated.hasMore)
            }

        case .groupDeleted(let groupId):
            groups.removeAll { $0.id == groupId }

        case .sections(let nextSections):
            sections = nextSections

        case .botsOrder(let ids):
            let order = Dictionary(uniqueKeysWithValues: ids.enumerated().map { ($1, $0) })
            bots.sort { (order[$0.id] ?? Int.max) < (order[$1.id] ?? Int.max) }

        case .groupsOrder(let ids):
            let order = Dictionary(uniqueKeysWithValues: ids.enumerated().map { ($1, $0) })
            groups.sort { (order[$0.id] ?? Int.max) < (order[$1.id] ?? Int.max) }

        case .runtime(let event):
            liveEngine.apply(event)
            if event.type == "content.delta" {
                pendingThinkingThreads.remove(event.threadId)
                scheduleLiveFlush(for: event.threadId)
            } else {
                if event.type == "turn.completed" || event.type == "runtime.error" || event.type == "session.exited" {
                    pendingThinkingThreads.remove(event.threadId)
                }
                bumpThreadRevision(event.threadId)
            }

        case .screen(let botId, _, let surface, let png, _):
            if !botId.isEmpty, !png.isEmpty, let img = decodeBase64Image(png) {
                liveScreenFramesByBot[botId] = LiveScreenFrame(image: img, surface: surface, at: Date())
            }

        case .unknown:
            break
        }
    }

    // MARK: - 聊天读写、并发流式视图与分页

    func displayedMessages(for target: ChatTarget) -> [WireMessage] {
        let threadId: String
        let speakerResolver: (String?) -> MessageSpeaker?
        switch target {
        case .bot(let botId):
            guard let bot = bots.first(where: { $0.id == botId }) else { return [] }
            threadId = bot.threadId
            speakerResolver = { _ in MessageSpeaker(botId: bot.id, name: bot.name, color: bot.color.rawValue) }
        case .group(let groupId):
            guard let group = groups.first(where: { $0.id == groupId }) else { return [] }
            threadId = group.threadId
            let memberMap = Dictionary(uniqueKeysWithValues: bots.map { ($0.id, $0) })
            speakerResolver = { botId in
                let id = botId ?? group.busyBotId
                guard let id, let member = memberMap[id] else { return nil }
                return MessageSpeaker(botId: member.id, name: member.name, color: member.color.rawValue)
            }
        }
        // 仅订阅当前会话的修订号，避免后台其他群流式输出拖慢当前聊天滚动
        _ = liveRevisionByThread[threadId]
        let saved = messagesByThread[threadId] ?? []
        let live = liveEngine.liveMessages(for: threadId, transcript: saved, speakerResolver: speakerResolver)
        return live.isEmpty ? saved : (saved + live)
    }

    func ensureThreadLoaded(threadId: String) async {
        guard let client = apiClient else { return }
        if let page = try? await client.fetchThreadMessages(threadId: threadId, limit: 40) {
            mergeTranscript(threadId: threadId, incoming: page.messages, hasMore: page.hasMore)
        }
    }

    /// 发消息后的防静默断流保底同步：正常走毫秒级 SSE 推送；仅当网络切换导致 SSE 静默掉线时自动补齐回复。
    private func scheduleReplySyncFallback(threadId: String, sentAfterMs: Double) {
        Task { [weak self] in
            for delaySec in [4, 10, 20] {
                try? await Task.sleep(nanoseconds: UInt64(delaySec) * 1_000_000_000)
                guard let self, let client = self.apiClient else { return }
                let hasNewerReply = (self.messagesByThread[threadId] ?? []).contains {
                    !$0.isUser && $0.kind == "text" && $0.at >= sentAfterMs - 1000
                }
                if hasNewerReply && !self.pendingThinkingThreads.contains(threadId) {
                    return
                }
                if let page = try? await client.fetchThreadMessages(threadId: threadId, limit: 40) {
                    self.mergeTranscript(threadId: threadId, incoming: page.messages, hasMore: page.hasMore)
                    let arrived = page.messages.contains { !$0.isUser && $0.kind == "text" && $0.at >= sentAfterMs - 1000 }
                    if arrived {
                        self.pendingThinkingThreads.remove(threadId)
                        self.bumpThreadRevision(threadId)
                        return
                    }
                }
            }
        }
    }

    @discardableResult
    func loadOlderMessages(threadId: String) async -> Int {
        guard let client = apiClient,
              hasMoreByThread[threadId] == true,
              !loadingOlderThreads.contains(threadId),
              let oldestId = messagesByThread[threadId]?.first?.id else {
            return 0
        }
        loadingOlderThreads.insert(threadId)
        defer { loadingOlderThreads.remove(threadId) }
        do {
            let page = try await client.fetchThreadMessages(threadId: threadId, before: oldestId, limit: 40)
            let existing = messagesByThread[threadId] ?? []
            let existingIds = Set(existing.map(\.id))
            let prepended = page.messages.filter { !existingIds.contains($0.id) }
            if !prepended.isEmpty {
                messagesByThread[threadId] = prepended + existing
                bumpThreadRevision(threadId)
            }
            hasMoreByThread[threadId] = page.hasMore ?? false
            return prepended.count
        } catch {
            bannerError = error.localizedDescription
            return 0
        }
    }

    func sendMessage(
        to target: ChatTarget,
        text: String,
        attachments: [ParsedInlineAttachment] = [],
        replyToId: String? = nil,
        mentions: [String]? = nil,
        existingSendId: String? = nil
    ) async {
        let fullText = AttachmentMarkup.compose(text: text, attachments: attachments)
        guard !fullText.isEmpty else { return }

        let sendId = existingSendId ?? UUID().uuidString
        let nowMs = Date().timeIntervalSince1970 * 1000

        guard apiClient != nil else {
            let errMsg = "尚未连接到服务器，请检查网络或重新连接"
            let tid: String? = {
                switch target {
                case .bot(let id): return bots.first(where: { $0.id == id })?.threadId
                case .group(let id): return groups.first(where: { $0.id == id })?.threadId
                }
            }()
            if let tid {
                recordFailedSend(FailedSendItem(
                    sendId: sendId,
                    target: target,
                    threadId: tid,
                    text: text,
                    attachments: attachments,
                    replyToId: replyToId,
                    mentions: mentions,
                    errorMessage: errMsg,
                    createdAt: nowMs
                ))
            }
            bannerError = errMsg
            Haptics.warning()
            return
        }
        Haptics.light()

        // 清理之前同一 sendId 的失败记录（如用户点击一键重发）
        switch target {
        case .bot(let botId):
            guard let bot = bots.first(where: { $0.id == botId }) else { return }
            let threadId = bot.threadId
            dismissFailedSend(threadId: threadId, sendId: sendId)
            let optimistic = WireMessage(
                id: "optimistic-\(sendId)",
                role: "user",
                kind: "text",
                text: fullText,
                at: nowMs,
                replyToId: replyToId,
                sendId: sendId
            )
            appendOrReplaceMessage(threadId: threadId, message: optimistic)
            pendingThinkingThreads.insert(threadId)
            do {
                let receipt = try await executeSendWithFailover { client in
                    try await client.sendBotMessage(
                        botId: botId,
                        threadId: threadId,
                        text: fullText,
                        sendId: sendId,
                        replyToId: replyToId,
                        followUp: bot.isWorking ? "steer" : nil
                    )
                }
                let resolvedThreadId = receipt.threadId ?? threadId
                if let confirmed = receipt.message {
                    appendOrReplaceMessage(threadId: resolvedThreadId, message: confirmed)
                } else if receipt.queued == true, let queueId = receipt.queueId {
                    removeMessage(threadId: threadId, id: optimistic.id)
                    let wasEmpty = (pendingQueuedByThread[resolvedThreadId]?.isEmpty ?? true)
                    enqueuePending(PendingQueuedMessage(
                        queueId: queueId,
                        threadId: resolvedThreadId,
                        text: fullText,
                        sendId: sendId,
                        steering: wasEmpty
                    ))
                    if wasEmpty {
                        await steerPendingQueued(target: target, queueId: queueId, quiet: true)
                    }
                }
                scheduleReplySyncFallback(threadId: resolvedThreadId, sentAfterMs: nowMs)
            } catch {
                pendingThinkingThreads.remove(threadId)
                removeMessage(threadId: threadId, id: optimistic.id)
                recordFailedSend(FailedSendItem(
                    sendId: sendId,
                    target: target,
                    threadId: threadId,
                    text: text,
                    attachments: attachments,
                    replyToId: replyToId,
                    mentions: mentions,
                    errorMessage: error.localizedDescription,
                    createdAt: nowMs
                ))
                bannerError = "消息发送失败：\(error.localizedDescription)"
                Haptics.warning()
            }

        case .group(let groupId):
            guard let group = groups.first(where: { $0.id == groupId }) else { return }
            let threadId = group.threadId
            dismissFailedSend(threadId: threadId, sendId: sendId)
            let optimistic = WireMessage(
                id: "optimistic-\(sendId)",
                role: "user",
                kind: "text",
                text: fullText,
                at: nowMs,
                replyToId: replyToId,
                sendId: sendId
            )
            appendOrReplaceMessage(threadId: threadId, message: optimistic)
            pendingThinkingThreads.insert(threadId)
            do {
                let receipt = try await executeSendWithFailover { client in
                    try await client.sendGroupMessage(
                        groupId: groupId,
                        threadId: threadId,
                        text: fullText,
                        sendId: sendId,
                        replyToId: replyToId,
                        mentions: mentions?.isEmpty == false ? mentions : nil
                    )
                }
                let resolvedThreadId = receipt.threadId ?? threadId
                if let confirmed = receipt.message {
                    appendOrReplaceMessage(threadId: resolvedThreadId, message: confirmed)
                } else if receipt.queued == true, let queueId = receipt.queueId {
                    // 群里正在发言时服务端将消息入队，立刻展示在待发区并自动尝试实时插话（steer）！
                    removeMessage(threadId: threadId, id: optimistic.id)
                    let wasEmpty = (pendingQueuedByThread[resolvedThreadId]?.isEmpty ?? true)
                    enqueuePending(PendingQueuedMessage(
                        queueId: queueId,
                        threadId: resolvedThreadId,
                        text: fullText,
                        sendId: sendId,
                        steering: wasEmpty
                    ))
                    if wasEmpty {
                        await steerPendingQueued(target: target, queueId: queueId, quiet: true)
                    }
                }
                scheduleReplySyncFallback(threadId: resolvedThreadId, sentAfterMs: nowMs)
            } catch {
                pendingThinkingThreads.remove(threadId)
                removeMessage(threadId: threadId, id: optimistic.id)
                recordFailedSend(FailedSendItem(
                    sendId: sendId,
                    target: target,
                    threadId: threadId,
                    text: text,
                    attachments: attachments,
                    replyToId: replyToId,
                    mentions: mentions,
                    errorMessage: error.localizedDescription,
                    createdAt: nowMs
                ))
                bannerError = "消息发送失败：\(error.localizedDescription)"
                Haptics.warning()
            }
        }
    }

    /// 幂等发送 + 自动瞬断重试 + 多线路故障自动切换（彻底杜绝锁屏恢复 TCP 复位或 Wi-Fi/5G 切换导致消息消失）。
    private func executeSendWithFailover(_ operation: (APIClient) async throws -> SendMessageReceipt) async throws -> SendMessageReceipt {
        guard let initialClient = apiClient else {
            throw OpenMausBotAPIError.unauthorized("尚未连接到服务器")
        }
        do {
            return try await operation(initialClient)
        } catch let firstError {
            guard isRetryableSendError(firstError) else { throw firstError }
            // 第 1 次重试：350ms 后快速重连克服后台切回 TCP keep-alive 复位（沿用同一 sendId 服务端幂等去重）
            try? await Task.sleep(nanoseconds: 350_000_000)
            do {
                let currentClient = apiClient ?? initialClient
                return try await operation(currentClient)
            } catch let secondError {
                guard isRetryableSendError(secondError) else { throw secondError }
                // 第 2 次重试：若配置了多条候选线路（局域网 / Tailscale / 公网），自动竞速切换到当前可达线路再发！
                if let profile = activeProfile,
                   let token = keychain.loadToken(for: profile.id),
                   profile.allCandidateURLs.count > 1,
                   let switchedURL = await APIClient.selectReachableURL(from: profile.allCandidateURLs) {
                    let nextClient = APIClient(baseURL: switchedURL, token: token)
                    self.apiClient = nextClient
                    self.activeEndpointURL = switchedURL.absoluteString
                    self.activeEndpointRTTMs = await nextClient.measureHealthRTT()
                    self.startEventStreamLoop()
                    return try await operation(nextClient)
                }
                try? await Task.sleep(nanoseconds: 600_000_000)
                return try await operation(apiClient ?? initialClient)
            }
        }
    }

    private func isRetryableSendError(_ error: Error) -> Bool {
        if let apiErr = error as? OpenMausBotAPIError {
            switch apiErr {
            case .network:
                return true
            case .serverError(let status, _):
                return status >= 500 || status == 408 || status == 429
            default:
                return false
            }
        }
        return true
    }

    private func recordFailedSend(_ item: FailedSendItem) {
        var list = failedSendsByThread[item.threadId] ?? []
        list.removeAll { $0.sendId == item.sendId }
        list.append(item)
        failedSendsByThread[item.threadId] = list
    }

    func retryFailedSend(threadId: String, sendId: String) async {
        guard let item = failedSendsByThread[threadId]?.first(where: { $0.sendId == sendId }) else { return }
        await sendMessage(
            to: item.target,
            text: item.text,
            attachments: item.attachments,
            replyToId: item.replyToId,
            mentions: item.mentions,
            existingSendId: item.sendId
        )
    }

    func dismissFailedSend(threadId: String, sendId: String) {
        guard var list = failedSendsByThread[threadId] else { return }
        list.removeAll { $0.sendId == sendId }
        if list.isEmpty {
            failedSendsByThread.removeValue(forKey: threadId)
        } else {
            failedSendsByThread[threadId] = list
        }
    }

    /// 主动将排队中的补充消息尝试插入当前正在发言的 Bot 回合（对齐桌面端 `steerGroupQueued` / `steerQueued`）。
    func steerPendingQueued(target: ChatTarget, queueId: String, quiet: Bool = false) async {
        guard let client = apiClient else { return }
        let threadId: String
        switch target {
        case .bot(let botId):
            guard let bot = bots.first(where: { $0.id == botId }) else { return }
            threadId = bot.threadId
        case .group(let groupId):
            guard let group = groups.first(where: { $0.id == groupId }) else { return }
            threadId = group.threadId
        }
        setPendingQueuedState(threadId: threadId, queueId: queueId, steering: true, hint: nil)

        do {
            let receipt: SteerQueueReceipt
            switch target {
            case .bot(let botId):
                receipt = try await client.steerBotQueued(botId: botId, queueId: queueId, threadId: threadId)
            case .group(let groupId):
                receipt = try await client.steerGroupQueued(groupId: groupId, queueId: queueId, threadId: threadId)
            }
            let targetThread = receipt.threadId ?? threadId
            if receipt.steered == true {
                if let msgs = receipt.messages {
                    for msg in msgs {
                        appendOrReplaceMessage(threadId: targetThread, message: msg)
                    }
                }
                let consumed = Set(receipt.queueIds ?? [queueId])
                removePendingQueued(threadId: targetThread, queueIds: consumed)
                bumpThreadRevision(targetThread)
                if !quiet { Haptics.success() }
            } else {
                let reasonHint: String? = {
                    if receipt.blockedBy == "images" {
                        return "含图片消息无法中途插入，将在本轮结束后自动发送"
                    }
                    return quiet ? nil : "当前发言不支持中途插入，可点「打断并发送」立刻发出"
                }()
                setPendingQueuedState(threadId: targetThread, queueId: queueId, steering: false, hint: reasonHint)
            }
        } catch {
            // 若 404 说明已被服务端自动消费发进聊天流，顺手拉一次最新消息清理掉队列条
            setPendingQueuedState(threadId: threadId, queueId: queueId, steering: false, hint: nil)
            if case OpenMausBotAPIError.serverError(let status, _) = error, status == 404 {
                removePendingQueued(threadId: threadId, queueIds: [queueId])
                await ensureThreadLoaded(threadId: threadId)
            } else if !quiet {
                bannerError = error.localizedDescription
            }
        }
    }

    /// 立即打断当前正在说话的 Bot，让服务端马上放行待发队列里的补充消息进入群聊！
    func interruptAndSendPendingQueued(for target: ChatTarget) async {
        await stopWorking(for: target)
        let threadId: String? = {
            switch target {
            case .bot(let id): return bots.first(where: { $0.id == id })?.threadId
            case .group(let id): return groups.first(where: { $0.id == id })?.threadId
            }
        }()
        if let threadId {
            // 稍候片刻同步一次确保新发出的队列消息即刻刷新上屏
            Task { [weak self] in
                try? await Task.sleep(nanoseconds: 700_000_000)
                await self?.ensureThreadLoaded(threadId: threadId)
            }
        }
    }

    /// 撤回一条排队中的补充消息，并返回原文方便回填到输入框继续编辑。
    func cancelPendingQueued(target: ChatTarget, queueId: String) async -> String? {
        guard let client = apiClient else { return nil }
        let threadId: String
        switch target {
        case .bot(let botId):
            guard let bot = bots.first(where: { $0.id == botId }) else { return nil }
            threadId = bot.threadId
        case .group(let groupId):
            guard let group = groups.first(where: { $0.id == groupId }) else { return nil }
            threadId = group.threadId
        }
        let savedText = pendingQueuedByThread[threadId]?.first(where: { $0.queueId == queueId })?.text
        do {
            switch target {
            case .bot(let botId):
                try await client.cancelBotQueued(botId: botId, queueId: queueId, threadId: threadId)
            case .group(let groupId):
                try await client.cancelGroupQueued(groupId: groupId, queueId: queueId)
            }
            removePendingQueued(threadId: threadId, queueIds: [queueId])
            Haptics.light()
            return savedText
        } catch {
            if case OpenMausBotAPIError.serverError(let status, _) = error, status == 404 {
                removePendingQueued(threadId: threadId, queueIds: [queueId])
                await ensureThreadLoaded(threadId: threadId)
            } else {
                bannerError = error.localizedDescription
            }
            return nil
        }
    }

    func stopWorking(for target: ChatTarget) async {
        guard let client = apiClient else { return }
        Haptics.medium()
        do {
            switch target {
            case .bot(let botId):
                guard let bot = bots.first(where: { $0.id == botId }) else { return }
                pendingThinkingThreads.remove(bot.threadId)
                liveEngine.stop(threadId: bot.threadId)
                bumpThreadRevision(bot.threadId)
                try await client.interruptBot(botId: botId, threadId: bot.threadId)
            case .group(let groupId):
                guard let group = groups.first(where: { $0.id == groupId }) else { return }
                pendingThinkingThreads.remove(group.threadId)
                liveEngine.stop(threadId: group.threadId)
                bumpThreadRevision(group.threadId)
                try await client.interruptGroup(groupId: groupId, threadId: group.threadId)
            }
        } catch {
            bannerError = error.localizedDescription
        }
    }

    func markRead(for target: ChatTarget) async {
        guard let client = apiClient else { return }
        switch target {
        case .bot(let botId):
            guard let bot = bots.first(where: { $0.id == botId }), bot.unread else { return }
            try? await client.markBotRead(botId: botId, threadId: bot.threadId)
        case .group(let groupId):
            guard let group = groups.first(where: { $0.id == groupId }), group.unread else { return }
            try? await client.markGroupRead(groupId: groupId, threadId: group.threadId)
        }
    }

    func respondToCard(threadId: String, requestId: String, behavior: String, message: String? = nil, always: Bool = false) async {
        guard let client = apiClient else { return }
        Haptics.medium()
        do {
            try await client.respondToRequest(threadId: threadId, requestId: requestId, behavior: behavior, message: message, always: always)
            Haptics.success()
        } catch {
            bannerError = error.localizedDescription
            Haptics.warning()
        }
    }

    func toggleReaction(threadId: String, messageId: String, emoji: String) async {
        guard let client = apiClient else { return }
        Haptics.light()
        do {
            try await client.toggleReaction(threadId: threadId, messageId: messageId, emoji: emoji)
        } catch {
            bannerError = error.localizedDescription
        }
    }

    // MARK: - 群设置、头像上传与建群

    func uploadImageData(_ data: Data, mime: String = "image/jpeg") async throws -> UploadedAttachment {
        guard let client = apiClient else { throw OpenMausBotAPIError.unauthorized("尚未连接服务器") }
        return try await client.uploadImage(data: data, mime: mime)
    }

    func updateGroup(groupId: String, patch: GroupPatchPayload) async throws {
        guard let client = apiClient else { throw OpenMausBotAPIError.unauthorized("尚未连接服务器") }
        if let updated = try await client.patchGroup(groupId: groupId, patch: patch) {
            if let idx = groups.firstIndex(where: { $0.id == updated.id }) {
                groups[idx] = updated
            }
        }
        Haptics.success()
    }

    func createGroup(name: String, memberIds: [String], avatarUrl: String?, defaultResponder: GroupDefaultResponder) async throws -> WireGroup? {
        guard let client = apiClient else { throw OpenMausBotAPIError.unauthorized("尚未连接服务器") }
        let created = try await client.createGroup(name: name, memberIds: memberIds, avatarUrl: avatarUrl, defaultResponder: defaultResponder)
        if let created, !groups.contains(where: { $0.id == created.id }) {
            groups.insert(created, at: 0)
        }
        Haptics.success()
        return created
    }

    func switchGroupTask(groupId: String, threadId: String) async {
        guard let client = apiClient else { return }
        do {
            if let updated = try await client.switchGroupTask(groupId: groupId, threadId: threadId) {
                if let idx = groups.firstIndex(where: { $0.id == updated.id }) {
                    groups[idx] = updated
                }
                if let msgs = updated.messages {
                    mergeTranscript(threadId: updated.threadId, incoming: msgs, hasMore: updated.hasMore)
                }
            }
        } catch {
            bannerError = error.localizedDescription
        }
    }

    func setGroupHold(groupId: String, botId: String, held: Bool) async {
        guard let client = apiClient else { return }
        do {
            if let updated = try await client.setGroupHold(groupId: groupId, botId: botId, held: held),
               let idx = groups.firstIndex(where: { $0.id == updated.id }) {
                groups[idx] = updated
            }
        } catch {
            bannerError = error.localizedDescription
        }
    }

    // MARK: - Bot 屏幕、工作位置与云电脑管理

    func loadServerComputerConfig() async {
        guard let client = apiClient else { return }
        if let cfg = try? await client.fetchServerComputerConfig() {
            serverComputerConfig = cfg
        }
    }

    /// 并发刷新原生浏览器资料列表（`/api/config`）与真实 Chrome 资料驻留 MCP 列表（`/api/mcp/servers`）。
    func loadBrowserIsolationState() async {
        guard let client = apiClient else { return }
        async let cfgTask = try? client.fetchServerComputerConfig()
        async let mcpTask = try? client.fetchMCPServers()
        if let cfg = await cfgTask {
            serverComputerConfig = cfg
        }
        if let servers = await mcpTask {
            mcpServers = servers
        }
    }

    /// OpenMausBot 服务端已配置的原生命名浏览器资料（轨道一）。
    var browserProfiles: [WireBrowserProfile] {
        serverComputerConfig?.browserProfiles ?? []
    }

    /// 本机已注册的全部「真实 Chrome 资料驻留」MCP 槽位（轨道二）。
    var chromeHomeServers: [MCPServerSummary] {
        mcpServers.filter(\.isChromeHomeBridge)
    }

    /// 当前共用物理 Mac 桌面的 Bot 数量（超过 1 个时可能互相抢鼠标）。
    var localMacBotsCount: Int {
        bots.filter { $0.computer == "local" }.count
    }

    /// 从现有 Chrome 驻留槽提取本机 Python 命令与脚本绝对路径，用于手机端一键扩建新资料槽。
    var chromeHomeTemplate: (command: String, scriptPath: String)? {
        for srv in chromeHomeServers {
            if let cmd = srv.command, !cmd.isEmpty,
               let scriptPath = srv.chromeHomeScriptPath, !scriptPath.isEmpty {
                return (cmd, scriptPath)
            }
        }
        return nil
    }

    func chromeHomeDisplayLabel(for bot: WireBot) -> String {
        guard let mcpName = bot.chromeHomeMcpName else { return "" }
        if let matched = chromeHomeServers.first(where: { $0.name == mcpName }) {
            return matched.chromeHomeLabel
        }
        if mcpName.hasPrefix("chrome_home_") {
            return String(mcpName.dropFirst("chrome_home_".count))
        }
        return mcpName
    }

    func nativeBrowserProfileName(for bot: WireBot) -> String {
        guard let pid = bot.browserProfile, !pid.isEmpty else { return "默认独立槽" }
        return browserProfiles.first(where: { $0.id == pid })?.name ?? pid
    }

    func computerPlaceShortLabel(for bot: WireBot) -> String {
        if bot.isUsingRealChromeHome && bot.computer != "local" {
            let label = chromeHomeDisplayLabel(for: bot)
            return label.isEmpty ? "Chrome 驻留" : "Chrome · \(label)"
        }
        switch bot.computer {
        case nil: return "自动"
        case "cloud": return bot.cloudBackend == "vps" ? "VPS 云电脑" : "云端桌面"
        case "vm": return "私有桌面"
        case "local": return "这台 Mac"
        case "browser":
            if let pid = bot.browserProfile, !pid.isEmpty {
                return "浏览器 · \(nativeBrowserProfileName(for: bot))"
            }
            return "浏览器"
        case "off": return "关闭"
        default: return bot.computer ?? "自动"
        }
    }

    func updateBotComputer(
        botId: String,
        computer: String? = nil,
        clearComputer: Bool = false,
        cloudBackend: String? = nil,
        browser: Bool? = nil,
        browserProfile: String? = nil,
        clearBrowserProfile: Bool = false,
        mcpServers: [String]? = nil,
        clearMcpServers: Bool = false,
        acknowledgeLocalAuto: Bool? = nil
    ) async throws {
        guard let client = apiClient else { throw OpenMausBotAPIError.unauthorized("尚未连接服务器") }
        if let updated = try await client.patchBotComputer(
            botId: botId,
            computer: computer,
            clearComputer: clearComputer,
            cloudBackend: cloudBackend,
            browser: browser,
            browserProfile: browserProfile,
            clearBrowserProfile: clearBrowserProfile,
            mcpServers: mcpServers,
            clearMcpServers: clearMcpServers,
            acknowledgeLocalAuto: acknowledgeLocalAuto
        ) {
            if let idx = bots.firstIndex(where: { $0.id == updated.id }) {
                bots[idx] = updated
            }
        }
        Haptics.success()
    }

    /// 轨道一：将 Bot 绑定到指定原生多资料浏览器槽（传 `nil` 表示默认独立槽），自动脱离物理 Mac 鼠标。
    func assignBotToNativeBrowserProfile(botId: String, profileId: String?) async throws {
        let cleaned = profileId?.trimmingCharacters(in: .whitespacesAndNewlines)
        try await updateBotComputer(
            botId: botId,
            computer: "browser",
            browser: true,
            browserProfile: (cleaned?.isEmpty == false) ? cleaned : nil,
            clearBrowserProfile: cleaned == nil || cleaned?.isEmpty == true
        )
    }

    /// 轨道二：将 Bot 住进指定「真实 Chrome 资料驻留」MCP 槽位，默认同时关闭物理鼠标控制（`computer: "off"`）。
    func assignBotToChromeHome(
        botId: String,
        mcpServerName: String,
        disablePhysicalMouse: Bool = true
    ) async throws {
        let existingMcps = bots.first(where: { $0.id == botId })?.mcpServers ?? []
        var kept = existingMcps.filter { !$0.hasPrefix("chrome_home_") }
        if !kept.contains(mcpServerName) {
            kept.append(mcpServerName)
        }
        try await updateBotComputer(
            botId: botId,
            computer: disablePhysicalMouse ? "off" : nil,
            mcpServers: kept
        )
    }

    /// 解除 Bot 的真实 Chrome 资料驻留绑定，并按需恢复工作位置（`nil` 切回「自动」）。
    func releaseBotFromChromeHome(botId: String, restoreComputer: String? = nil) async throws {
        let existingMcps = bots.first(where: { $0.id == botId })?.mcpServers ?? []
        let remaining = existingMcps.filter { !$0.hasPrefix("chrome_home_") }
        try await updateBotComputer(
            botId: botId,
            computer: restoreComputer,
            clearComputer: restoreComputer == nil,
            mcpServers: remaining.isEmpty ? nil : remaining,
            clearMcpServers: remaining.isEmpty
        )
    }

    /// 手机端基于本机已有模板快速新增一个新的真实 Chrome 资料驻留槽（自动分配 9321+ 空闲端口）。
    @discardableResult
    func createChromeHomeSlotFromMobile(slotRaw: String, label: String, preferredPort: Int? = nil) async throws -> MCPServerSummary {
        guard let client = apiClient else { throw OpenMausBotAPIError.unauthorized("尚未连接服务器") }
        guard let template = chromeHomeTemplate else {
            throw OpenMausBotAPIError.serverError(
                status: 400,
                message: "请先在 Mac 上双击仓库中的 scripts/start-chrome-bot-homes.command 初始化首个 Chrome 资料槽，之后即可在手机端直接新增槽位。"
            )
        }
        let cleanLabel = label.trimmingCharacters(in: .whitespacesAndNewlines)
        let allowedChars = CharacterSet(charactersIn: "abcdefghijklmnopqrstuvwxyz0123456789_-")
        let lowered = slotRaw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let filteredScalars: [Character] = lowered.unicodeScalars.map {
            allowedChars.contains($0) ? Character($0) : Character("_")
        }
        var slotId = String(filteredScalars).trimmingCharacters(in: CharacterSet(charactersIn: "_-"))
        if slotId.isEmpty {
            slotId = "slot_\(Int(Date().timeIntervalSince1970) % 100000)"
        }
        if let first = slotId.first, !first.isLetter && !first.isNumber {
            slotId = "s\(slotId)"
        }
        slotId = String(slotId.prefix(20))

        let mcpName = "chrome_home_\(slotId)"
        let usedPorts = Set(chromeHomeServers.compactMap(\.chromeHomePort))
        let chosenPort: Int
        if let preferredPort, preferredPort >= 1024, preferredPort <= 65535, !usedPorts.contains(preferredPort) {
            chosenPort = preferredPort
        } else {
            chosenPort = (9321...9399).first(where: { !usedPorts.contains($0) }) ?? 9321
        }

        let displayLabel = cleanLabel.isEmpty ? slotId : cleanLabel
        let args = [
            template.scriptPath,
            "--slot", slotId,
            "--port", "\(chosenPort)",
            "--label", displayLabel,
        ]
        let updated = try await client.createMCPServer(name: mcpName, command: template.command, args: args, enabled: true)
        mcpServers = updated
        Haptics.success()
        if let created = updated.first(where: { $0.name == mcpName }) {
            return created
        }
        return MCPServerSummary(name: mcpName, command: template.command, args: args, enabled: true)
    }

    func deleteChromeHomeSlot(name: String) async throws {
        guard let client = apiClient else { throw OpenMausBotAPIError.unauthorized("尚未连接服务器") }
        let updated = try await client.deleteMCPServer(name: name)
        mcpServers = updated
        Haptics.light()
    }

    func fetchBotComputerStatus(botId: String, threadId: String) async throws -> BotComputerStatus {
        guard let client = apiClient else { throw OpenMausBotAPIError.unauthorized("尚未连接服务器") }
        return try await client.fetchBotComputerStatus(botId: botId, threadId: threadId)
    }

    func fetchBotLocalVmStatus(botId: String, threadId: String) async throws -> LocalVmStatus {
        guard let client = apiClient else { throw OpenMausBotAPIError.unauthorized("尚未连接服务器") }
        return try await client.fetchBotLocalVmStatus(botId: botId, threadId: threadId)
    }

    func fetchBotComputerControl(botId: String, threadId: String) async throws -> BotComputerControlSnapshot {
        guard let client = apiClient else { throw OpenMausBotAPIError.unauthorized("尚未连接服务器") }
        return try await client.fetchBotComputerControl(botId: botId, threadId: threadId)
    }

    func setBotComputerControl(
        botId: String,
        threadId: String,
        action: String,
        controlLeaseId: String? = nil,
        target: String? = nil
    ) async throws -> BotComputerControlSnapshot {
        guard let client = apiClient else { throw OpenMausBotAPIError.unauthorized("尚未连接服务器") }
        return try await client.postBotComputerControl(
            botId: botId,
            threadId: threadId,
            action: action,
            controlLeaseId: controlLeaseId,
            target: target
        )
    }

    func captureBotComputerScreenshot(botId: String, threadId: String) async throws -> UIImage? {
        guard let client = apiClient else { throw OpenMausBotAPIError.unauthorized("尚未连接服务器") }
        let res = try await client.captureBotComputerScreenshot(botId: botId, threadId: threadId)
        guard let raw = res.png, !raw.isEmpty else { return nil }
        return decodeBase64Image(raw)
    }

    func captureBotLocalVmScreenshot(botId: String, threadId: String) async throws -> UIImage? {
        guard let client = apiClient else { throw OpenMausBotAPIError.unauthorized("尚未连接服务器") }
        let res = try await client.captureBotLocalVmScreenshot(botId: botId, threadId: threadId)
        guard let raw = res.image, !raw.isEmpty else { return nil }
        return decodeBase64Image(raw)
    }

    func runBotComputerAction(botId: String, action: String) async throws -> BotComputerStatus {
        guard let client = apiClient else { throw OpenMausBotAPIError.unauthorized("尚未连接服务器") }
        return try await client.runBotComputerAction(botId: botId, action: action)
    }

    func joinBotComputerURL(botId: String, threadId: String) async throws -> URL? {
        guard let client = apiClient else { throw OpenMausBotAPIError.unauthorized("尚未连接服务器") }
        let res = try await client.joinBotComputer(botId: botId, threadId: threadId)
        guard let raw = res.joinUrl, !raw.isEmpty else { return nil }
        return await client.resolveAbsoluteURL(raw)
    }

    func runBotLocalVmAction(botId: String, action: String, sharedMode: Bool) async throws -> LocalVmStatus {
        guard let client = apiClient else { throw OpenMausBotAPIError.unauthorized("尚未连接服务器") }
        return try await client.runBotLocalVmAction(botId: botId, action: action, sharedMode: sharedMode)
    }

    func fetchBotComputersOverview() async throws -> BotComputersPayload {
        guard let client = apiClient else { throw OpenMausBotAPIError.unauthorized("尚未连接服务器") }
        return try await client.fetchBotComputersOverview()
    }

    func fetchManagedBoats() async throws -> ManagedBoatsPayload {
        guard let client = apiClient else { throw OpenMausBotAPIError.unauthorized("尚未连接服务器") }
        return try await client.fetchManagedBoats()
    }

    func sleepManagedBoat(boxId: String) async throws {
        guard let client = apiClient else { throw OpenMausBotAPIError.unauthorized("尚未连接服务器") }
        try await client.sleepManagedBoat(boxId: boxId)
        Haptics.success()
    }

    func fetchManagedVps() async throws -> ManagedVpsPayload {
        guard let client = apiClient else { throw OpenMausBotAPIError.unauthorized("尚未连接服务器") }
        return try await client.fetchManagedVps()
    }

    func fetchLocalVmInventory() async throws -> LocalVmInventoryPayload {
        guard let client = apiClient else { throw OpenMausBotAPIError.unauthorized("尚未连接服务器") }
        return try await client.fetchLocalVmInventory()
    }

    func joinBotLocalVmURL(botId: String, threadId: String, controlLeaseId: String) async throws -> URL? {
        guard let client = apiClient else { throw OpenMausBotAPIError.unauthorized("尚未连接服务器") }
        let res = try await client.joinBotLocalVm(botId: botId, threadId: threadId, controlLeaseId: controlLeaseId)
        guard let raw = res.joinUrl, !raw.isEmpty else { return nil }
        return await client.resolveAbsoluteURL(raw)
    }

    func captureHostScreen(maxWidth: Int = 1280, quality: Int = 68) async throws -> UIImage? {
        guard let client = apiClient else { throw OpenMausBotAPIError.unauthorized("尚未连接服务器") }
        let res = try await client.fetchHostScreen(
            customBaseURL: hostScreenUrl.isEmpty ? nil : hostScreenUrl,
            customToken: hostScreenToken.isEmpty ? nil : hostScreenToken,
            maxWidth: maxWidth,
            quality: quality
        )
        guard let raw = res.png, !raw.isEmpty else { return nil }
        return decodeBase64Image(raw)
    }

    func openBrowserLiveStream(botId: String, threadId: String?, width: Int = 1080, height: Int = 720) async -> AsyncThrowingStream<BrowserLiveEvent, Error>? {
        guard let client = apiClient else { return nil }
        return await client.openBrowserLiveStream(botId: botId, threadId: threadId, width: width, height: height)
    }

    func sendBrowserAction(botId: String, threadId: String?, body: [String: Any]) async throws {
        guard let client = apiClient else { throw OpenMausBotAPIError.unauthorized("尚未连接服务器") }
        try await client.postBrowserAction(botId: botId, threadId: threadId, body: body)
    }

    func screenMessageImagePath(threadId: String, messageId: String) -> String {
        let safeTid = threadId.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? threadId
        let safeMid = messageId.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? messageId
        return "/api/threads/\(safeTid)/messages/\(safeMid)/image"
    }

    func latestScreenMessage(for threadId: String) -> WireMessage? {
        messagesByThread[threadId]?.last(where: { $0.kind == "screen" && ($0.hasImage == true || !($0.png?.isEmpty ?? true)) })
    }

    func cachedOrDecodeBase64Image(cacheKey: String, raw: String) -> UIImage? {
        let key = cacheKey as NSString
        if let hit = inlineBase64ImageCache.object(forKey: key) {
            return hit
        }
        guard let img = decodeBase64Image(raw) else { return nil }
        inlineBase64ImageCache.setObject(img, forKey: key)
        return img
    }

    func decodeBase64Image(_ raw: String) -> UIImage? {
        let pure: String
        if let comma = raw.firstIndex(of: ","), raw.hasPrefix("data:") {
            pure = String(raw[raw.index(after: comma)...])
        } else {
            pure = raw
        }
        guard let data = Data(base64Encoded: pure, options: .ignoreUnknownCharacters) else { return nil }
        return UIImage(data: data)
    }

    // MARK: - 带鉴权图片缓存与语音朗读

    func cachedImage(for path: String) -> UIImage? {
        imageCache.object(forKey: path as NSString)
    }

    func loadImage(path: String) async -> UIImage? {
        if let cached = imageCache.object(forKey: path as NSString) {
            return cached
        }
        if let existingTask = inFlightImages[path] {
            return await existingTask.value
        }
        guard let client = apiClient else { return nil }
        let task = Task<UIImage?, Never> {
            defer { Task { @MainActor in self.inFlightImages.removeValue(forKey: path) } }
            guard let data = try? await client.fetchAuthenticatedData(pathOrURL: path),
                  let image = UIImage(data: data) else {
                return nil
            }
            await MainActor.run {
                self.imageCache.setObject(image, forKey: path as NSString)
            }
            return image
        }
        inFlightImages[path] = task
        return await task.value
    }

    func toggleSpeak(messageId: String, text: String, botId: String? = nil, voiceId: String? = nil) async {
        if speakingMessageId == messageId {
            audioPlayer?.stop()
            audioPlayer = nil
            speakingMessageId = nil
            return
        }
        guard let client = apiClient else { return }
        speakingMessageId = messageId
        do {
            let data = try await client.speakText(text: text, botId: botId, voiceId: voiceId)
            try playAudioData(data, tag: messageId)
        } catch {
            speakingMessageId = nil
            bannerError = "语音朗读暂不可用：\(error.localizedDescription)"
        }
    }

    func playAttachmentAudio(path: String, messageId: String) async {
        if speakingMessageId == messageId {
            audioPlayer?.stop()
            audioPlayer = nil
            speakingMessageId = nil
            return
        }
        guard let client = apiClient else { return }
        speakingMessageId = messageId
        do {
            let data = try await client.fetchAuthenticatedData(pathOrURL: path)
            try playAudioData(data, tag: messageId)
        } catch {
            speakingMessageId = nil
            bannerError = "语音播放失败"
        }
    }

    private func playAudioData(_ data: Data, tag: String) throws {
        let session = AVAudioSession.sharedInstance()
        try? session.setCategory(.playback, mode: .spokenAudio)
        try? session.setActive(true)
        let player = try AVAudioPlayer(data: data)
        audioPlayer = player
        player.play()
        let duration = player.duration
        Task { [weak self] in
            try? await Task.sleep(nanoseconds: UInt64((duration + 0.25) * 1_000_000_000))
            await MainActor.run {
                if self?.speakingMessageId == tag && self?.audioPlayer?.isPlaying != true {
                    self?.speakingMessageId = nil
                }
            }
        }
    }

    // MARK: - 内部消息列表合并与队列辅助

    private func enqueuePending(_ item: PendingQueuedMessage) {
        var list = pendingQueuedByThread[item.threadId] ?? []
        if !list.contains(where: { $0.queueId == item.queueId }) {
            list.append(item)
            pendingQueuedByThread[item.threadId] = list
        }
    }

    private func setPendingQueuedState(threadId: String, queueId: String, steering: Bool, hint: String?) {
        guard var list = pendingQueuedByThread[threadId],
              let idx = list.firstIndex(where: { $0.queueId == queueId }) else { return }
        list[idx].steering = steering
        list[idx].hint = hint
        pendingQueuedByThread[threadId] = list
    }

    private func removePendingQueued(threadId: String, queueIds: Set<String>) {
        guard var list = pendingQueuedByThread[threadId] else { return }
        list.removeAll { queueIds.contains($0.queueId) }
        if list.isEmpty {
            pendingQueuedByThread.removeValue(forKey: threadId)
        } else {
            pendingQueuedByThread[threadId] = list
        }
    }

    private func consumePendingQueuedIfMatched(threadId: String, message: WireMessage) {
        guard var list = pendingQueuedByThread[threadId], !list.isEmpty else { return }
        list.removeAll { item in
            if let qid = message.queueId, qid == item.queueId { return true }
            if let sid = message.sendId, let itemSid = item.sendId, sid == itemSid { return true }
            return false
        }
        if list.isEmpty {
            pendingQueuedByThread.removeValue(forKey: threadId)
        } else {
            pendingQueuedByThread[threadId] = list
        }
    }

    private func mergeTranscript(threadId: String, incoming: [WireMessage], hasMore: Bool?) {
        let existing = messagesByThread[threadId] ?? []
        let incomingSendIds = Set(incoming.compactMap(\.sendId))
        let incomingQueueIds = Set(incoming.compactMap(\.queueId))

        // 自动清理已被服务端落盘入流的待发队列消息
        if var queuedList = pendingQueuedByThread[threadId], !queuedList.isEmpty {
            queuedList.removeAll { item in
                incomingQueueIds.contains(item.queueId) || (item.sendId.map { incomingSendIds.contains($0) } ?? false)
            }
            if queuedList.isEmpty {
                pendingQueuedByThread.removeValue(forKey: threadId)
            } else {
                pendingQueuedByThread[threadId] = queuedList
            }
        }

        let queuedSendIds = Set((pendingQueuedByThread[threadId] ?? []).compactMap(\.sendId))
        // 保留尚未落盘且未转入队列的在途乐观消息，避免 SSE 刷新瞬间把刚发的消息吞掉
        let stillInFlightOptimistic = existing.filter { msg in
            guard msg.isOptimistic else { return false }
            if let sid = msg.sendId {
                return !incomingSendIds.contains(sid) && !queuedSendIds.contains(sid)
            }
            return true
        }

        var merged: [WireMessage]
        if !existing.isEmpty,
           !incoming.isEmpty,
           let firstIncomingId = incoming.first?.id,
           let overlapIdx = existing.firstIndex(where: { $0.id == firstIncomingId }),
           overlapIdx > 0 {
            // 保留用户此前上拉加载的更早历史，再用最新尾部刷新重叠段
            let olderPrefix = Array(existing[..<overlapIdx]).filter { !$0.isOptimistic }
            let incomingIds = Set(incoming.map(\.id))
            let dedupedPrefix = olderPrefix.filter { !incomingIds.contains($0.id) }
            merged = dedupedPrefix + incoming
        } else {
            merged = incoming
            if let hasMore {
                hasMoreByThread[threadId] = hasMore
            }
        }
        if !stillInFlightOptimistic.isEmpty {
            merged.append(contentsOf: stillInFlightOptimistic)
        }
        if merged != existing {
            messagesByThread[threadId] = merged
            bumpThreadRevision(threadId)
        }
    }

    private func appendOrReplaceMessage(threadId: String, message: WireMessage) {
        var list = messagesByThread[threadId] ?? []
        if let idx = list.firstIndex(where: { $0.id == message.id }) {
            if list[idx] == message { return }
            list[idx] = message
        } else if let sendId = message.sendId,
                  let optIdx = list.firstIndex(where: { $0.id == "optimistic-\(sendId)" || ($0.isOptimistic && $0.sendId == sendId) }) {
            list[optIdx] = message
        } else {
            list.append(message)
        }
        messagesByThread[threadId] = list
        bumpThreadRevision(threadId)
    }

    private func removeMessage(threadId: String, id: String) {
        guard var list = messagesByThread[threadId] else { return }
        let oldCount = list.count
        list.removeAll { $0.id == id }
        if list.count != oldCount {
            messagesByThread[threadId] = list
            bumpThreadRevision(threadId)
        }
    }

    // MARK: - 本地服务器配置持久化

    private func loadPersistedProfiles() {
        if let data = UserDefaults.standard.data(forKey: profilesKey),
           let decoded = try? JSONDecoder().decode([ServerProfile].self, from: data) {
            profiles = decoded
        }
        activeProfileId = UserDefaults.standard.string(forKey: activeProfileKey) ?? profiles.first?.id
    }

    private func persistProfiles() {
        if let data = try? JSONEncoder().encode(profiles) {
            UserDefaults.standard.set(data, forKey: profilesKey)
        }
        UserDefaults.standard.set(activeProfileId, forKey: activeProfileKey)
    }
}
