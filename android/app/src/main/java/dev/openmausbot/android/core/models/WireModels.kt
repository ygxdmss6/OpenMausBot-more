package dev.openmausbot.android.core.models

import kotlinx.serialization.SerialName
import kotlinx.serialization.Serializable
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.booleanOrNull
import kotlinx.serialization.json.contentOrNull
import kotlinx.serialization.json.decodeFromJsonElement
import kotlinx.serialization.json.intOrNull
import kotlinx.serialization.json.jsonArray
import kotlinx.serialization.json.jsonPrimitive

/** 共享 JSON 编解码配置：忽略服务端增量字段，兼容缺省值与 null。 */
val WireJson: Json = Json {
    ignoreUnknownKeys = true
    isLenient = true
    coerceInputValues = true
    explicitNulls = false
}

enum class MausColor(val wireName: String) {
    GREEN("green"),
    BLUE("blue"),
    RED("red"),
    ORANGE("orange"),
    PURPLE("purple"),
    CYAN("cyan"),
    PINK("pink"),
    YELLOW("yellow"),
    TEAL("teal"),
    CORAL("coral"),
    SILVER("silver"),
    CHROME("chrome"),
    UNKNOWN("unknown");

    companion object {
        fun fromWire(raw: String?): MausColor =
            entries.firstOrNull { it.wireName.equals(raw, ignoreCase = true) } ?: UNKNOWN
    }
}

@Serializable
data class ModelSelection(
    val instanceId: String,
    val model: String,
    val effort: String? = null,
    val variant: String? = null,
)

@Serializable
data class WireTask(
    val threadId: String,
    val title: String = "",
    val createdAt: Double? = null,
    val updatedAt: Double? = null,
    val unread: Boolean? = null,
    val pinned: Boolean? = null,
    val busy: Boolean? = null,
    val activity: String? = null,
    val pinnedMessageId: String? = null,
    val archivedAt: Double? = null,
    val turnStartedAt: Double? = null,
)

@Serializable
data class WireBot(
    val id: String,
    val threadId: String,
    val mainThreadId: String? = null,
    val name: String,
    val title: String? = null,
    val description: String? = null,
    val color: String = "green",
    val mascotExpression: String? = null,
    val mascotBody: String? = null,
    val mascotBodyColor: String? = null,
    val mascotFaceColor: String? = null,
    val avatarUrl: String? = null,
    val unread: Boolean = false,
    val busy: Boolean? = null,
    val activity: String? = null,
    val waitingForTeammates: Boolean? = null,
    val pinned: Boolean? = null,
    val hidden: Boolean? = null,
    val section: String? = null,
    val voice: String? = null,
    val computer: String? = null,
    val cloudBackend: String? = null,
    val browser: Boolean? = null,
    val browserProfile: String? = null,
    val mcpServers: List<String>? = null,
    val approvalMode: String? = null,
    val autoStartVps: Boolean? = null,
    val modelSelection: ModelSelection? = null,
    val tasks: List<WireTask>? = null,
    val messages: List<WireMessage>? = null,
    val hasMore: Boolean? = null,
) {
    val mausColor: MausColor get() = MausColor.fromWire(color)

    val isWorking: Boolean
        get() = busy == true || activity == "working" || (tasks?.any { it.busy == true } == true)

    val isWaitingOnYou: Boolean
        get() = activity == "waiting-on-you"

    /** 该 Bot 绑定的「真实 Chrome 资料驻留」MCP 名称（如 `chrome_home_work`），未绑定为 null。 */
    val chromeHomeMcpName: String?
        get() = mcpServers?.firstOrNull { it.startsWith("chrome_home_") }

    /** 是否已住进真实 Chrome 资料槽（通过 CDP 操控，零抢物理鼠标）。 */
    val isUsingRealChromeHome: Boolean
        get() = chromeHomeMcpName != null

    /** 是否已与物理 Mac 鼠标彻底隔离。 */
    val isIsolatedBrowserOnly: Boolean
        get() = (isUsingRealChromeHome && computer != "local") || computer == "browser"
}

@Serializable
data class GroupDefaultResponder(
    val kind: String = "everyone",
    val botId: String? = null,
    val fallbackBotId: String? = null,
) {
    companion object {
        val EVERYONE = GroupDefaultResponder("everyone")
        val MENTIONS = GroupDefaultResponder("mentions")
        fun member(botId: String) = GroupDefaultResponder("member", botId = botId)
    }
}

@Serializable
data class RoomHold(
    val at: Double,
    val noted: Boolean? = null,
)

@Serializable
data class RoomQueueEntry(
    val botId: String,
    val threadId: String,
    val state: String,
    val position: Int,
    val of: Int,
    val waitingForBotId: String? = null,
)

@Serializable
data class GroupTask(
    val threadId: String,
    val title: String = "",
    val createdAt: Double? = null,
    val updatedAt: Double? = null,
    val unread: Boolean? = null,
    val pinned: Boolean? = null,
    val working: Boolean? = null,
    val busyBotId: String? = null,
    val busyBotIds: List<String>? = null,
    val archivedAt: Double? = null,
)

@Serializable
data class WireGroup(
    val id: String,
    val threadId: String,
    val name: String,
    val memberIds: List<String> = emptyList(),
    val defaultResponder: GroupDefaultResponder = GroupDefaultResponder.EVERYONE,
    val bulletin: String? = null,
    val description: String? = null,
    val avatarUrl: String? = null,
    val unread: Boolean = false,
    val createdAt: Double? = null,
    val dm: Boolean? = null,
    val busyBotId: String? = null,
    val busyBotIds: List<String>? = null,
    val turnStartedAt: Double? = null,
    val working: Boolean? = null,
    val pinnedMessageId: String? = null,
    val section: String? = null,
    val holds: Map<String, RoomHold>? = null,
    val queue: List<RoomQueueEntry>? = null,
    val tasks: List<GroupTask>? = null,
    val messages: List<WireMessage>? = null,
    val hasMore: Boolean? = null,
) {
    /** 当前活跃话题中全部并发工作的成员 ID（去重保序）。 */
    val activeThreadSpeakerIds: List<String>
        get() {
            val result = mutableListOf<String>()
            val seen = mutableSetOf<String>()
            fun add(id: String?) {
                if (!id.isNullOrEmpty() && seen.add(id)) result.add(id)
            }
            val task = tasks?.firstOrNull { it.threadId == threadId }
            if (task != null) {
                task.busyBotIds?.forEach(::add)
                add(task.busyBotId)
                if (result.isNotEmpty()) return result
            }
            busyBotIds?.forEach(::add)
            add(busyBotId)
            return result
        }

    val isCurrentlyWorking: Boolean
        get() {
            val task = tasks?.firstOrNull { it.threadId == threadId }
            if (task != null && (task.working != null || task.busyBotId != null || task.busyBotIds != null)) {
                return task.working == true || task.busyBotId != null || !task.busyBotIds.isNullOrEmpty()
            }
            return working == true || busyBotId != null || !busyBotIds.isNullOrEmpty()
        }
}

@Serializable
data class MessageSpeaker(
    val botId: String,
    val name: String,
    val color: String = "blue",
)

@Serializable
data class MessageReaction(
    val emoji: String,
    val by: String,
    val name: String? = null,
    val at: Double? = null,
)

@Serializable
data class WireAttachment(
    val kind: String,
    val path: String,
    val mime: String = "application/octet-stream",
    val name: String? = null,
    val durationMs: Double? = null,
    val text: String? = null,
)

@Serializable
data class WireTool(
    val name: String,
    val label: String? = null,
    val spoken: String? = null,
    val summary: String? = null,
    val input: String? = null,
    val output: String? = null,
    val ok: Boolean? = null,
    val itemId: String? = null,
) {
    val displayTitle: String
        get() = when {
            !spoken.isNullOrEmpty() -> spoken
            !label.isNullOrEmpty() -> label
            else -> name
        }
}

@Serializable
data class OptionCardData(
    val title: String = "",
    val subtitle: String = "",
    val options: List<String> = emptyList(),
    val requestType: String? = null,
    val answered: String? = null,
    val answeredText: String? = null,
    val dismissed: Boolean? = null,
    val requestId: String? = null,
    val tool: String? = null,
    val held: String? = null,
    val expired: Boolean? = null,
    val stopped: Boolean? = null,
    val allowSession: Boolean? = null,
    val fixedOptions: Boolean? = null,
) {
    val isPending: Boolean
        get() = answered == null && dismissed != true && expired != true && stopped != true

    val isPermission: Boolean
        get() = requestType == "permission" || (requestId != null && tool != null && requestType != "question")
}

@Serializable
data class MessageComm(
    val groupId: String? = null,
    val threadId: String? = null,
    val withBotId: String? = null,
    val withName: String? = null,
    val withColor: String? = null,
)

@Serializable
data class MessageThreadRef(
    val botId: String? = null,
    val threadId: String? = null,
    val title: String? = null,
)

@Serializable
data class WireMessage(
    val id: String,
    val role: String,
    val kind: String,
    val text: String? = null,
    val at: Double = 0.0,
    val replyToId: String? = null,
    val sendId: String? = null,
    val queueId: String? = null,
    val turnId: String? = null,
    val itemId: String? = null,
    val from: MessageSpeaker? = null,
    val attachments: List<WireAttachment>? = null,
    val tool: WireTool? = null,
    val card: OptionCardData? = null,
    val reactions: List<MessageReaction>? = null,
    val reaction: String? = null,
    val steered: Boolean? = null,
    val queued: Boolean? = null,
    val hasImage: Boolean? = null,
    val png: String? = null,
    val mime: String? = null,
    val comm: MessageComm? = null,
    val threadRef: MessageThreadRef? = null,
) {
    val isUser: Boolean get() = role == "user"
    val isLivePlaceholder: Boolean get() = id.startsWith("live:")
    val isOptimistic: Boolean get() = id.startsWith("optimistic-")
}

// MARK: - API 响应模型

@Serializable
data class BotsResponse(
    val bots: List<WireBot> = emptyList(),
    val groups: List<WireGroup> = emptyList(),
    val sections: List<String>? = null,
)

@Serializable
data class MessagePageResponse(
    val messages: List<WireMessage> = emptyList(),
    val hasMore: Boolean? = null,
    val activeLeafId: String? = null,
)

@Serializable
data class PairDeviceInfo(
    val id: String,
    val name: String,
)

@Serializable
data class PairResponse(
    val token: String,
    val device: PairDeviceInfo? = null,
    val serverName: String? = null,
)

@Serializable
data class UploadedAttachment(
    val path: String,
    val url: String? = null,
    val mime: String? = null,
    val bytes: Int? = null,
    val size: Int? = null,
    val name: String? = null,
) {
    val attachmentUrlPath: String
        get() = if (!url.isNullOrEmpty()) url else httpPath(path)

    companion object {
        fun httpPath(rawPath: String): String {
            val trimmed = rawPath.trim()
            if (trimmed.startsWith("http://", ignoreCase = true) ||
                trimmed.startsWith("https://", ignoreCase = true) ||
                trimmed.startsWith("/api/")
            ) {
                return trimmed
            }
            val normalized = trimmed.replace("\\", "/")
            val filename = normalized.substringAfterLast('/')
            return "/api/attachments/$filename"
        }
    }
}

@Serializable
data class SendMessageReceipt(
    val ok: Boolean? = null,
    val queued: Boolean? = null,
    val queueId: String? = null,
    val reason: String? = null,
    val blockedBy: String? = null,
    val threadId: String? = null,
    val message: WireMessage? = null,
)

@Serializable
data class SteerQueueReceipt(
    val ok: Boolean? = null,
    val steered: Boolean? = null,
    val queued: Boolean? = null,
    val blockedBy: String? = null,
    val threadId: String? = null,
    val messages: List<WireMessage>? = null,
    val queueIds: List<String>? = null,
)

@Serializable
data class GroupUpdateResponse(
    val group: WireGroup? = null,
)

@Serializable
data class BotCreateResponse(
    val bot: WireBot,
    val paused: Boolean? = null,
)

@Serializable
data class BotEnvelope(
    val bot: WireBot? = null,
)

// MARK: - 关联应用（Connectors / MCP）

@Serializable
data class ToolkitCard(
    val slug: String,
    val label: String,
    val blurb: String = "",
    val logo: String? = null,
    val noAuth: Boolean? = null,
    val domain: String? = null,
    val categories: List<String>? = null,
)

@Serializable
data class ConnectedAccountSummary(
    val id: String,
    val alias: String? = null,
    val status: String = "ACTIVE",
)

@Serializable
data class ConnectorServiceState(
    val connected: Boolean = false,
    val pending: Boolean? = null,
    val status: String? = null,
    val accounts: List<ConnectedAccountSummary>? = null,
)

@Serializable
data class ConnectorCatalogResponse(
    val configured: Boolean? = null,
    val mode: String? = null,
    val source: String? = null,
    val cards: List<ToolkitCard> = emptyList(),
)

@Serializable
data class ConnectorConnectedResponse(
    val configured: Boolean? = null,
    val services: Map<String, ConnectorServiceState> = emptyMap(),
)

@Serializable
data class ConnectorSuggestionsResponse(
    val cards: List<ToolkitCard>? = null,
)

@Serializable
data class ConnectorAuthorizeResponse(
    val url: String? = null,
    val error: String? = null,
)

@Serializable
data class MCPServerSummary(
    val name: String,
    val url: String? = null,
    val command: String? = null,
    val args: List<String>? = null,
    val enabled: Boolean? = null,
    val bot: String? = null,
    val connected: Boolean? = null,
    val status: String? = null,
) {
    val isChromeHomeBridge: Boolean
        get() = name.startsWith("chrome_home_") || (args?.any { it.contains("chrome_profile_mcp.py") } == true)

    val chromeHomeSlot: String
        get() = argValueAfter("--slot")?.takeIf { it.isNotEmpty() }
            ?: if (name.startsWith("chrome_home_")) name.removePrefix("chrome_home_") else name

    val chromeHomeLabel: String
        get() = argValueAfter("--label")?.takeIf { it.isNotEmpty() } ?: chromeHomeSlot

    val chromeHomePort: Int?
        get() = argValueAfter("--port")?.toIntOrNull()

    val chromeHomeScriptPath: String?
        get() = args?.firstOrNull { it.contains("chrome_profile_mcp.py") }

    private fun argValueAfter(flag: String): String? {
        val list = args ?: return null
        val idx = list.indexOf(flag)
        return if (idx >= 0 && idx + 1 < list.size) list[idx + 1] else null
    }
}

@Serializable
data class MCPServersResponse(
    val servers: List<MCPServerSummary>? = null,
)

// MARK: - 引擎实例与模型目录

@Serializable
data class WireInstanceSnapshot(
    val state: String,
    val reason: String? = null,
)

@Serializable
data class WireModelVariant(
    val id: String,
    val label: String,
)

@Serializable
data class WireModelOption(
    val id: String,
    val label: String,
    val contextWindow: Int? = null,
    val effortLevels: List<String>? = null,
    val variants: List<WireModelVariant>? = null,
) {
    val isFastTier: Boolean
        get() = id.contains("+priority") || label.contains("fast", ignoreCase = true)
}

@Serializable
data class WireInstanceModels(
    @SerialName("default")
    val defaultModel: String? = null,
    val options: List<WireModelOption> = emptyList(),
)

@Serializable
data class WireInstanceCapabilities(
    val effortLevels: List<String>? = null,
    val modelVariants: Boolean? = null,
)

@Serializable
data class WireInstance(
    val instanceId: String,
    val driverKind: String? = null,
    val displayName: String,
    val snapshot: WireInstanceSnapshot? = null,
    val models: WireInstanceModels? = null,
    val capabilities: WireInstanceCapabilities? = null,
) {
    val isAvailable: Boolean
        get() {
            val s = snapshot?.state?.lowercase().orEmpty()
            return s == "available" || s == "ready" || s == "authenticated"
        }
}

@Serializable
data class InstancesResponse(
    val instances: List<WireInstance> = emptyList(),
)

// MARK: - 服务器档案

@Serializable
data class ServerProfile(
    val id: String,
    val name: String,
    val baseURL: String,
    val fallbackURLs: List<String> = emptyList(),
    val deviceId: String? = null,
) {
    val allCandidateUrls: List<String>
        get() {
            val seen = LinkedHashSet<String>()
            val out = mutableListOf<String>()
            for (u in listOf(baseURL) + fallbackURLs) {
                val cleaned = u.trim().trimEnd('/')
                if (cleaned.isNotEmpty() && seen.add(cleaned.lowercase())) {
                    out.add(cleaned)
                }
            }
            return out
        }
}

// MARK: - SSE 实时事件与帧

@Serializable
data class RuntimeEvent(
    val eventId: String,
    val provider: String? = null,
    val threadId: String,
    val createdAt: String? = null,
    val turnId: String? = null,
    val itemId: String? = null,
    val requestId: String? = null,
    val botId: String? = null,
    val type: String,
    val streamKind: String? = null,
    val delta: String? = null,
    val itemType: String? = null,
    val text: String? = null,
    val ok: Boolean? = null,
    val terminal: Boolean? = null,
    val title: String? = null,
    val message: String? = null,
)

sealed interface ServerFrame {
    data class Hello(val cursor: String, val resumed: Boolean) : ServerFrame
    data class Message(val threadId: String, val message: WireMessage) : ServerFrame
    data class MessagePatch(val threadId: String, val message: WireMessage) : ServerFrame
    data class Bot(val bot: WireBot) : ServerFrame
    data class BotDeleted(val botId: String) : ServerFrame
    data class Group(val group: WireGroup) : ServerFrame
    data class GroupDeleted(val groupId: String) : ServerFrame
    data class Sections(val sections: List<String>) : ServerFrame
    data class BotsOrder(val botIds: List<String>) : ServerFrame
    data class GroupsOrder(val groupIds: List<String>) : ServerFrame
    data class Runtime(val event: RuntimeEvent) : ServerFrame
    data class Screen(
        val botId: String,
        val threadId: String,
        val surface: String? = null,
        val png: String,
        val mime: String? = null,
    ) : ServerFrame
    data class Unknown(val kind: String) : ServerFrame

    companion object {
        fun decode(rawJson: String, json: Json = WireJson): ServerFrame? {
            val obj = runCatching { json.decodeFromString<JsonObject>(rawJson) }.getOrNull() ?: return null
            val kind = obj["kind"]?.jsonPrimitive?.contentOrNull ?: return null
            return runCatching {
                when (kind) {
                    "hello" -> Hello(
                        cursor = obj["cursor"]?.jsonPrimitive?.contentOrNull.orEmpty(),
                        resumed = obj["resumed"]?.jsonPrimitive?.booleanOrNull ?: false,
                    )
                    "message" -> {
                        val tid = obj["threadId"]?.jsonPrimitive?.contentOrNull ?: return null
                        val msgEl = obj["message"] ?: return null
                        Message(tid, json.decodeFromJsonElement<WireMessage>(msgEl))
                    }
                    "message.patch" -> {
                        val tid = obj["threadId"]?.jsonPrimitive?.contentOrNull ?: return null
                        val msgEl = obj["message"] ?: return null
                        MessagePatch(tid, json.decodeFromJsonElement<WireMessage>(msgEl))
                    }
                    "bot" -> {
                        val botEl = obj["bot"] ?: return null
                        Bot(json.decodeFromJsonElement<WireBot>(botEl))
                    }
                    "bot.deleted" -> {
                        val bid = obj["botId"]?.jsonPrimitive?.contentOrNull ?: return null
                        BotDeleted(bid)
                    }
                    "group" -> {
                        val grpEl = obj["group"] ?: return null
                        Group(json.decodeFromJsonElement<WireGroup>(grpEl))
                    }
                    "group.deleted" -> {
                        val gid = obj["groupId"]?.jsonPrimitive?.contentOrNull ?: return null
                        GroupDeleted(gid)
                    }
                    "sections" -> {
                        val list = obj["sections"]?.jsonArray?.mapNotNull { it.jsonPrimitive.contentOrNull }.orEmpty()
                        Sections(list)
                    }
                    "bots.order" -> {
                        val list = obj["botIds"]?.jsonArray?.mapNotNull { it.jsonPrimitive.contentOrNull }.orEmpty()
                        BotsOrder(list)
                    }
                    "groups.order" -> {
                        val list = obj["groupIds"]?.jsonArray?.mapNotNull { it.jsonPrimitive.contentOrNull }.orEmpty()
                        GroupsOrder(list)
                    }
                    "runtime" -> {
                        val evEl = obj["event"] ?: return null
                        Runtime(json.decodeFromJsonElement<RuntimeEvent>(evEl))
                    }
                    "screen" -> {
                        val bid = obj["botId"]?.jsonPrimitive?.contentOrNull.orEmpty()
                        val tid = obj["threadId"]?.jsonPrimitive?.contentOrNull.orEmpty()
                        val surface = obj["surface"]?.jsonPrimitive?.contentOrNull
                        val png = obj["png"]?.jsonPrimitive?.contentOrNull.orEmpty()
                        val mime = obj["mime"]?.jsonPrimitive?.contentOrNull
                        Screen(bid, tid, surface, png, mime)
                    }
                    else -> Unknown(kind)
                }
            }.getOrNull()
        }
    }
}

// MARK: - Bot 屏幕、工作位置与云电脑管理模型

@Serializable
data class ServerComputerBoxConfig(
    val configured: Boolean? = null,
    val included: Boolean? = null,
)

@Serializable
data class ServerComputerVpsConfig(
    val configured: Boolean? = null,
    val sshAlias: String? = null,
)

@Serializable
data class ServerComputerLocalVmConfig(
    val mode: String? = null,
    val maxInstances: Int? = null,
)

@Serializable
data class ServerComputerFeaturesConfig(
    val browser: Boolean? = null,
)

@Serializable
data class WireBrowserProfile(
    val id: String,
    val name: String,
    val browser: String? = null,
)

@Serializable
data class ServerComputerConfig(
    val computerName: String? = null,
    val box: ServerComputerBoxConfig? = null,
    val vps: ServerComputerVpsConfig? = null,
    val localVm: ServerComputerLocalVmConfig? = null,
    val features: ServerComputerFeaturesConfig? = null,
    val browserProfiles: List<WireBrowserProfile>? = null,
)

@Serializable
data class BotComputerBoxInfo(
    val boxId: String? = null,
    val state: String? = null,
    val name: String? = null,
)

@Serializable
data class BotTeamComputerInfo(
    val id: String,
    val name: String,
)

@Serializable
data class BotComputerStatus(
    val surface: String? = null,
    val backend: String? = null,
    val configured: Boolean? = null,
    val ready: Boolean? = null,
    val container: String? = null,
    val imageMatches: Boolean? = null,
    val managed: Boolean? = null,
    val problem: String? = null,
    val state: String? = null,
    val box: BotComputerBoxInfo? = null,
    val teamComputer: BotTeamComputerInfo? = null,
)

@Serializable
data class BotComputerControlSnapshot(
    val held: Boolean? = null,
    val helpReason: String? = null,
    val heldSinceMs: Double? = null,
    val owned: Boolean? = null,
    val acquired: Boolean? = null,
    val released: Boolean? = null,
)

@Serializable
data class LocalVmStatus(
    val mode: String? = null,
    val container: String? = null,
    val ready: Boolean? = null,
    val desktopReady: Boolean? = null,
    val resumable: Boolean? = null,
    val image: Boolean? = null,
    val create_supported: Boolean? = null,
    val managed: Boolean? = null,
    val problem: String? = null,
    val viewer_url: String? = null,
    val target_key: String? = null,
)

@Serializable
data class ComputerScreenshotResponse(
    val png: String? = null,
    val format: String? = null,
)

@Serializable
data class LocalVmScreenshotResponse(
    val image: String? = null,
)

@Serializable
data class ComputerJoinResponse(
    val joinUrl: String? = null,
    val socketPath: String? = null,
    val password: String? = null,
)

@Serializable
data class BotComputerRow(
    val botId: String,
    val threadId: String? = null,
    val kind: String = "auto",
    val autoKind: String? = null,
    val computerId: String? = null,
    val name: String? = null,
    val state: String = "unknown",
    val stateAt: Double? = null,
    val teamComputerId: String? = null,
    val boxId: String? = null,
)

@Serializable
data class BotComputersPayload(
    val now: Double? = null,
    val rows: List<BotComputerRow> = emptyList(),
)

@Serializable
data class ManagedBoatInstance(
    val boxId: String,
    val name: String = "",
    val state: String = "unknown",
    val ownerBotId: String? = null,
    val ownerName: String? = null,
    val orphaned: Boolean? = null,
    val inUse: Boolean? = null,
)

@Serializable
data class ManagedBoatsPayload(
    val configured: Boolean? = null,
    val available: Boolean? = null,
    val problem: String? = null,
    val instances: List<ManagedBoatInstance> = emptyList(),
)

@Serializable
data class ManagedVpsInstance(
    val containerName: String,
    val name: String? = null,
    val alias: String? = null,
    val state: String? = null,
    val running: Boolean? = null,
    val ownerBotId: String? = null,
    val ownerName: String? = null,
)

@Serializable
data class ManagedVpsPayload(
    val configured: Boolean? = null,
    val available: Boolean? = null,
    val problem: String? = null,
    val instances: List<ManagedVpsInstance> = emptyList(),
)

@Serializable
data class LocalVmInventoryInstance(
    val botId: String? = null,
    val botName: String? = null,
    val targetKey: String? = null,
    val container: String? = null,
    val ready: Boolean? = null,
    val problem: String? = null,
)

@Serializable
data class LocalVmInventoryPayload(
    val available: Boolean? = null,
    val maxInstances: Int? = null,
    val problem: String? = null,
    val instances: List<LocalVmInventoryInstance> = emptyList(),
)

// MARK: - 本机桌面画面与内置浏览器实时流模型

@Serializable
data class HostScreenResponse(
    val png: String? = null,
    val mime: String? = null,
    val at: Double? = null,
    val host: String? = null,
)

@Serializable
data class BrowserLiveTab(
    val tabId: String,
    val title: String? = null,
    val url: String? = null,
    val active: Boolean? = null,
)

sealed interface BrowserLiveEvent {
    data class Ready(val viewerId: String) : BrowserLiveEvent
    data class Frame(
        val seq: Int,
        val data: String,
        val format: String,
        val deviceWidth: Int,
        val deviceHeight: Int,
    ) : BrowserLiveEvent
    data class Control(val held: Boolean, val owned: Boolean, val controlling: Boolean) : BrowserLiveEvent
    data class Url(val url: String) : BrowserLiveEvent
    data class Tabs(val tabs: List<BrowserLiveTab>) : BrowserLiveEvent
    data class Waiting(val reason: String) : BrowserLiveEvent
    data class Error(val message: String, val retryable: Boolean, val asleep: Boolean) : BrowserLiveEvent
    data object Heartbeat : BrowserLiveEvent

    companion object {
        fun decode(eventName: String?, rawJson: String, json: Json = WireJson): BrowserLiveEvent? {
            val obj = runCatching { json.decodeFromString<JsonObject>(rawJson) }.getOrNull() ?: return null
            val kind = eventName ?: obj["type"]?.jsonPrimitive?.contentOrNull ?: return null
            return when (kind) {
                "ready" -> {
                    val vid = obj["viewerId"]?.jsonPrimitive?.contentOrNull?.takeIf { it.isNotEmpty() } ?: return null
                    Ready(vid)
                }
                "frame" -> {
                    val seq = obj["seq"]?.jsonPrimitive?.intOrNull ?: return null
                    val data = obj["data"]?.jsonPrimitive?.contentOrNull?.takeIf { it.isNotEmpty() } ?: return null
                    val format = obj["format"]?.jsonPrimitive?.contentOrNull ?: "jpeg"
                    val meta = obj["metadata"] as? JsonObject
                    val w = meta?.get("deviceWidth")?.jsonPrimitive?.intOrNull ?: 1280
                    val h = meta?.get("deviceHeight")?.jsonPrimitive?.intOrNull ?: 800
                    Frame(seq, data, format, w.coerceAtLeast(1), h.coerceAtLeast(1))
                }
                "control" -> Control(
                    held = obj["held"]?.jsonPrimitive?.booleanOrNull ?: false,
                    owned = obj["owned"]?.jsonPrimitive?.booleanOrNull ?: false,
                    controlling = obj["controlling"]?.jsonPrimitive?.booleanOrNull ?: false,
                )
                "url" -> Url(obj["url"]?.jsonPrimitive?.contentOrNull.orEmpty())
                "tabs" -> {
                    val tabsEl = obj["tabs"]
                    val parsed = if (tabsEl != null) {
                        runCatching { json.decodeFromJsonElement<List<BrowserLiveTab>>(tabsEl) }.getOrDefault(emptyList())
                    } else emptyList()
                    Tabs(parsed)
                }
                "waiting" -> Waiting(obj["reason"]?.jsonPrimitive?.contentOrNull ?: "busy")
                "error" -> Error(
                    message = obj["message"]?.jsonPrimitive?.contentOrNull ?: "浏览器实时画面中断",
                    retryable = obj["retryable"]?.jsonPrimitive?.booleanOrNull ?: true,
                    asleep = obj["asleep"]?.jsonPrimitive?.booleanOrNull ?: false,
                )
                "heartbeat" -> Heartbeat
                else -> null
            }
        }
    }
}
