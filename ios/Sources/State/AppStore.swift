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
    var messagesByThread: [String: [WireMessage]] = [:]
    var hasMoreByThread: [String: Bool] = [:]
    var loadingOlderThreads: Set<String> = []
    var liveRevision: Int = 0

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
    private var sseCursor: String?
    private var imageCache = NSCache<NSString, UIImage>()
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
        imageCache.countLimit = 120
        loadPersistedProfiles()
        if let savedAppearance = UserDefaults.standard.string(forKey: appearanceKey),
           let parsed = AppAppearance(rawValue: savedAppearance) {
            appearance = parsed
        }
        preferredHeroBotId = UserDefaults.standard.string(forKey: heroBotKey)
        if let savedShapes = UserDefaults.standard.dictionary(forKey: localShapesKey) as? [String: String] {
            localMascotShapes = savedShapes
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

    private func scheduleLiveFlush() {
        guard liveFlushTask == nil else { return }
        liveFlushTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 50_000_000) // 50ms 合并节流，120Hz 顺滑不掉帧
            await MainActor.run {
                self?.liveFlushTask = nil
                self?.liveRevision += 1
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
        hasMoreByThread = [:]
        liveEngine.reset()
        connectionState = .disconnected
    }

    func clearImageCache() {
        imageCache.removeAllObjects()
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
        if apiClient == nil {
            await connect(profile: profile, token: token)
        } else {
            startEventStreamLoop()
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
                    let stream = await client.openEventStream(since: self.sseCursor)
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
            liveRevision += 1

        case .messagePatch(let threadId, let message):
            appendOrReplaceMessage(threadId: threadId, message: message)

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
                scheduleLiveFlush()
            } else {
                if event.type == "turn.completed" || event.type == "runtime.error" || event.type == "session.exited" {
                    pendingThinkingThreads.remove(event.threadId)
                }
                liveRevision += 1
            }

        case .unknown:
            break
        }
    }

    // MARK: - 聊天读写、并发流式视图与分页

    func displayedMessages(for target: ChatTarget) -> [WireMessage] {
        _ = liveRevision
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
        let saved = messagesByThread[threadId] ?? []
        let live = liveEngine.liveMessages(for: threadId, transcript: saved, speakerResolver: speakerResolver)
        return saved + live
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
                        self.liveRevision += 1
                        return
                    }
                }
            }
        }
    }

    func loadOlderMessages(threadId: String) async {
        guard let client = apiClient,
              hasMoreByThread[threadId] == true,
              !loadingOlderThreads.contains(threadId),
              let oldestId = messagesByThread[threadId]?.first?.id else {
            return
        }
        loadingOlderThreads.insert(threadId)
        defer { loadingOlderThreads.remove(threadId) }
        do {
            let page = try await client.fetchThreadMessages(threadId: threadId, before: oldestId, limit: 40)
            let existing = messagesByThread[threadId] ?? []
            let existingIds = Set(existing.map(\.id))
            let prepended = page.messages.filter { !existingIds.contains($0.id) }
            messagesByThread[threadId] = prepended + existing
            hasMoreByThread[threadId] = page.hasMore ?? false
        } catch {
            bannerError = error.localizedDescription
        }
    }

    func sendMessage(
        to target: ChatTarget,
        text: String,
        attachments: [ParsedInlineAttachment] = [],
        replyToId: String? = nil,
        mentions: [String]? = nil
    ) async {
        guard let client = apiClient else { return }
        let fullText = AttachmentMarkup.compose(text: text, attachments: attachments)
        guard !fullText.isEmpty else { return }

        let sendId = UUID().uuidString
        let nowMs = Date().timeIntervalSince1970 * 1000
        Haptics.light()

        switch target {
        case .bot(let botId):
            guard let bot = bots.first(where: { $0.id == botId }) else { return }
            let threadId = bot.threadId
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
                let receipt = try await client.sendBotMessage(
                    botId: botId,
                    threadId: threadId,
                    text: fullText,
                    sendId: sendId,
                    replyToId: replyToId,
                    followUp: bot.isWorking ? "steer" : nil
                )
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
                bannerError = error.localizedDescription
                Haptics.warning()
            }

        case .group(let groupId):
            guard let group = groups.first(where: { $0.id == groupId }) else { return }
            let threadId = group.threadId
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
                let receipt = try await client.sendGroupMessage(
                    groupId: groupId,
                    threadId: threadId,
                    text: fullText,
                    sendId: sendId,
                    replyToId: replyToId,
                    mentions: mentions?.isEmpty == false ? mentions : nil
                )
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
                bannerError = error.localizedDescription
                Haptics.warning()
            }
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
                liveRevision += 1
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
                liveRevision += 1
                try await client.interruptBot(botId: botId, threadId: bot.threadId)
            case .group(let groupId):
                guard let group = groups.first(where: { $0.id == groupId }) else { return }
                pendingThinkingThreads.remove(group.threadId)
                liveEngine.stop(threadId: group.threadId)
                liveRevision += 1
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

    // MARK: - 带鉴权图片缓存与语音朗读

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
        messagesByThread[threadId] = merged
    }

    private func appendOrReplaceMessage(threadId: String, message: WireMessage) {
        var list = messagesByThread[threadId] ?? []
        if let idx = list.firstIndex(where: { $0.id == message.id }) {
            list[idx] = message
        } else if let sendId = message.sendId,
                  let optIdx = list.firstIndex(where: { $0.id == "optimistic-\(sendId)" || ($0.isOptimistic && $0.sendId == sendId) }) {
            list[optIdx] = message
        } else {
            list.append(message)
        }
        messagesByThread[threadId] = list
    }

    private func removeMessage(threadId: String, id: String) {
        messagesByThread[threadId]?.removeAll { $0.id == id }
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
