import Foundation

public enum OpenMausBotAPIError: LocalizedError, Sendable {
    case invalidURL
    case unauthorized(String)
    case serverError(status: Int, message: String)
    case network(String)
    case decoding(String)

    public var errorDescription: String? {
        switch self {
        case .invalidURL:
            return "服务器地址格式无效"
        case .unauthorized(let message):
            return message.isEmpty ? "登录状态已失效，请重新配对" : message
        case .serverError(let status, let message):
            return message.isEmpty ? "服务端返回错误（HTTP \(status)）" : message
        case .network(let message):
            return "网络请求失败：\(message)"
        case .decoding(let message):
            return "数据解析失败：\(message)"
        }
    }
}

public struct GroupPatchPayload: Encodable, Sendable {
    public var name: String?
    public var description: String?
    public var bulletin: String?
    public var avatarUrl: String?
    public var clearAvatarUrl: Bool
    public var defaultResponder: GroupDefaultResponder?

    public init(
        name: String? = nil,
        description: String? = nil,
        bulletin: String? = nil,
        avatarUrl: String? = nil,
        clearAvatarUrl: Bool = false,
        defaultResponder: GroupDefaultResponder? = nil
    ) {
        self.name = name
        self.description = description
        self.bulletin = bulletin
        self.avatarUrl = avatarUrl
        self.clearAvatarUrl = clearAvatarUrl
        self.defaultResponder = defaultResponder
    }

    private enum CodingKeys: String, CodingKey {
        case name, description, bulletin, avatarUrl, defaultResponder
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        if let name { try container.encode(name, forKey: .name) }
        if let description { try container.encode(description, forKey: .description) }
        if let bulletin { try container.encode(bulletin, forKey: .bulletin) }
        if clearAvatarUrl {
            try container.encodeNil(forKey: .avatarUrl)
        } else if let avatarUrl {
            try container.encode(avatarUrl, forKey: .avatarUrl)
        }
        if let defaultResponder { try container.encode(defaultResponder, forKey: .defaultResponder) }
    }
}

public struct SSEFrameEnvelope: Sendable {
    public let id: String?
    public let frame: ServerFrame
}

/// 纯 Swift 强类型网络层，负责配对、REST 调用、附件二进制上传与 SSE 长连接实时订阅。
public actor APIClient {
    private var baseURL: URL
    private var token: String?
    private let session: URLSession
    private let streamSession: URLSession
    private let decoder: JSONDecoder
    private let encoder: JSONEncoder

    public init(baseURL: URL, token: String? = nil, session: URLSession? = nil) {
        self.baseURL = baseURL
        self.token = token
        if let session {
            self.session = session
            self.streamSession = session
        } else {
            let apiCfg = URLSessionConfiguration.default
            apiCfg.httpMaximumConnectionsPerHost = 6
            apiCfg.requestCachePolicy = .reloadIgnoringLocalCacheData
            apiCfg.timeoutIntervalForRequest = 30
            apiCfg.waitsForConnectivity = false
            self.session = URLSession(configuration: apiCfg)

            let sseCfg = URLSessionConfiguration.ephemeral
            sseCfg.timeoutIntervalForRequest = TimeInterval.infinity
            sseCfg.timeoutIntervalForResource = TimeInterval.infinity
            sseCfg.requestCachePolicy = .reloadIgnoringLocalCacheData
            sseCfg.waitsForConnectivity = false
            self.streamSession = URLSession(configuration: sseCfg)
        }
        self.decoder = JSONDecoder()
        self.encoder = JSONEncoder()
    }

    public func updateCredentials(baseURL: URL, token: String?) {
        self.baseURL = baseURL
        self.token = token
    }

    public func currentBaseURL() -> URL {
        baseURL
    }

    public func currentToken() -> String? {
        token
    }

    // MARK: - 配对与会话校验

    public func pair(code: String, deviceName: String, attemptId: String = UUID().uuidString) async throws -> PairResponse {
        struct Body: Encodable {
            let credential: String
            let code: String
            let deviceName: String
            let pairRequestId: String
        }
        let response: PairResponse = try await request(
            method: "POST",
            path: "/api/pair",
            body: Body(credential: code, code: code, deviceName: deviceName, pairRequestId: attemptId),
            authenticated: false
        )
        self.token = response.token
        return response
    }

    public func checkSession() async throws -> AuthSessionInfo {
        try await request(method: "GET", path: "/api/auth/session")
    }

    public func checkHealth() async -> Bool {
        guard let url = buildURL(path: "/api/health") else { return false }
        var req = URLRequest(url: url)
        req.timeoutInterval = 4
        do {
            let (_, response) = try await session.data(for: req)
            return (response as? HTTPURLResponse)?.statusCode == 200
        } catch {
            return false
        }
    }

    public func measureHealthRTT() async -> Int? {
        guard let url = buildURL(path: "/api/health") else { return nil }
        var req = URLRequest(url: url)
        req.timeoutInterval = 4
        let start = Date()
        do {
            let (_, response) = try await session.data(for: req)
            guard (response as? HTTPURLResponse)?.statusCode == 200 else { return nil }
            return max(1, Int(Date().timeIntervalSince(start) * 1000))
        } catch {
            return nil
        }
    }

    /// 并发竞速探测全部候选端点（局域网 / Tailscale / 公网域名），谁最先返回 HTTP 200 就立刻采用谁，大幅降低寝室/居家网络 RTT。
    public static func selectReachableURL(from candidates: [URL], session: URLSession = .shared) async -> URL? {
        guard !candidates.isEmpty else { return nil }
        if candidates.count == 1 { return candidates[0] }

        return await withTaskGroup(of: URL?.self) { group in
            for candidate in candidates {
                group.addTask {
                    guard var comps = URLComponents(url: candidate, resolvingAgainstBaseURL: false) else { return nil }
                    comps.path = "/api/health"
                    guard let healthURL = comps.url else { return nil }
                    var req = URLRequest(url: healthURL)
                    req.timeoutInterval = 3.5
                    req.cachePolicy = .reloadIgnoringLocalCacheData
                    if let (_, res) = try? await session.data(for: req),
                       (res as? HTTPURLResponse)?.statusCode == 200 {
                        return candidate
                    }
                    return nil
                }
            }
            for await winner in group {
                if let winner {
                    group.cancelAll()
                    return winner
                }
            }
            return candidates.first
        }
    }

    // MARK: - 列表与历史消息

    public func fetchBotsAndGroups(messagesLimit: Int = 40, tail: Int = 1) async throws -> BotsResponse {
        try await request(
            method: "GET",
            path: "/api/bots",
            query: [
                URLQueryItem(name: "messages", value: "\(messagesLimit)"),
                URLQueryItem(name: "tail", value: "\(tail)"),
            ]
        )
    }

    public func fetchThreadMessages(threadId: String, before: String? = nil, limit: Int = 40) async throws -> MessagePageResponse {
        var query = [URLQueryItem(name: "limit", value: "\(limit)")]
        if let before {
            query.append(URLQueryItem(name: "before", value: before))
        }
        return try await request(
            method: "GET",
            path: "/api/threads/\(threadId)/messages",
            query: query
        )
    }

    // MARK: - 发送消息、中断、已读

    public func sendBotMessage(
        botId: String,
        threadId: String,
        text: String,
        sendId: String,
        replyToId: String? = nil,
        followUp: String? = nil
    ) async throws -> SendMessageReceipt {
        struct Body: Encodable {
            let text: String
            let threadId: String
            let sendId: String
            let replyToId: String?
            let followUp: String?
        }
        return try await request(
            method: "POST",
            path: "/api/bots/\(botId)/messages",
            body: Body(text: text, threadId: threadId, sendId: sendId, replyToId: replyToId, followUp: followUp)
        )
    }

    public func sendGroupMessage(
        groupId: String,
        threadId: String,
        text: String,
        sendId: String,
        replyToId: String? = nil,
        mentions: [String]? = nil
    ) async throws -> SendMessageReceipt {
        struct Body: Encodable {
            let text: String
            let threadId: String
            let sendId: String
            let mode: String
            let replyToId: String?
            let mentions: [String]?
        }
        return try await request(
            method: "POST",
            path: "/api/groups/\(groupId)/messages",
            body: Body(text: text, threadId: threadId, sendId: sendId, mode: "chat", replyToId: replyToId, mentions: mentions)
        )
    }

    /// 把排队中的群聊补充消息直接插入当前正在说话的 Bot 回合（对齐桌面端 `steerGroupQueued`）。
    public func steerGroupQueued(
        groupId: String,
        queueId: String,
        threadId: String
    ) async throws -> SteerQueueReceipt {
        struct Body: Encodable { let threadId: String }
        return try await request(
            method: "POST",
            path: "/api/groups/\(groupId)/queue/\(queueId)/steer",
            body: Body(threadId: threadId)
        )
    }

    /// 取消一条排队中的群聊补充消息。
    public func cancelGroupQueued(groupId: String, queueId: String) async throws {
        let _: EmptyResponse = try await request(
            method: "DELETE",
            path: "/api/groups/\(groupId)/queue/\(queueId)"
        )
    }

    /// 把排队中的单聊补充消息直接插入当前正在运行的回合。
    public func steerBotQueued(
        botId: String,
        queueId: String,
        threadId: String
    ) async throws -> SteerQueueReceipt {
        struct Body: Encodable { let threadId: String }
        return try await request(
            method: "POST",
            path: "/api/bots/\(botId)/queue/\(queueId)/steer",
            body: Body(threadId: threadId)
        )
    }

    /// 取消一条排队中的单聊补充消息。
    public func cancelBotQueued(botId: String, queueId: String, threadId: String) async throws {
        struct Body: Encodable { let threadId: String }
        let _: EmptyResponse = try await request(
            method: "DELETE",
            path: "/api/bots/\(botId)/queue/\(queueId)",
            body: Body(threadId: threadId)
        )
    }

    public func interruptBot(botId: String, threadId: String, stopId: String = UUID().uuidString) async throws {
        struct Body: Encodable { let threadId: String; let stopId: String }
        let _: EmptyResponse = try await request(
            method: "POST",
            path: "/api/bots/\(botId)/interrupt",
            body: Body(threadId: threadId, stopId: stopId)
        )
    }

    public func interruptGroup(groupId: String, threadId: String, stopId: String = UUID().uuidString) async throws {
        struct Body: Encodable { let threadId: String; let stopId: String }
        let _: EmptyResponse = try await request(
            method: "POST",
            path: "/api/groups/\(groupId)/interrupt",
            body: Body(threadId: threadId, stopId: stopId)
        )
    }

    public func markBotRead(botId: String, threadId: String) async throws {
        struct Body: Encodable { let threadId: String }
        let _: EmptyResponse = try await request(
            method: "POST",
            path: "/api/bots/\(botId)/read",
            body: Body(threadId: threadId)
        )
    }

    public func markGroupRead(groupId: String, threadId: String) async throws {
        struct Body: Encodable { let threadId: String }
        let _: EmptyResponse = try await request(
            method: "POST",
            path: "/api/groups/\(groupId)/read",
            body: Body(threadId: threadId)
        )
    }

    // MARK: - 审批卡片、表情回应与群设置

    public func respondToRequest(
        threadId: String,
        requestId: String,
        behavior: String, // "allow" | "deny" | "answer"
        message: String? = nil,
        always: Bool = false
    ) async throws {
        struct Body: Encodable {
            let requestId: String
            let behavior: String
            let message: String?
            let always: Bool
        }
        let _: EmptyResponse = try await request(
            method: "POST",
            path: "/api/threads/\(threadId)/respond",
            body: Body(requestId: requestId, behavior: behavior, message: message, always: always)
        )
    }

    public func toggleReaction(threadId: String, messageId: String, emoji: String, on: Bool? = nil) async throws {
        struct Body: Encodable { let emoji: String; let on: Bool? }
        let _: EmptyResponse = try await request(
            method: "POST",
            path: "/api/threads/\(threadId)/messages/\(messageId)/reactions",
            body: Body(emoji: emoji, on: on)
        )
    }

    public func patchGroup(groupId: String, patch: GroupPatchPayload) async throws -> WireGroup? {
        let res: GroupUpdateResponse = try await request(
            method: "PATCH",
            path: "/api/groups/\(groupId)",
            body: patch
        )
        return res.group
    }

    public func createGroup(
        name: String,
        memberIds: [String],
        avatarUrl: String? = nil,
        defaultResponder: GroupDefaultResponder = .everyone
    ) async throws -> WireGroup? {
        struct Setup: Encodable {
            let bulletin: String
            let defaultResponder: GroupDefaultResponder
        }
        struct Body: Encodable {
            let name: String
            let memberIds: [String]
            let avatarUrl: String?
            let setup: Setup
        }
        let res: GroupUpdateResponse = try await request(
            method: "POST",
            path: "/api/groups",
            body: Body(
                name: name,
                memberIds: memberIds,
                avatarUrl: avatarUrl,
                setup: Setup(bulletin: "", defaultResponder: defaultResponder)
            )
        )
        return res.group
    }

    public func switchGroupTask(groupId: String, threadId: String) async throws -> WireGroup? {
        let res: GroupUpdateResponse = try await request(
            method: "POST",
            path: "/api/groups/\(groupId)/tasks/\(threadId)",
            query: [URLQueryItem(name: "messages", value: "40")]
        )
        return res.group
    }

    @discardableResult
    public func setGroupHold(groupId: String, botId: String, held: Bool) async throws -> WireGroup? {
        struct Body: Encodable {
            let botId: String
            let held: Bool
        }
        let res: GroupUpdateResponse = try await request(
            method: "POST",
            path: "/api/groups/\(groupId)/holds",
            body: Body(botId: botId, held: held)
        )
        return res.group
    }

    // MARK: - 创建与更新 Bot（含造型、颜色与置顶）

    public func createBot(
        name: String,
        color: MausColor,
        mascotBody: String? = nil,
        mascotBodyColor: String? = nil,
        mascotFaceColor: String? = nil,
        section: String? = nil
    ) async throws -> WireBot {
        struct Body: Encodable {
            let name: String
            let color: String
            let mascotBody: String?
            let mascotBodyColor: String?
            let mascotFaceColor: String?
            let section: String?
        }
        let res: BotCreateResponse = try await request(
            method: "POST",
            path: "/api/bots",
            body: Body(
                name: name,
                color: color.rawValue,
                mascotBody: mascotBody,
                mascotBodyColor: mascotBodyColor,
                mascotFaceColor: mascotFaceColor,
                section: section
            )
        )
        return res.bot
    }

    public func patchBot(
        botId: String,
        pinned: Bool? = nil,
        name: String? = nil,
        color: MausColor? = nil,
        mascotBody: String? = nil,
        mascotBodyColor: String? = nil
    ) async throws -> WireBot? {
        struct Body: Encodable {
            let pinned: Bool?
            let name: String?
            let color: String?
            let mascotBody: String?
            let mascotBodyColor: String?
        }
        struct Envelope: Decodable {
            let bot: WireBot?
        }
        let res: Envelope = try await request(
            method: "PATCH",
            path: "/api/bots/\(botId)",
            body: Body(
                pinned: pinned,
                name: name,
                color: color?.rawValue,
                mascotBody: mascotBody,
                mascotBodyColor: mascotBodyColor
            )
        )
        return res.bot
    }

    // MARK: - 关联应用（Connectors / 插件 / MCP）

    public func fetchConnectorCatalog() async throws -> ConnectorCatalogResponse {
        try await request(method: "GET", path: "/api/connectors/catalog")
    }

    public func fetchConnectedConnectors(fresh: Bool = false) async throws -> ConnectorConnectedResponse {
        guard let url = buildURL(path: "/api/connectors/connected") else {
            throw OpenMausBotAPIError.invalidURL
        }
        var req = URLRequest(url: url)
        req.httpMethod = "GET"
        req.setValue("application/json", forHTTPHeaderField: "Accept")
        if fresh {
            req.setValue("no-cache", forHTTPHeaderField: "Cache-Control")
        }
        if let token {
            req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        }
        return try await execute(req)
    }

    public func fetchConnectorSuggestions() async throws -> ConnectorSuggestionsResponse {
        try await request(method: "GET", path: "/api/connectors/suggestions")
    }

    public func authorizeConnector(slug: String, alias: String? = nil) async throws -> ConnectorAuthorizeResponse {
        struct Body: Encodable { let alias: String? }
        let safeSlug = slug.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? slug
        return try await request(
            method: "POST",
            path: "/api/connectors/\(safeSlug)/authorize",
            body: Body(alias: alias)
        )
    }

    public func disconnectConnector(slug: String, accountId: String? = nil) async throws {
        let safeSlug = slug.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? slug
        let path: String
        if let accountId, !accountId.isEmpty {
            let safeId = accountId.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? accountId
            path = "/api/connectors/\(safeSlug)/accounts/\(safeId)"
        } else {
            path = "/api/connectors/\(safeSlug)"
        }
        let _: EmptyResponse = try await request(method: "DELETE", path: path)
    }

    public func fetchMCPServers() async throws -> [MCPServerSummary] {
        let res: MCPServersResponse = try await request(method: "GET", path: "/api/mcp/servers")
        return res.servers ?? []
    }

    public func createMCPServer(
        name: String,
        command: String,
        args: [String],
        enabled: Bool = true
    ) async throws -> [MCPServerSummary] {
        struct Body: Encodable {
            let name: String
            let command: String
            let args: [String]
            let enabled: Bool
        }
        let res: MCPServersResponse = try await request(
            method: "POST",
            path: "/api/mcp/servers",
            body: Body(name: name, command: command, args: args, enabled: enabled)
        )
        return res.servers ?? []
    }

    public func deleteMCPServer(name: String) async throws -> [MCPServerSummary] {
        let safeName = name.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? name
        let res: MCPServersResponse = try await request(
            method: "DELETE",
            path: "/api/mcp/servers/\(safeName)"
        )
        return res.servers ?? []
    }

    // MARK: - 引擎实例与切换 Bot 模型 / 思考速度

    public func fetchInstances(fresh: Bool = false) async throws -> [WireInstance] {
        let query = fresh ? [URLQueryItem(name: "fresh", value: "1")] : []
        let res: InstancesResponse = try await request(method: "GET", path: "/api/instances", query: query)
        return res.instances
    }

    public func setBotModel(botId: String, selection: ModelSelection, threadId: String? = nil) async throws -> WireBot? {
        struct Body: Encodable {
            let modelSelection: ModelSelection
            let threadId: String?
        }
        struct Envelope: Decodable {
            let bot: WireBot?
        }
        let res: Envelope = try await request(
            method: "PATCH",
            path: "/api/bots/\(botId)",
            body: Body(modelSelection: selection, threadId: threadId)
        )
        return res.bot
    }

    // MARK: - Bot 屏幕、工作位置与云电脑管理

    public func fetchServerComputerConfig() async throws -> ServerComputerConfig {
        try await request(method: "GET", path: "/api/config")
    }

    /// 修改 Bot 工作位置（`clearComputer = true` 传显式 JSON `null` 切回「自动」）、原生浏览器资料槽与专属 MCP 白名单。
    public func patchBotComputer(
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
    ) async throws -> WireBot? {
        var dict: [String: Any] = [:]
        if clearComputer {
            dict["computer"] = NSNull()
        } else if let computer {
            dict["computer"] = computer
        }
        if let cloudBackend { dict["cloudBackend"] = cloudBackend }
        if let browser { dict["browser"] = browser }
        if clearBrowserProfile {
            dict["browserProfile"] = NSNull()
        } else if let browserProfile {
            dict["browserProfile"] = browserProfile
        }
        if clearMcpServers {
            dict["mcpServers"] = NSNull()
        } else if let mcpServers {
            dict["mcpServers"] = mcpServers
        }
        if let acknowledgeLocalAuto { dict["acknowledgeLocalAuto"] = acknowledgeLocalAuto }

        guard let url = buildURL(path: "/api/bots/\(botId)") else {
            throw OpenMausBotAPIError.invalidURL
        }
        var req = URLRequest(url: url)
        req.httpMethod = "PATCH"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.setValue("application/json", forHTTPHeaderField: "Accept")
        if let token { req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization") }
        req.httpBody = try JSONSerialization.data(withJSONObject: dict)

        struct Envelope: Decodable { let bot: WireBot? }
        let res: Envelope = try await execute(req)
        return res.bot
    }

    public func fetchBotComputerStatus(botId: String, threadId: String) async throws -> BotComputerStatus {
        try await request(
            method: "GET",
            path: "/api/bots/\(botId)/computer",
            query: [URLQueryItem(name: "threadId", value: threadId)]
        )
    }

    public func fetchBotLocalVmStatus(botId: String, threadId: String) async throws -> LocalVmStatus {
        try await request(
            method: "GET",
            path: "/api/bots/\(botId)/local-computer",
            query: [URLQueryItem(name: "threadId", value: threadId)]
        )
    }

    public func fetchBotComputerControl(botId: String, threadId: String) async throws -> BotComputerControlSnapshot {
        try await request(
            method: "GET",
            path: "/api/bots/\(botId)/computer/control",
            query: [URLQueryItem(name: "threadId", value: threadId)]
        )
    }

    public func postBotComputerControl(
        botId: String,
        threadId: String,
        action: String,
        controlLeaseId: String? = nil,
        target: String? = nil
    ) async throws -> BotComputerControlSnapshot {
        struct Body: Encodable {
            let action: String
            let controlLeaseId: String?
            let target: String?
        }
        return try await request(
            method: "POST",
            path: "/api/bots/\(botId)/computer/control",
            query: [URLQueryItem(name: "threadId", value: threadId)],
            body: Body(action: action, controlLeaseId: controlLeaseId, target: target)
        )
    }

    public func captureBotComputerScreenshot(botId: String, threadId: String) async throws -> ComputerScreenshotResponse {
        struct EmptyBody: Encodable {}
        return try await request(
            method: "POST",
            path: "/api/bots/\(botId)/computer/screenshot",
            query: [URLQueryItem(name: "threadId", value: threadId)],
            body: EmptyBody()
        )
    }

    public func captureBotLocalVmScreenshot(botId: String, threadId: String) async throws -> LocalVmScreenshotResponse {
        struct EmptyBody: Encodable {}
        return try await request(
            method: "POST",
            path: "/api/bots/\(botId)/local-computer/screenshot",
            query: [URLQueryItem(name: "threadId", value: threadId)],
            body: EmptyBody()
        )
    }

    public func runBotComputerAction(botId: String, action: String) async throws -> BotComputerStatus {
        struct EmptyBody: Encodable {}
        return try await request(
            method: "POST",
            path: "/api/bots/\(botId)/computer/\(action)",
            body: EmptyBody()
        )
    }

    public func joinBotComputer(botId: String, threadId: String) async throws -> ComputerJoinResponse {
        struct EmptyBody: Encodable {}
        return try await request(
            method: "POST",
            path: "/api/bots/\(botId)/computer/join",
            query: [URLQueryItem(name: "threadId", value: threadId)],
            body: EmptyBody()
        )
    }

    public func runBotLocalVmAction(botId: String, action: String, sharedMode: Bool) async throws -> LocalVmStatus {
        struct EmptyBody: Encodable {}
        let path = (sharedMode && action == "start") ? "/api/local-computer/start" : "/api/bots/\(botId)/local-computer/\(action)"
        return try await request(method: "POST", path: path, body: EmptyBody())
    }

    public func fetchBotComputersOverview() async throws -> BotComputersPayload {
        try await request(method: "GET", path: "/api/computers/bots")
    }

    public func fetchManagedBoats() async throws -> ManagedBoatsPayload {
        try await request(method: "GET", path: "/api/computers/boxes")
    }

    public func sleepManagedBoat(boxId: String) async throws {
        struct EmptyBody: Encodable {}
        let _: EmptyResponse = try await request(
            method: "POST",
            path: "/api/computers/boxes/\(boxId)/sleep",
            body: EmptyBody()
        )
    }

    public func fetchManagedVps() async throws -> ManagedVpsPayload {
        try await request(method: "GET", path: "/api/computers/vps")
    }

    public func fetchLocalVmInventory() async throws -> LocalVmInventoryPayload {
        try await request(method: "GET", path: "/api/local-computer/instances")
    }

    public func joinBotLocalVm(botId: String, threadId: String, controlLeaseId: String) async throws -> ComputerJoinResponse {
        struct EmptyBody: Encodable {}
        return try await request(
            method: "POST",
            path: "/api/bots/\(botId)/local-computer/join",
            query: [
                URLQueryItem(name: "threadId", value: threadId),
                URLQueryItem(name: "controlLeaseId", value: controlLeaseId),
            ],
            body: EmptyBody()
        )
    }

    /// 聊天流内 `kind == "screen"` 截图消息的标准鉴权路径。
    public func screenMessageImagePath(threadId: String, messageId: String) -> String {
        let safeTid = threadId.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? threadId
        let safeMid = messageId.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? messageId
        return "/api/threads/\(safeTid)/messages/\(safeMid)/image"
    }

    /// 拉取「这台 Mac」本机实时桌面画面：优先走用户指定的投屏桥接地址，否则按序尝试主服务端 `/api/host-screen` 与同主机 `:8801/api/host-screen`。
    public func fetchHostScreen(
        customBaseURL: String? = nil,
        customToken: String? = nil,
        maxWidth: Int = 1280,
        quality: Int = 68
    ) async throws -> HostScreenResponse {
        var candidates: [(URL, String?)] = []
        let trimmedCustom = customBaseURL?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let trimmedCustomToken = customToken?.trimmingCharacters(in: .whitespacesAndNewlines)
        let effectiveCustomToken = (trimmedCustomToken?.isEmpty == false) ? trimmedCustomToken : self.token

        if !trimmedCustom.isEmpty, let parsedCustom = normalizedBridgeURL(trimmedCustom) {
            candidates.append((parsedCustom, effectiveCustomToken))
        } else {
            if let primary = buildURL(path: "/api/host-screen") {
                candidates.append((primary, effectiveCustomToken ?? self.token))
            }
            if var comps = URLComponents(url: baseURL, resolvingAgainstBaseURL: false) {
                comps.port = 8801
                comps.path = "/api/host-screen"
                comps.queryItems = nil
                if let sibling = comps.url {
                    candidates.append((sibling, effectiveCustomToken))
                }
            }
        }

        var lastError: Error = OpenMausBotAPIError.serverError(status: 404, message: "尚未开启本机 Mac 桌面投屏服务")
        for (target, authToken) in candidates {
            guard var comps = URLComponents(url: target, resolvingAgainstBaseURL: false) else { continue }
            if comps.path.isEmpty || comps.path == "/" {
                comps.path = "/api/host-screen"
            }
            comps.queryItems = [
                URLQueryItem(name: "maxWidth", value: String(maxWidth)),
                URLQueryItem(name: "quality", value: String(quality)),
                URLQueryItem(name: "format", value: "json"),
            ]
            guard let finalURL = comps.url else { continue }
            var req = URLRequest(url: finalURL)
            req.httpMethod = "GET"
            req.timeoutInterval = 8
            req.setValue("application/json", forHTTPHeaderField: "Accept")
            if let authToken, !authToken.isEmpty {
                req.setValue("Bearer \(authToken)", forHTTPHeaderField: "Authorization")
            }
            do {
                let res: HostScreenResponse = try await execute(req)
                return res
            } catch let err as OpenMausBotAPIError {
                lastError = err
                // 若明确是 403（如 macOS 屏幕录制权限未授权）或用户手动配了地址返回 401，立即透传清晰报错
                if case .unauthorized = err, !trimmedCustom.isEmpty {
                    throw err
                }
                continue
            } catch {
                lastError = error
                continue
            }
        }
        throw lastError
    }

    private func normalizedBridgeURL(_ raw: String) -> URL? {
        let withScheme: String
        if raw.lowercased().hasPrefix("http://") || raw.lowercased().hasPrefix("https://") {
            withScheme = raw
        } else {
            withScheme = "http://\(raw)"
        }
        return URL(string: withScheme.trimmingCharacters(in: CharacterSet(charactersIn: "/")))
    }

    // MARK: - Bot 内置浏览器实时交互流（v1 SSE + Action，原版服务端原生支持）

    public func openBrowserLiveStream(
        botId: String,
        threadId: String?,
        width: Int = 1080,
        height: Int = 720
    ) -> AsyncThrowingStream<BrowserLiveEvent, Error> {
        let currentBase = self.baseURL
        let currentToken = self.token
        let currentSession = self.streamSession

        return AsyncThrowingStream { continuation in
            let task = Task {
                var query = [
                    URLQueryItem(name: "width", value: String(width)),
                    URLQueryItem(name: "height", value: String(height)),
                ]
                if let threadId, !threadId.isEmpty {
                    query.append(URLQueryItem(name: "threadId", value: threadId))
                }
                guard var comps = URLComponents(url: currentBase, resolvingAgainstBaseURL: false) else {
                    continuation.finish(throwing: OpenMausBotAPIError.invalidURL)
                    return
                }
                let safeBot = botId.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? botId
                comps.path = "/api/bots/\(safeBot)/browser/live"
                comps.queryItems = query
                guard let url = comps.url else {
                    continuation.finish(throwing: OpenMausBotAPIError.invalidURL)
                    return
                }

                var req = URLRequest(url: url)
                req.httpMethod = "GET"
                req.timeoutInterval = TimeInterval.infinity
                req.setValue("text/event-stream", forHTTPHeaderField: "Accept")
                req.setValue("no-cache", forHTTPHeaderField: "Cache-Control")
                if let currentToken {
                    req.setValue("Bearer \(currentToken)", forHTTPHeaderField: "Authorization")
                }

                do {
                    let (bytes, response) = try await currentSession.bytes(for: req)
                    guard let http = response as? HTTPURLResponse else {
                        continuation.finish(throwing: OpenMausBotAPIError.network("浏览器实时流未返回有效响应"))
                        return
                    }
                    if http.statusCode == 401 || http.statusCode == 403 {
                        continuation.finish(throwing: OpenMausBotAPIError.unauthorized("会话已过期或未授权"))
                        return
                    }
                    guard (200..<300).contains(http.statusCode) else {
                        var bodyBytes: [UInt8] = []
                        for try await b in bytes {
                            bodyBytes.append(b)
                            if bodyBytes.count > 2048 { break }
                        }
                        let msg = (try? JSONDecoder().decode(ErrorEnvelope.self, from: Data(bodyBytes)).error)
                            ?? "浏览器实时流不可用（HTTP \(http.statusCode)）"
                        continuation.finish(throwing: OpenMausBotAPIError.serverError(status: http.statusCode, message: msg))
                        return
                    }

                    var streamDecoder = SSEByteStreamDecoder()
                    for try await byte in bytes {
                        if Task.isCancelled { break }
                        if let event = streamDecoder.feedByte(byte),
                           let data = event.data.data(using: .utf8),
                           let decoded = BrowserLiveEvent.decode(eventName: event.event, jsonData: data) {
                            continuation.yield(decoded)
                        }
                    }
                    continuation.finish()
                } catch {
                    if Task.isCancelled {
                        continuation.finish()
                    } else {
                        continuation.finish(throwing: error)
                    }
                }
            }
            continuation.onTermination = { _ in
                task.cancel()
            }
        }
    }

    /// 发送内置浏览器交互动作（ack / take / release / back / forward / reload / navigate / input_mouse / input_keyboard / restart）。
    public func postBrowserAction(
        botId: String,
        threadId: String?,
        body: [String: Any]
    ) async throws {
        var query: [URLQueryItem] = []
        if let threadId, !threadId.isEmpty {
            query.append(URLQueryItem(name: "threadId", value: threadId))
        }
        let safeBot = botId.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? botId
        guard let url = buildURL(path: "/api/bots/\(safeBot)/browser/action", query: query) else {
            throw OpenMausBotAPIError.invalidURL
        }
        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.setValue("application/json", forHTTPHeaderField: "Accept")
        if let token { req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization") }
        req.httpBody = try JSONSerialization.data(withJSONObject: body)
        let _: EmptyResponse = try await execute(req)
    }

    public func resolveAbsoluteURL(_ pathOrURL: String) -> URL? {
        if pathOrURL.lowercased().hasPrefix("http://") || pathOrURL.lowercased().hasPrefix("https://") {
            return URL(string: pathOrURL)
        }
        return URL(string: pathOrURL, relativeTo: baseURL)?.absoluteURL
    }

    // MARK: - 附件上传、带鉴权下载与语音合成

    public func uploadImage(data: Data, mime: String, uploadId: String = UUID().uuidString) async throws -> UploadedAttachment {
        guard let url = buildURL(path: "/api/attachments", query: [URLQueryItem(name: "uploadId", value: uploadId)]) else {
            throw OpenMausBotAPIError.invalidURL
        }
        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.setValue(mime, forHTTPHeaderField: "Content-Type")
        if let token { req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization") }
        req.httpBody = data
        return try await execute(req)
    }

    public func uploadFile(data: Data, name: String, mime: String, uploadId: String = UUID().uuidString) async throws -> UploadedAttachment {
        guard let url = buildURL(
            path: "/api/files",
            query: [
                URLQueryItem(name: "uploadId", value: uploadId),
                URLQueryItem(name: "name", value: name),
            ]
        ) else {
            throw OpenMausBotAPIError.invalidURL
        }
        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.setValue(mime, forHTTPHeaderField: "Content-Type")
        if let token { req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization") }
        req.httpBody = data
        return try await execute(req)
    }

    public func fetchAuthenticatedData(pathOrURL: String) async throws -> Data {
        let resolved = UploadedAttachment.httpPath(for: pathOrURL)
        let targetURL: URL
        if resolved.lowercased().hasPrefix("http://") || resolved.lowercased().hasPrefix("https://"),
           let absolute = URL(string: resolved) {
            targetURL = absolute
        } else if let built = buildURL(path: resolved.hasPrefix("/") ? resolved : "/\(resolved)") {
            targetURL = built
        } else {
            throw OpenMausBotAPIError.invalidURL
        }
        var req = URLRequest(url: targetURL)
        req.httpMethod = "GET"
        if let token { req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization") }
        let (data, response) = try await session.data(for: req)
        guard let http = response as? HTTPURLResponse else {
            throw OpenMausBotAPIError.network("无效响应")
        }
        guard (200..<300).contains(http.statusCode) else {
            throw OpenMausBotAPIError.serverError(status: http.statusCode, message: "资源读取失败")
        }
        return data
    }

    public func speakText(text: String, botId: String? = nil, voiceId: String? = nil) async throws -> Data {
        struct Body: Encodable {
            let text: String
            let botId: String?
            let voiceId: String?
        }
        guard let url = buildURL(path: "/api/tts/speak") else { throw OpenMausBotAPIError.invalidURL }
        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        if let token { req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization") }
        req.httpBody = try encoder.encode(Body(text: text, botId: botId, voiceId: voiceId))
        let (data, response) = try await session.data(for: req)
        guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
            throw OpenMausBotAPIError.serverError(status: (response as? HTTPURLResponse)?.statusCode ?? 0, message: "语音合成不可用")
        }
        return data
    }

    // MARK: - SSE 实时事件流

    public func openEventStream(since cursor: String?, includeScreens: Bool = false) -> AsyncThrowingStream<SSEFrameEnvelope, Error> {
        let currentBase = self.baseURL
        let currentToken = self.token
        let currentSession = self.streamSession
        let currentDecoder = self.decoder

        return AsyncThrowingStream { continuation in
            let task = Task {
                var query = [
                    URLQueryItem(name: "frames", value: "thread"),
                ]
                if !includeScreens {
                    query.append(URLQueryItem(name: "screens", value: "off"))
                }
                if let cursor, !cursor.isEmpty {
                    query.append(URLQueryItem(name: "since", value: cursor))
                }
                guard var comps = URLComponents(url: currentBase, resolvingAgainstBaseURL: false) else {
                    continuation.finish(throwing: OpenMausBotAPIError.invalidURL)
                    return
                }
                comps.path = "/api/events"
                comps.queryItems = query
                guard let url = comps.url else {
                    continuation.finish(throwing: OpenMausBotAPIError.invalidURL)
                    return
                }

                var req = URLRequest(url: url)
                req.httpMethod = "GET"
                req.timeoutInterval = TimeInterval.infinity
                req.setValue("text/event-stream", forHTTPHeaderField: "Accept")
                req.setValue("no-cache", forHTTPHeaderField: "Cache-Control")
                if let currentToken {
                    req.setValue("Bearer \(currentToken)", forHTTPHeaderField: "Authorization")
                }
                if let cursor, !cursor.isEmpty {
                    req.setValue(cursor, forHTTPHeaderField: "Last-Event-ID")
                }

                do {
                    let (bytes, response) = try await currentSession.bytes(for: req)
                    guard let http = response as? HTTPURLResponse else {
                        continuation.finish(throwing: OpenMausBotAPIError.network("连接未返回有效响应"))
                        return
                    }
                    if http.statusCode == 401 || http.statusCode == 403 {
                        continuation.finish(throwing: OpenMausBotAPIError.unauthorized("会话已过期或未授权"))
                        return
                    }
                    guard (200..<300).contains(http.statusCode) else {
                        continuation.finish(throwing: OpenMausBotAPIError.serverError(status: http.statusCode, message: "事件流连接失败"))
                        return
                    }

                    // 严禁使用 `bytes.lines`：Foundation 的 AsyncLineSequence 会跳过空行，导致 SSE 事件边界永远无法触发！
                    // 改用逐字节流式解码器精确捕获每一个 `\n`（包含空行分隔符），毫秒级派发每一帧。
                    var streamDecoder = SSEByteStreamDecoder()
                    for try await byte in bytes {
                        if Task.isCancelled { break }
                        if let event = streamDecoder.feedByte(byte) {
                            guard let data = event.data.data(using: .utf8) else { continue }
                            if let frame = try? currentDecoder.decode(ServerFrame.self, from: data) {
                                continuation.yield(SSEFrameEnvelope(id: event.id, frame: frame))
                            }
                        }
                    }
                    continuation.finish()
                } catch {
                    if Task.isCancelled {
                        continuation.finish()
                    } else {
                        continuation.finish(throwing: error)
                    }
                }
            }
            continuation.onTermination = { _ in
                task.cancel()
            }
        }
    }

    // MARK: - 底层 HTTP 执行器

    private struct EmptyResponse: Decodable {}
    private struct ErrorEnvelope: Decodable { let error: String? }

    private func buildURL(path: String, query: [URLQueryItem] = []) -> URL? {
        guard var comps = URLComponents(url: baseURL, resolvingAgainstBaseURL: false) else { return nil }
        comps.path = path
        comps.queryItems = query.isEmpty ? nil : query
        return comps.url
    }

    private func request<T: Decodable>(
        method: String,
        path: String,
        query: [URLQueryItem] = [],
        authenticated: Bool = true
    ) async throws -> T {
        guard let url = buildURL(path: path, query: query) else {
            throw OpenMausBotAPIError.invalidURL
        }
        var req = URLRequest(url: url)
        req.httpMethod = method
        req.setValue("application/json", forHTTPHeaderField: "Accept")
        if authenticated, let token {
            req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        }
        return try await execute(req)
    }

    private func request<Body: Encodable, T: Decodable>(
        method: String,
        path: String,
        query: [URLQueryItem] = [],
        body: Body,
        authenticated: Bool = true
    ) async throws -> T {
        guard let url = buildURL(path: path, query: query) else {
            throw OpenMausBotAPIError.invalidURL
        }
        var req = URLRequest(url: url)
        req.httpMethod = method
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.setValue("application/json", forHTTPHeaderField: "Accept")
        if authenticated, let token {
            req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        }
        req.httpBody = try encoder.encode(body)
        return try await execute(req)
    }

    private func execute<T: Decodable>(_ req: URLRequest) async throws -> T {
        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await session.data(for: req)
        } catch {
            throw OpenMausBotAPIError.network(error.localizedDescription)
        }

        guard let http = response as? HTTPURLResponse else {
            throw OpenMausBotAPIError.network("未收到有效的 HTTP 响应")
        }

        if http.statusCode == 401 || http.statusCode == 403 {
            let msg = (try? decoder.decode(ErrorEnvelope.self, from: data).error) ?? ""
            throw OpenMausBotAPIError.unauthorized(msg)
        }

        guard (200..<300).contains(http.statusCode) else {
            let msg = (try? decoder.decode(ErrorEnvelope.self, from: data).error) ?? ""
            throw OpenMausBotAPIError.serverError(status: http.statusCode, message: msg)
        }

        if T.self == EmptyResponse.self {
            return EmptyResponse() as! T
        }
        do {
            return try decoder.decode(T.self, from: data)
        } catch {
            throw OpenMausBotAPIError.decoding(error.localizedDescription)
        }
    }
}
