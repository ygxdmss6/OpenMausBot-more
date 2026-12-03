import Foundation

// MARK: - 颜色与基础枚举

public enum MausColor: String, Codable, Sendable, CaseIterable {
    case green, blue, red, orange, purple, cyan, pink, yellow, teal, coral, silver, chrome
    case unknown

    public init(from decoder: Decoder) throws {
        let raw = try decoder.singleValueContainer().decode(String.self)
        self = MausColor(rawValue: raw) ?? .unknown
    }
}

public enum BotActivity: String, Codable, Sendable {
    case working
    case waitingOnYou = "waiting-on-you"
    case idle
    case noSignal = "no-signal"
    case dead
    case parkedComputer = "parked.computer"
    case unknown

    public init(from decoder: Decoder) throws {
        let raw = try decoder.singleValueContainer().decode(String.self)
        self = BotActivity(rawValue: raw) ?? .unknown
    }
}

public struct ModelSelection: Codable, Sendable, Equatable {
    public let instanceId: String
    public let model: String
    public let effort: String?
    public let variant: String?

    public init(instanceId: String, model: String, effort: String? = nil, variant: String? = nil) {
        self.instanceId = instanceId
        self.model = model
        self.effort = effort
        self.variant = variant
    }
}

// MARK: - Bot 与单聊任务

public struct WireTask: Codable, Sendable, Equatable, Identifiable {
    public var id: String { threadId }
    public let threadId: String
    public let title: String
    public let createdAt: Double?
    public let updatedAt: Double?
    public let unread: Bool?
    public let pinned: Bool?
    public let busy: Bool?
    public let activity: BotActivity?
    public let pinnedMessageId: String?
    public let archivedAt: Double?
    public let turnStartedAt: Double?

    public init(
        threadId: String,
        title: String,
        createdAt: Double? = nil,
        updatedAt: Double? = nil,
        unread: Bool? = nil,
        pinned: Bool? = nil,
        busy: Bool? = nil,
        activity: BotActivity? = nil,
        pinnedMessageId: String? = nil,
        archivedAt: Double? = nil,
        turnStartedAt: Double? = nil
    ) {
        self.threadId = threadId
        self.title = title
        self.createdAt = createdAt
        self.updatedAt = updatedAt
        self.unread = unread
        self.pinned = pinned
        self.busy = busy
        self.activity = activity
        self.pinnedMessageId = pinnedMessageId
        self.archivedAt = archivedAt
        self.turnStartedAt = turnStartedAt
    }
}

public struct WireBot: Codable, Sendable, Equatable, Identifiable {
    public let id: String
    public let threadId: String
    public let mainThreadId: String?
    public let name: String
    public let title: String?
    public let description: String?
    public let color: MausColor
    public let mascotExpression: String?
    public let mascotBody: String?
    public let mascotBodyColor: String?
    public let mascotFaceColor: String?
    public let avatarUrl: String?
    public let unread: Bool
    public let busy: Bool?
    public let activity: BotActivity?
    public let waitingForTeammates: Bool?
    public let pinned: Bool?
    public let hidden: Bool?
    public let section: String?
    public let voice: String?
    public let computer: String?
    public let cloudBackend: String?
    public let browser: Bool?
    public let browserProfile: String?
    public let mcpServers: [String]?
    public let approvalMode: String?
    public let autoStartVps: Bool?
    public let modelSelection: ModelSelection?
    public let tasks: [WireTask]?
    public let messages: [WireMessage]?
    public let hasMore: Bool?

    public var isWorking: Bool {
        busy == true || activity == .working || tasks?.contains(where: { $0.busy == true }) == true
    }

    /// 该 Bot 绑定的「真实 Chrome 资料驻留」MCP 名称（如 `chrome_home_work`），未绑定则为 `nil`。
    public var chromeHomeMcpName: String? {
        mcpServers?.first(where: { $0.hasPrefix("chrome_home_") })
    }

    /// 是否已住进真实 Chrome 资料槽（通过 CDP 操控，零抢物理鼠标）。
    public var isUsingRealChromeHome: Bool {
        chromeHomeMcpName != nil
    }

    /// 是否已与物理 Mac 鼠标彻底隔离（真实 Chrome 驻留且关掉 local，或原生内置浏览器）。
    public var isIsolatedBrowserOnly: Bool {
        (isUsingRealChromeHome && computer != "local") || computer == "browser"
    }

    public init(
        id: String,
        threadId: String,
        mainThreadId: String? = nil,
        name: String,
        title: String? = nil,
        description: String? = nil,
        color: MausColor = .green,
        mascotExpression: String? = nil,
        mascotBody: String? = nil,
        mascotBodyColor: String? = nil,
        mascotFaceColor: String? = nil,
        avatarUrl: String? = nil,
        unread: Bool = false,
        busy: Bool? = nil,
        activity: BotActivity? = nil,
        waitingForTeammates: Bool? = nil,
        pinned: Bool? = nil,
        hidden: Bool? = nil,
        section: String? = nil,
        voice: String? = nil,
        computer: String? = nil,
        cloudBackend: String? = nil,
        browser: Bool? = nil,
        browserProfile: String? = nil,
        mcpServers: [String]? = nil,
        approvalMode: String? = nil,
        autoStartVps: Bool? = nil,
        modelSelection: ModelSelection? = nil,
        tasks: [WireTask]? = nil,
        messages: [WireMessage]? = nil,
        hasMore: Bool? = nil
    ) {
        self.id = id
        self.threadId = threadId
        self.mainThreadId = mainThreadId
        self.name = name
        self.title = title
        self.description = description
        self.color = color
        self.mascotExpression = mascotExpression
        self.mascotBody = mascotBody
        self.mascotBodyColor = mascotBodyColor
        self.mascotFaceColor = mascotFaceColor
        self.avatarUrl = avatarUrl
        self.unread = unread
        self.busy = busy
        self.activity = activity
        self.waitingForTeammates = waitingForTeammates
        self.pinned = pinned
        self.hidden = hidden
        self.section = section
        self.voice = voice
        self.computer = computer
        self.cloudBackend = cloudBackend
        self.browser = browser
        self.browserProfile = browserProfile
        self.mcpServers = mcpServers
        self.approvalMode = approvalMode
        self.autoStartVps = autoStartVps
        self.modelSelection = modelSelection
        self.tasks = tasks
        self.messages = messages
        self.hasMore = hasMore
    }
}

// MARK: - 群聊与并发状态

public struct GroupDefaultResponder: Codable, Sendable, Equatable {
    public let kind: String
    public let botId: String?
    public let fallbackBotId: String?

    public static let everyone = GroupDefaultResponder(kind: "everyone", botId: nil, fallbackBotId: nil)
    public static let mentions = GroupDefaultResponder(kind: "mentions", botId: nil, fallbackBotId: nil)
    public static func member(_ botId: String) -> GroupDefaultResponder {
        GroupDefaultResponder(kind: "member", botId: botId, fallbackBotId: nil)
    }

    public init(kind: String, botId: String? = nil, fallbackBotId: String? = nil) {
        self.kind = kind
        self.botId = botId
        self.fallbackBotId = fallbackBotId
    }
}

public struct RoomHold: Codable, Sendable, Equatable {
    public let at: Double
    public let noted: Bool?
}

public struct RoomQueueEntry: Codable, Sendable, Equatable {
    public let botId: String
    public let threadId: String
    public let state: String
    public let position: Int
    public let of: Int
    public let waitingForBotId: String?
}

public struct GroupTask: Codable, Sendable, Equatable, Identifiable {
    public var id: String { threadId }
    public let threadId: String
    public let title: String
    public let createdAt: Double?
    public let updatedAt: Double?
    public let unread: Bool?
    public let pinned: Bool?
    public let working: Bool?
    public let busyBotId: String?
    public let busyBotIds: [String]?
    public let archivedAt: Double?

    public init(
        threadId: String,
        title: String,
        createdAt: Double? = nil,
        updatedAt: Double? = nil,
        unread: Bool? = nil,
        pinned: Bool? = nil,
        working: Bool? = nil,
        busyBotId: String? = nil,
        busyBotIds: [String]? = nil,
        archivedAt: Double? = nil
    ) {
        self.threadId = threadId
        self.title = title
        self.createdAt = createdAt
        self.updatedAt = updatedAt
        self.unread = unread
        self.pinned = pinned
        self.working = working
        self.busyBotId = busyBotId
        self.busyBotIds = busyBotIds
        self.archivedAt = archivedAt
    }
}

public struct WireGroup: Codable, Sendable, Equatable, Identifiable {
    public let id: String
    public let threadId: String
    public let name: String
    public let memberIds: [String]
    public let defaultResponder: GroupDefaultResponder
    public let bulletin: String?
    public let description: String?
    public let avatarUrl: String?
    public let unread: Bool
    public let createdAt: Double?
    public let dm: Bool?
    public let busyBotId: String?
    public let busyBotIds: [String]?
    public let turnStartedAt: Double?
    public let working: Bool?
    public let pinnedMessageId: String?
    public let section: String?
    public let holds: [String: RoomHold]?
    public let queue: [RoomQueueEntry]?
    public let tasks: [GroupTask]?
    public let messages: [WireMessage]?
    public let hasMore: Bool?

    /// 当前活跃话题中全部并发工作的成员 ID（去重保序）
    public var activeThreadSpeakerIds: [String] {
        var result: [String] = []
        var seen = Set<String>()
        func add(_ id: String?) {
            guard let id, !id.isEmpty, !seen.contains(id) else { return }
            seen.insert(id)
            result.append(id)
        }
        if let task = tasks?.first(where: { $0.threadId == threadId }) {
            task.busyBotIds?.forEach(add)
            add(task.busyBotId)
            if !result.isEmpty { return result }
        }
        busyBotIds?.forEach(add)
        add(busyBotId)
        return result
    }

    public var isCurrentlyWorking: Bool {
        if let task = tasks?.first(where: { $0.threadId == threadId }),
           task.working != nil || task.busyBotId != nil || task.busyBotIds != nil {
            return task.working == true || task.busyBotId != nil || !(task.busyBotIds?.isEmpty ?? true)
        }
        return working == true || busyBotId != nil || !(busyBotIds?.isEmpty ?? true)
    }

    public init(
        id: String,
        threadId: String,
        name: String,
        memberIds: [String],
        defaultResponder: GroupDefaultResponder = .everyone,
        bulletin: String? = "",
        description: String? = nil,
        avatarUrl: String? = nil,
        unread: Bool = false,
        createdAt: Double? = nil,
        dm: Bool? = nil,
        busyBotId: String? = nil,
        busyBotIds: [String]? = nil,
        turnStartedAt: Double? = nil,
        working: Bool? = nil,
        pinnedMessageId: String? = nil,
        section: String? = nil,
        holds: [String: RoomHold]? = nil,
        queue: [RoomQueueEntry]? = nil,
        tasks: [GroupTask]? = nil,
        messages: [WireMessage]? = nil,
        hasMore: Bool? = nil
    ) {
        self.id = id
        self.threadId = threadId
        self.name = name
        self.memberIds = memberIds
        self.defaultResponder = defaultResponder
        self.bulletin = bulletin
        self.description = description
        self.avatarUrl = avatarUrl
        self.unread = unread
        self.createdAt = createdAt
        self.dm = dm
        self.busyBotId = busyBotId
        self.busyBotIds = busyBotIds
        self.turnStartedAt = turnStartedAt
        self.working = working
        self.pinnedMessageId = pinnedMessageId
        self.section = section
        self.holds = holds
        self.queue = queue
        self.tasks = tasks
        self.messages = messages
        self.hasMore = hasMore
    }
}

// MARK: - 消息、附件、工具与审批卡片

public struct MessageSpeaker: Codable, Sendable, Equatable {
    public let botId: String
    public let name: String
    public let color: String

    public init(botId: String, name: String, color: String) {
        self.botId = botId
        self.name = name
        self.color = color
    }
}

public struct MessageReaction: Codable, Sendable, Equatable {
    public let emoji: String
    public let by: String
    public let name: String?
    public let at: Double?

    public init(emoji: String, by: String, name: String? = nil, at: Double? = nil) {
        self.emoji = emoji
        self.by = by
        self.name = name
        self.at = at
    }
}

public struct WireAttachment: Codable, Sendable, Equatable, Identifiable {
    public var id: String { "\(kind):\(path)" }
    public let kind: String
    public let path: String
    public let mime: String
    public let name: String?
    public let durationMs: Double?
    public let text: String?

    public init(kind: String, path: String, mime: String, name: String? = nil, durationMs: Double? = nil, text: String? = nil) {
        self.kind = kind
        self.path = path
        self.mime = mime
        self.name = name
        self.durationMs = durationMs
        self.text = text
    }
}

public struct WireTool: Codable, Sendable, Equatable {
    public let name: String
    public let label: String?
    public let spoken: String?
    public let summary: String?
    public let input: String?
    public let output: String?
    public let ok: Bool?
    public let itemId: String?

    public var displayTitle: String {
        if let spoken, !spoken.isEmpty { return spoken }
        if let label, !label.isEmpty { return label }
        return name
    }

    public init(
        name: String,
        label: String? = nil,
        spoken: String? = nil,
        summary: String? = nil,
        input: String? = nil,
        output: String? = nil,
        ok: Bool? = nil,
        itemId: String? = nil
    ) {
        self.name = name
        self.label = label
        self.spoken = spoken
        self.summary = summary
        self.input = input
        self.output = output
        self.ok = ok
        self.itemId = itemId
    }
}

public struct OptionCardData: Codable, Sendable, Equatable {
    public let title: String
    public let subtitle: String
    public let options: [String]
    public let requestType: String?
    public let answered: String?
    public let answeredText: String?
    public let dismissed: Bool?
    public let requestId: String?
    public let tool: String?
    public let held: String?
    public let expired: Bool?
    public let stopped: Bool?
    public let allowSession: Bool?
    public let fixedOptions: Bool?

    public var isPending: Bool {
        answered == nil && dismissed != true && expired != true && stopped != true
    }

    public var isPermission: Bool {
        requestType == "permission" || (requestId != nil && tool != nil && requestType != "question")
    }

    public init(
        title: String,
        subtitle: String,
        options: [String],
        requestType: String? = nil,
        answered: String? = nil,
        answeredText: String? = nil,
        dismissed: Bool? = nil,
        requestId: String? = nil,
        tool: String? = nil,
        held: String? = nil,
        expired: Bool? = nil,
        stopped: Bool? = nil,
        allowSession: Bool? = nil,
        fixedOptions: Bool? = nil
    ) {
        self.title = title
        self.subtitle = subtitle
        self.options = options
        self.requestType = requestType
        self.answered = answered
        self.answeredText = answeredText
        self.dismissed = dismissed
        self.requestId = requestId
        self.tool = tool
        self.held = held
        self.expired = expired
        self.stopped = stopped
        self.allowSession = allowSession
        self.fixedOptions = fixedOptions
    }
}

public struct MessageComm: Codable, Sendable, Equatable {
    public let groupId: String?
    public let threadId: String?
    public let withBotId: String?
    public let withName: String?
    public let withColor: String?

    public init(
        groupId: String? = nil,
        threadId: String? = nil,
        withBotId: String? = nil,
        withName: String? = nil,
        withColor: String? = nil
    ) {
        self.groupId = groupId
        self.threadId = threadId
        self.withBotId = withBotId
        self.withName = withName
        self.withColor = withColor
    }
}

public struct MessageThreadRef: Codable, Sendable, Equatable {
    public let botId: String?
    public let threadId: String?
    public let title: String?

    public init(botId: String? = nil, threadId: String? = nil, title: String? = nil) {
        self.botId = botId
        self.threadId = threadId
        self.title = title
    }
}

public struct WireMessage: Codable, Sendable, Equatable, Identifiable {
    public let id: String
    public let role: String
    public let kind: String
    public let text: String?
    public let at: Double
    public let replyToId: String?
    public let sendId: String?
    public let queueId: String?
    public let turnId: String?
    public let itemId: String?
    public let from: MessageSpeaker?
    public let attachments: [WireAttachment]?
    public let tool: WireTool?
    public let card: OptionCardData?
    public let reactions: [MessageReaction]?
    public let reaction: String?
    public let steered: Bool?
    public let queued: Bool?
    public let hasImage: Bool?
    public let png: String?
    public let mime: String?
    public let comm: MessageComm?
    public let threadRef: MessageThreadRef?

    public var isUser: Bool { role == "user" }
    public var isLivePlaceholder: Bool { id.hasPrefix("live:") }
    public var isOptimistic: Bool { id.hasPrefix("optimistic-") }

    public init(
        id: String,
        role: String,
        kind: String,
        text: String? = nil,
        at: Double,
        replyToId: String? = nil,
        sendId: String? = nil,
        queueId: String? = nil,
        turnId: String? = nil,
        itemId: String? = nil,
        from: MessageSpeaker? = nil,
        attachments: [WireAttachment]? = nil,
        tool: WireTool? = nil,
        card: OptionCardData? = nil,
        reactions: [MessageReaction]? = nil,
        reaction: String? = nil,
        steered: Bool? = nil,
        queued: Bool? = nil,
        hasImage: Bool? = nil,
        png: String? = nil,
        mime: String? = nil,
        comm: MessageComm? = nil,
        threadRef: MessageThreadRef? = nil
    ) {
        self.id = id
        self.role = role
        self.kind = kind
        self.text = text
        self.at = at
        self.replyToId = replyToId
        self.sendId = sendId
        self.queueId = queueId
        self.turnId = turnId
        self.itemId = itemId
        self.from = from
        self.attachments = attachments
        self.tool = tool
        self.card = card
        self.reactions = reactions
        self.reaction = reaction
        self.steered = steered
        self.queued = queued
        self.hasImage = hasImage
        self.png = png
        self.mime = mime
        self.comm = comm
        self.threadRef = threadRef
    }
}

// MARK: - API 响应结构

public struct BotsResponse: Codable, Sendable {
    public let bots: [WireBot]
    public let groups: [WireGroup]
    public let sections: [String]?
}

public struct MessagePageResponse: Codable, Sendable {
    public let messages: [WireMessage]
    public let hasMore: Bool?
    public let activeLeafId: String?
}

public struct PairDeviceInfo: Codable, Sendable, Equatable {
    public let id: String
    public let name: String
}

public struct PairResponse: Codable, Sendable, Equatable {
    public let token: String
    public let device: PairDeviceInfo?
    public let serverName: String?
}

public struct AuthSessionInfo: Codable, Sendable, Equatable {
    public let id: String?
    public let label: String?
    public let kind: String?
    public let scopes: [String]?
}

public struct UploadedAttachment: Codable, Sendable, Equatable {
    public let path: String
    public let url: String?
    public let mime: String?
    public let bytes: Int?
    public let size: Int?
    public let name: String?

    /// 供 HTTP 读取与群头像 `avatarUrl` 使用的标准化服务端路径（`/api/attachments/<filename>`）。
    public var attachmentURLPath: String {
        if let url, !url.isEmpty { return url }
        return Self.httpPath(for: path)
    }

    public static func httpPath(for rawPath: String) -> String {
        let trimmed = rawPath.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.lowercased().hasPrefix("http://") || trimmed.lowercased().hasPrefix("https://") || trimmed.hasPrefix("/api/") {
            return trimmed
        }
        let normalized = trimmed.replacingOccurrences(of: "\\", with: "/")
        let filename = normalized.split(separator: "/").last.map(String.init) ?? normalized
        return "/api/attachments/\(filename)"
    }
}

public struct SendMessageReceipt: Codable, Sendable {
    public let ok: Bool?
    public let queued: Bool?
    public let queueId: String?
    public let reason: String?
    public let blockedBy: String?
    public let threadId: String?
    public let message: WireMessage?
}

public struct SteerQueueReceipt: Codable, Sendable {
    public let ok: Bool?
    public let steered: Bool?
    public let queued: Bool?
    public let blockedBy: String?
    public let threadId: String?
    public let messages: [WireMessage]?
    public let queueIds: [String]?
}

public struct GroupUpdateResponse: Codable, Sendable {
    public let group: WireGroup?
}

public struct BotCreateResponse: Codable, Sendable {
    public let bot: WireBot
    public let paused: Bool?
}

// MARK: - 连接应用（Connectors / 插件 / MCP）

public struct ToolkitCard: Codable, Sendable, Equatable, Identifiable {
    public var id: String { slug }
    public let slug: String
    public let label: String
    public let blurb: String
    public let logo: String?
    public let noAuth: Bool?
    public let domain: String?
    public let categories: [String]?

    public init(
        slug: String,
        label: String,
        blurb: String,
        logo: String? = nil,
        noAuth: Bool? = nil,
        domain: String? = nil,
        categories: [String]? = nil
    ) {
        self.slug = slug
        self.label = label
        self.blurb = blurb
        self.logo = logo
        self.noAuth = noAuth
        self.domain = domain
        self.categories = categories
    }
}

public struct ConnectedAccountSummary: Codable, Sendable, Equatable, Identifiable {
    public let id: String
    public let alias: String?
    public let status: String

    public init(id: String, alias: String? = nil, status: String = "ACTIVE") {
        self.id = id
        self.alias = alias
        self.status = status
    }
}

public struct ConnectorServiceState: Codable, Sendable, Equatable {
    public let connected: Bool
    public let pending: Bool?
    public let status: String?
    public let accounts: [ConnectedAccountSummary]?

    public init(connected: Bool, pending: Bool? = nil, status: String? = nil, accounts: [ConnectedAccountSummary]? = nil) {
        self.connected = connected
        self.pending = pending
        self.status = status
        self.accounts = accounts
    }
}

public struct ConnectorCatalogResponse: Codable, Sendable {
    public let configured: Bool?
    public let mode: String?
    public let source: String?
    public let cards: [ToolkitCard]
}

public struct ConnectorConnectedResponse: Codable, Sendable {
    public let configured: Bool?
    public let services: [String: ConnectorServiceState]
}

public struct ConnectorSuggestionsResponse: Codable, Sendable {
    public let cards: [ToolkitCard]?
}

public struct ConnectorAuthorizeResponse: Codable, Sendable {
    public let url: String?
    public let error: String?
}

public struct MCPServerSummary: Codable, Sendable, Equatable, Identifiable {
    public var id: String { name }
    public let name: String
    public let url: String?
    public let command: String?
    public let args: [String]?
    public let enabled: Bool?
    public let bot: String?
    public let connected: Bool?
    public let status: String?

    public init(
        name: String,
        url: String? = nil,
        command: String? = nil,
        args: [String]? = nil,
        enabled: Bool? = nil,
        bot: String? = nil,
        connected: Bool? = nil,
        status: String? = nil
    ) {
        self.name = name
        self.url = url
        self.command = command
        self.args = args
        self.enabled = enabled
        self.bot = bot
        self.connected = connected
        self.status = status
    }

    /// 是否为「真实 Chrome 资料驻留」MCP 桥接服务。
    public var isChromeHomeBridge: Bool {
        if name.hasPrefix("chrome_home_") { return true }
        return args?.contains(where: { $0.contains("chrome_profile_mcp.py") }) == true
    }

    /// 资料槽唯一 ID（从 `--slot` 参数或名称后缀解析）。
    public var chromeHomeSlot: String {
        if let val = argValue(after: "--slot"), !val.isEmpty {
            return val
        }
        if name.hasPrefix("chrome_home_") {
            return String(name.dropFirst("chrome_home_".count))
        }
        return name
    }

    /// 资料槽展示名称（从 `--label` 参数解析，缺省回退槽位 ID）。
    public var chromeHomeLabel: String {
        if let val = argValue(after: "--label"), !val.isEmpty {
            return val
        }
        return chromeHomeSlot
    }

    /// 专属 127.0.0.1 CDP 端口（从 `--port` 参数解析）。
    public var chromeHomePort: Int? {
        guard let raw = argValue(after: "--port") else { return nil }
        return Int(raw)
    }

    /// 伴侣脚本绝对路径（用于手机端复用同机模板快速新建新槽位）。
    public var chromeHomeScriptPath: String? {
        args?.first(where: { $0.contains("chrome_profile_mcp.py") })
    }

    private func argValue(after flag: String) -> String? {
        guard let args, let idx = args.firstIndex(of: flag), idx + 1 < args.count else { return nil }
        return args[idx + 1]
    }
}

public struct MCPServersResponse: Codable, Sendable {
    public let servers: [MCPServerSummary]?
}

// MARK: - 引擎实例与可选模型目录（GET /api/instances）

public struct WireInstanceSnapshot: Codable, Sendable, Equatable {
    public let state: String
    public let reason: String?

    public init(state: String, reason: String? = nil) {
        self.state = state
        self.reason = reason
    }
}

public struct WireModelVariant: Codable, Sendable, Equatable, Identifiable {
    public let id: String
    public let label: String

    public init(id: String, label: String) {
        self.id = id
        self.label = label
    }
}

public struct WireModelOption: Codable, Sendable, Equatable, Identifiable {
    public let id: String
    public let label: String
    public let contextWindow: Int?
    public let effortLevels: [String]?
    public let variants: [WireModelVariant]?

    public var isFastTier: Bool {
        id.contains("+priority") || label.localizedCaseInsensitiveContains("fast")
    }

    public init(
        id: String,
        label: String,
        contextWindow: Int? = nil,
        effortLevels: [String]? = nil,
        variants: [WireModelVariant]? = nil
    ) {
        self.id = id
        self.label = label
        self.contextWindow = contextWindow
        self.effortLevels = effortLevels
        self.variants = variants
    }
}

public struct WireInstanceModels: Codable, Sendable, Equatable {
    public let `default`: String?
    public let options: [WireModelOption]

    public init(default defaultModel: String? = nil, options: [WireModelOption]) {
        self.`default` = defaultModel
        self.options = options
    }
}

public struct WireInstanceCapabilities: Codable, Sendable, Equatable {
    public let effortLevels: [String]?
    public let modelVariants: Bool?

    public init(effortLevels: [String]? = nil, modelVariants: Bool? = nil) {
        self.effortLevels = effortLevels
        self.modelVariants = modelVariants
    }
}

public struct WireInstance: Codable, Sendable, Equatable, Identifiable {
    public var id: String { instanceId }
    public let instanceId: String
    public let driverKind: String?
    public let displayName: String
    public let snapshot: WireInstanceSnapshot?
    public let models: WireInstanceModels?
    public let capabilities: WireInstanceCapabilities?

    public var isAvailable: Bool {
        let s = snapshot?.state.lowercased() ?? ""
        return s == "available" || s == "ready" || s == "authenticated"
    }

    public init(
        instanceId: String,
        driverKind: String? = nil,
        displayName: String,
        snapshot: WireInstanceSnapshot? = nil,
        models: WireInstanceModels? = nil,
        capabilities: WireInstanceCapabilities? = nil
    ) {
        self.instanceId = instanceId
        self.driverKind = driverKind
        self.displayName = displayName
        self.snapshot = snapshot
        self.models = models
        self.capabilities = capabilities
    }
}

public struct InstancesResponse: Codable, Sendable {
    public let instances: [WireInstance]
}

// MARK: - SSE 实时事件与帧

public struct RuntimeEvent: Codable, Sendable, Equatable {
    public let eventId: String
    public let provider: String?
    public let threadId: String
    public let createdAt: String?
    public let turnId: String?
    public let itemId: String?
    public let requestId: String?
    public let botId: String?
    public let type: String
    public let streamKind: String?
    public let delta: String?
    public let itemType: String?
    public let text: String?
    public let ok: Bool?
    public let terminal: Bool?
    public let title: String?
    public let message: String?

    public init(
        eventId: String,
        provider: String? = nil,
        threadId: String,
        createdAt: String? = nil,
        turnId: String? = nil,
        itemId: String? = nil,
        requestId: String? = nil,
        botId: String? = nil,
        type: String,
        streamKind: String? = nil,
        delta: String? = nil,
        itemType: String? = nil,
        text: String? = nil,
        ok: Bool? = nil,
        terminal: Bool? = nil,
        title: String? = nil,
        message: String? = nil
    ) {
        self.eventId = eventId
        self.provider = provider
        self.threadId = threadId
        self.createdAt = createdAt
        self.turnId = turnId
        self.itemId = itemId
        self.requestId = requestId
        self.botId = botId
        self.type = type
        self.streamKind = streamKind
        self.delta = delta
        self.itemType = itemType
        self.text = text
        self.ok = ok
        self.terminal = terminal
        self.title = title
        self.message = message
    }
}

public enum ServerFrame: Sendable, Equatable {
    case hello(cursor: String, resumed: Bool)
    case message(threadId: String, message: WireMessage)
    case messagePatch(threadId: String, message: WireMessage)
    case bot(WireBot)
    case botDeleted(botId: String)
    case group(WireGroup)
    case groupDeleted(groupId: String)
    case sections([String])
    case botsOrder([String])
    case groupsOrder([String])
    case runtime(RuntimeEvent)
    case screen(botId: String, threadId: String, surface: String?, png: String, mime: String?)
    case unknown(kind: String)
}

extension ServerFrame: Decodable {
    private enum CodingKeys: String, CodingKey {
        case kind, cursor, resumed, threadId, message, bot, botId, group, groupId, sections, botIds, groupIds, event, surface, png, mime
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let kind = try container.decode(String.self, forKey: .kind)
        switch kind {
        case "hello":
            let cursor = try container.decodeIfPresent(String.self, forKey: .cursor) ?? ""
            let resumed = try container.decodeIfPresent(Bool.self, forKey: .resumed) ?? false
            self = .hello(cursor: cursor, resumed: resumed)
        case "message":
            let threadId = try container.decode(String.self, forKey: .threadId)
            let message = try container.decode(WireMessage.self, forKey: .message)
            self = .message(threadId: threadId, message: message)
        case "message.patch":
            let threadId = try container.decode(String.self, forKey: .threadId)
            let message = try container.decode(WireMessage.self, forKey: .message)
            self = .messagePatch(threadId: threadId, message: message)
        case "bot":
            let bot = try container.decode(WireBot.self, forKey: .bot)
            self = .bot(bot)
        case "bot.deleted":
            let botId = try container.decode(String.self, forKey: .botId)
            self = .botDeleted(botId: botId)
        case "group":
            let group = try container.decode(WireGroup.self, forKey: .group)
            self = .group(group)
        case "group.deleted":
            let groupId = try container.decode(String.self, forKey: .groupId)
            self = .groupDeleted(groupId: groupId)
        case "sections":
            let sections = try container.decodeIfPresent([String].self, forKey: .sections) ?? []
            self = .sections(sections)
        case "bots.order":
            let ids = try container.decodeIfPresent([String].self, forKey: .botIds) ?? []
            self = .botsOrder(ids)
        case "groups.order":
            let ids = try container.decodeIfPresent([String].self, forKey: .groupIds) ?? []
            self = .groupsOrder(ids)
        case "runtime":
            let event = try container.decode(RuntimeEvent.self, forKey: .event)
            self = .runtime(event)
        case "screen":
            let botId = try container.decodeIfPresent(String.self, forKey: .botId) ?? ""
            let threadId = try container.decodeIfPresent(String.self, forKey: .threadId) ?? ""
            let surface = try container.decodeIfPresent(String.self, forKey: .surface)
            let png = try container.decodeIfPresent(String.self, forKey: .png) ?? ""
            let mime = try container.decodeIfPresent(String.self, forKey: .mime)
            self = .screen(botId: botId, threadId: threadId, surface: surface, png: png, mime: mime)
        default:
            self = .unknown(kind: kind)
        }
    }
}

// MARK: - Bot 屏幕、工作位置与云电脑管理模型

public struct ServerComputerBoxConfig: Codable, Sendable, Equatable {
    public let configured: Bool?
    public let included: Bool?
}

public struct ServerComputerVpsConfig: Codable, Sendable, Equatable {
    public let configured: Bool?
    public let sshAlias: String?
}

public struct ServerComputerLocalVmConfig: Codable, Sendable, Equatable {
    public let mode: String?
    public let maxInstances: Int?
}

public struct ServerComputerFeaturesConfig: Codable, Sendable, Equatable {
    public let browser: Bool?
}

public struct WireBrowserProfile: Codable, Sendable, Equatable, Identifiable {
    public let id: String
    public let name: String
    public let browser: String?

    public init(id: String, name: String, browser: String? = nil) {
        self.id = id
        self.name = name
        self.browser = browser
    }
}

public struct ServerComputerConfig: Codable, Sendable, Equatable {
    public let computerName: String?
    public let box: ServerComputerBoxConfig?
    public let vps: ServerComputerVpsConfig?
    public let localVm: ServerComputerLocalVmConfig?
    public let features: ServerComputerFeaturesConfig?
    public let browserProfiles: [WireBrowserProfile]?
}

public struct BotComputerBoxInfo: Codable, Sendable, Equatable {
    public let boxId: String?
    public let state: String?
    public let name: String?
}

public struct BotTeamComputerInfo: Codable, Sendable, Equatable {
    public let id: String
    public let name: String
}

public struct BotComputerStatus: Codable, Sendable, Equatable {
    public let surface: String?
    public let backend: String?
    public let configured: Bool?
    public let ready: Bool?
    public let container: String?
    public let imageMatches: Bool?
    public let managed: Bool?
    public let problem: String?
    public let state: String?
    public let box: BotComputerBoxInfo?
    public let teamComputer: BotTeamComputerInfo?
}

public struct BotComputerControlSnapshot: Codable, Sendable, Equatable {
    public let held: Bool?
    public let helpReason: String?
    public let heldSinceMs: Double?
    public let owned: Bool?
    public let acquired: Bool?
    public let released: Bool?
}

public struct LocalVmStatus: Codable, Sendable, Equatable {
    public let mode: String?
    public let container: String?
    public let ready: Bool?
    public let desktopReady: Bool?
    public let resumable: Bool?
    public let image: Bool?
    public let create_supported: Bool?
    public let managed: Bool?
    public let problem: String?
    public let viewer_url: String?
    public let target_key: String?
}

public struct ComputerScreenshotResponse: Codable, Sendable {
    public let png: String?
    public let format: String?
}

public struct LocalVmScreenshotResponse: Codable, Sendable {
    public let image: String?
}

public struct ComputerJoinResponse: Codable, Sendable {
    public let joinUrl: String?
    public let socketPath: String?
    public let password: String?
}

public struct BotComputerRow: Codable, Sendable, Equatable, Identifiable {
    public var id: String { threadId.map { "\(botId):\($0)" } ?? botId }
    public let botId: String
    public let threadId: String?
    public let kind: String
    public let autoKind: String?
    public let computerId: String?
    public let name: String?
    public let state: String
    public let stateAt: Double?
    public let teamComputerId: String?
    public let boxId: String?
}

public struct BotComputersPayload: Codable, Sendable {
    public let now: Double?
    public let rows: [BotComputerRow]
}

public struct ManagedBoatInstance: Codable, Sendable, Equatable, Identifiable {
    public var id: String { boxId }
    public let boxId: String
    public let name: String
    public let state: String
    public let ownerBotId: String?
    public let ownerName: String?
    public let orphaned: Bool?
    public let inUse: Bool?
}

public struct ManagedBoatsPayload: Codable, Sendable {
    public let configured: Bool?
    public let available: Bool?
    public let problem: String?
    public let instances: [ManagedBoatInstance]
}

public struct ManagedVpsInstance: Codable, Sendable, Equatable, Identifiable {
    public var id: String { "\(alias ?? "default"):\(containerName)" }
    public let containerName: String
    public let name: String?
    public let alias: String?
    public let state: String?
    public let running: Bool?
    public let ownerBotId: String?
    public let ownerName: String?
}

public struct ManagedVpsPayload: Codable, Sendable {
    public let configured: Bool?
    public let available: Bool?
    public let problem: String?
    public let instances: [ManagedVpsInstance]
}

public struct LocalVmInventoryInstance: Codable, Sendable, Equatable, Identifiable {
    public var id: String { botId ?? targetKey ?? UUID().uuidString }
    public let botId: String?
    public let botName: String?
    public let targetKey: String?
    public let container: String?
    public let ready: Bool?
    public let problem: String?
}

public struct LocalVmInventoryPayload: Codable, Sendable {
    public let available: Bool?
    public let maxInstances: Int?
    public let problem: String?
    public let instances: [LocalVmInventoryInstance]
}

// MARK: - 本机桌面画面与内置浏览器实时流模型

public struct HostScreenResponse: Codable, Sendable, Equatable {
    public let png: String?
    public let mime: String?
    public let at: Double?
    public let host: String?
}

public struct BrowserLiveTab: Codable, Sendable, Equatable, Identifiable {
    public var id: String { tabId }
    public let tabId: String
    public let title: String?
    public let url: String?
    public let active: Bool?
}

public enum BrowserLiveEvent: Sendable, Equatable {
    case ready(viewerId: String)
    case frame(seq: Int, data: String, format: String, deviceWidth: Int, deviceHeight: Int)
    case control(held: Bool, owned: Bool, controlling: Bool)
    case url(String)
    case tabs([BrowserLiveTab])
    case waiting(reason: String)
    case error(message: String, retryable: Bool, asleep: Bool)
    case heartbeat

    public static func decode(eventName: String?, jsonData: Data) -> BrowserLiveEvent? {
        guard let obj = try? JSONSerialization.jsonObject(with: jsonData) as? [String: Any] else {
            return nil
        }
        let kind = eventName ?? (obj["type"] as? String) ?? ""
        switch kind {
        case "ready":
            if let vid = obj["viewerId"] as? String, !vid.isEmpty {
                return .ready(viewerId: vid)
            }
            return nil
        case "frame":
            guard let seq = obj["seq"] as? Int,
                  let data = obj["data"] as? String, !data.isEmpty else { return nil }
            let format = (obj["format"] as? String) ?? "jpeg"
            let meta = obj["metadata"] as? [String: Any]
            let w = (meta?["deviceWidth"] as? Int) ?? Int((meta?["deviceWidth"] as? Double) ?? 1280)
            let h = (meta?["deviceHeight"] as? Int) ?? Int((meta?["deviceHeight"] as? Double) ?? 800)
            return .frame(seq: seq, data: data, format: format, deviceWidth: max(1, w), deviceHeight: max(1, h))
        case "control":
            let held = (obj["held"] as? Bool) ?? false
            let owned = (obj["owned"] as? Bool) ?? false
            let controlling = (obj["controlling"] as? Bool) ?? false
            return .control(held: held, owned: owned, controlling: controlling)
        case "url":
            return .url((obj["url"] as? String) ?? "")
        case "tabs":
            if let rawTabs = obj["tabs"],
               let rawData = try? JSONSerialization.data(withJSONObject: rawTabs),
               let parsed = try? JSONDecoder().decode([BrowserLiveTab].self, from: rawData) {
                return .tabs(parsed)
            }
            return .tabs([])
        case "waiting":
            return .waiting(reason: (obj["reason"] as? String) ?? "busy")
        case "error":
            let msg = (obj["message"] as? String) ?? "浏览器实时画面中断"
            let retryable = (obj["retryable"] as? Bool) ?? true
            let asleep = (obj["asleep"] as? Bool) ?? false
            return .error(message: msg, retryable: retryable, asleep: asleep)
        case "heartbeat":
            return .heartbeat
        default:
            return nil
        }
    }
}
