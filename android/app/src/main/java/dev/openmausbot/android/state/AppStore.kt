package dev.openmausbot.android.state

import android.content.Context
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.media.MediaPlayer
import android.os.Build
import android.util.Base64
import android.util.LruCache
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import dev.openmausbot.android.core.models.*
import dev.openmausbot.android.core.network.APIClient
import dev.openmausbot.android.core.network.GroupPatchPayload
import dev.openmausbot.android.core.network.OpenMausBotApiException
import dev.openmausbot.android.core.pairing.PairingInvite
import dev.openmausbot.android.core.state.ConcurrentLiveReplyEngine
import dev.openmausbot.android.core.text.AttachmentMarkup
import dev.openmausbot.android.core.text.ParsedInlineAttachment
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Deferred
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.Job
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.async
import kotlinx.coroutines.coroutineScope
import kotlinx.coroutines.delay
import kotlinx.coroutines.flow.Flow
import kotlinx.coroutines.isActive
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import kotlinx.serialization.json.JsonObject
import java.io.File
import java.util.UUID

enum class AppAppearance(val wireName: String, val label: String) {
    SYSTEM("system", "跟随系统"),
    DAYLIGHT("daylight", "浅色（Daylight）"),
    MIDNIGHT("midnight", "午夜（Midnight）");

    companion object {
        fun fromWire(raw: String?): AppAppearance =
            entries.firstOrNull { it.wireName == raw } ?: SYSTEM
    }
}

sealed interface ConnectionState {
    data object Disconnected : ConnectionState
    data object Connecting : ConnectionState
    data object Connected : ConnectionState
    data class Reconnecting(val reason: String? = null) : ConnectionState
}

sealed interface ChatTarget {
    val id: String

    data class Bot(val botId: String) : ChatTarget {
        override val id: String get() = "bot:$botId"
    }

    data class Group(val groupId: String) : ChatTarget {
        override val id: String get() = "group:$groupId"
    }
}

/** 当 Bot 正在发言时用户追加的补充消息（已上传至服务端排队，支持自动插话、打断立刻发或撤回编辑）。 */
data class PendingQueuedMessage(
    val queueId: String,
    val threadId: String,
    val text: String,
    val sendId: String?,
    val steering: Boolean = false,
    val hint: String? = null,
)

/** 发送最终失败的消息占位（绝不静默消失，支持一键原样幂等重发、回填编辑或删除）。 */
data class FailedSendItem(
    val sendId: String,
    val target: ChatTarget,
    val threadId: String,
    val text: String,
    val attachments: List<ParsedInlineAttachment>,
    val replyToId: String?,
    val mentions: List<String>?,
    val errorMessage: String,
    val createdAt: Double,
)

/** 实时 SSE 画面帧缓存。 */
data class LiveScreenFrame(
    val bitmap: Bitmap,
    val surface: String?,
    val atMs: Long,
)

/**
 * 全局应用状态中心（1:1 复刻 iOS `AppStore.swift`）：
 * 负责多服务器配对与局域网竞速直连、SSE 逐字节实时事件流、发消息防断流保底同步、
 * 多 Bot 真并发流式气泡、换模型与全员提速、关联应用 OAuth 与图片/语音缓存。
 */
class AppStore(context: Context) {
    private val appContext = context.applicationContext
    private val vault = LocalVault(appContext)
    private val scope = CoroutineScope(SupervisorJob() + Dispatchers.Main.immediate)

    // MARK: - 持久化配置
    var profiles by mutableStateOf<List<ServerProfile>>(emptyList())
        private set
    var activeProfileId by mutableStateOf<String?>(null)
        private set
    var appearance by mutableStateOf(AppAppearance.SYSTEM)
        private set
    var preferredHeroBotId by mutableStateOf<String?>(null)
        private set
    var localMascotShapes by mutableStateOf<Map<String, String>>(emptyMap())
        private set
    var hostScreenUrl by mutableStateOf("")
        private set
    var hostScreenToken by mutableStateOf("")
        private set
    var liveScreenFramesByBot by mutableStateOf<Map<String, LiveScreenFrame>>(emptyMap())
        private set
    private var liveScreensEnabled = false

    // MARK: - 业务状态
    var connectionState by mutableStateOf<ConnectionState>(ConnectionState.Disconnected)
        private set
    var bots by mutableStateOf<List<WireBot>>(emptyList())
        private set
    var groups by mutableStateOf<List<WireGroup>>(emptyList())
        private set
    var sections by mutableStateOf<List<String>>(emptyList())
        private set
    var instances by mutableStateOf<List<WireInstance>>(emptyList())
        private set
    var loadingInstances by mutableStateOf(false)
        private set
    var activeEndpointUrl by mutableStateOf<String?>(null)
        private set
    var activeEndpointRttMs by mutableStateOf<Int?>(null)
        private set
    var pendingThinkingThreads by mutableStateOf<Set<String>>(emptySet())
        private set
    var pendingQueuedByThread by mutableStateOf<Map<String, List<PendingQueuedMessage>>>(emptyMap())
        private set
    var failedSendsByThread by mutableStateOf<Map<String, List<FailedSendItem>>>(emptyMap())
        private set
    var serverComputerConfig by mutableStateOf<ServerComputerConfig?>(null)
        private set
    var messagesByThread by mutableStateOf<Map<String, List<WireMessage>>>(emptyMap())
        private set
    var hasMoreByThread by mutableStateOf<Map<String, Boolean>>(emptyMap())
        private set
    var loadingOlderThreads by mutableStateOf<Set<String>>(emptySet())
        private set
    var liveRevision by mutableIntStateOf(0)
        private set
    /** 按会话 threadId 精准隔离的流式修订号，彻底避免后台其他群发言触发当前聊天页高频重组。 */
    var liveRevisionByThread by mutableStateOf<Map<String, Int>>(emptyMap())
        private set

    fun threadRevision(threadId: String): Int = liveRevisionByThread[threadId] ?: 0

    private fun bumpThreadRevision(threadId: String) {
        if (threadId.isEmpty()) return
        val next = (liveRevisionByThread[threadId] ?: 0) + 1
        liveRevisionByThread = liveRevisionByThread + (threadId to next)
    }

    // MARK: - 关联应用（Connectors / MCP）
    var connectorCatalog by mutableStateOf<List<ToolkitCard>>(emptyList())
        private set
    var connectorStates by mutableStateOf<Map<String, ConnectorServiceState>>(emptyMap())
        private set
    var connectorSuggestions by mutableStateOf<List<ToolkitCard>>(emptyList())
        private set
    var mcpServers by mutableStateOf<List<MCPServerSummary>>(emptyList())
        private set
    var connectorsConfigured by mutableStateOf(true)
        private set
    var loadingConnectors by mutableStateOf(false)
        private set

    var pendingInvite by mutableStateOf<PairingInvite?>(null)
    var bannerError by mutableStateOf<String?>(null)
    var speakingMessageId by mutableStateOf<String?>(null)
        private set

    private var apiClient: APIClient? = null
    private val liveEngine = ConcurrentLiveReplyEngine()
    private var sseJob: Job? = null
    private var liveFlushJob: Job? = null
    private val pendingLiveFlushThreads = HashSet<String>()
    private var sseCursor: String? = null
    private var mediaPlayer: MediaPlayer? = null

    private val imageCache = LruCache<String, Bitmap>(160)
    private val inlineBase64BitmapCache = LruCache<String, Bitmap>(48)
    private val inFlightImages = HashMap<String, Deferred<Bitmap?>>()

    val activeProfile: ServerProfile?
        get() = profiles.firstOrNull { it.id == activeProfileId } ?: profiles.firstOrNull()

    val isPaired: Boolean
        get() {
            val profile = activeProfile ?: return false
            return !vault.loadToken(profile.id).isNullOrEmpty()
        }

    val heroBot: WireBot?
        get() = preferredHeroBotId?.let { id -> bots.firstOrNull { it.id == id } }
            ?: bots.firstOrNull { it.pinned == true }
            ?: bots.firstOrNull()

    val connectedAppsCount: Int
        get() {
            val c = connectorStates.values.count { it.connected }
            val m = mcpServers.count { it.connected == true || it.status.equals("connected", ignoreCase = true) }
            return c + m
        }

    val availableInstances: List<WireInstance>
        get() {
            val ready = instances.filter { it.isAvailable }
            return ready.ifEmpty { instances }
        }

    init {
        profiles = vault.loadProfiles()
        activeProfileId = vault.loadActiveProfileId() ?: profiles.firstOrNull()?.id
        appearance = AppAppearance.fromWire(vault.loadAppearance())
        preferredHeroBotId = vault.loadHeroBotId()
        localMascotShapes = vault.loadLocalShapes()
        hostScreenUrl = vault.loadHostScreenUrl()
        hostScreenToken = vault.loadHostScreenToken()
    }

    fun saveHostScreenConfig(url: String, token: String) {
        val cleanUrl = url.trim()
        val cleanToken = token.trim()
        hostScreenUrl = cleanUrl
        hostScreenToken = cleanToken
        vault.saveHostScreenUrl(cleanUrl)
        vault.saveHostScreenToken(cleanToken)
    }

    fun setLiveScreensEnabled(enabled: Boolean) {
        if (liveScreensEnabled == enabled) return
        liveScreensEnabled = enabled
        if (apiClient != null && sseJob?.isActive == true) {
            startEventStreamLoop()
        }
    }

    fun updateAppearance(next: AppAppearance) {
        appearance = next
        vault.saveAppearance(next.wireName)
    }

    fun localMascotShape(botId: String): String? = localMascotShapes[botId]

    fun saveLocalMascotShape(shapeId: String, botId: String) {
        val updated = localMascotShapes.toMutableMap().apply { put(botId, shapeId) }
        localMascotShapes = updated
        vault.saveLocalShapes(updated)
    }

    fun otherUnreadCount(excluding: ChatTarget): Int {
        var total = 0
        for (g in groups) {
            if (g.dm == true || !g.unread) continue
            if (excluding is ChatTarget.Group && excluding.groupId == g.id) continue
            total++
        }
        for (b in bots) {
            if (!b.unread) continue
            if (excluding is ChatTarget.Bot && excluding.botId == b.id) continue
            total++
        }
        return total
    }

    fun lastActivityTimestamp(target: ChatTarget): Double = when (target) {
        is ChatTarget.Bot -> {
            val bot = bots.firstOrNull { it.id == target.botId }
            if (bot == null) 0.0 else {
                messagesByThread[bot.threadId]?.lastOrNull { it.kind == "text" || it.kind == "options" }?.at
                    ?: bot.tasks?.mapNotNull { it.updatedAt }?.maxOrNull()
                    ?: 0.0
            }
        }
        is ChatTarget.Group -> {
            val group = groups.firstOrNull { it.id == target.groupId }
            if (group == null) 0.0 else {
                messagesByThread[group.threadId]?.lastOrNull { it.kind == "text" || it.kind == "options" }?.at
                    ?: group.tasks?.mapNotNull { it.updatedAt }?.maxOrNull()
                    ?: group.createdAt
                    ?: 0.0
            }
        }
    }

    // MARK: - 生命周期

    fun bootstrap() {
        val profile = activeProfile
        val token = profile?.let { vault.loadToken(it.id) }
        if (profile == null || token.isNullOrEmpty()) {
            connectionState = ConnectionState.Disconnected
            return
        }
        scope.launch { connect(profile, token) }
    }

    fun handleIncomingUri(rawUri: String) {
        PairingInvite.parse(rawUri)?.let { pendingInvite = it }
    }

    fun onAppForeground() {
        if (!isPaired) return
        scope.launch {
            val profile = activeProfile ?: return@launch
            val token = vault.loadToken(profile.id) ?: return@launch
            val client = apiClient
            if (client == null) {
                connect(profile, token)
            } else {
                // 前台恢复或 Wi-Fi/5G 切换后先快检当前线路是否仍可达；失联即刻竞速切线！
                val rtt = client.measureHealthRttMs()
                if (rtt != null) {
                    activeEndpointRttMs = rtt
                    if (sseJob?.isActive != true) {
                        startEventStreamLoop()
                    }
                    runCatching { refreshSnapshot() }
                } else {
                    connect(profile, token)
                }
            }
        }
    }

    fun onAppBackground() {
        sseJob?.cancel()
        sseJob = null
    }

    // MARK: - 配对与服务器切换

    suspend fun pair(baseUrl: String, fallbackUrls: List<String> = emptyList(), code: String, name: String? = null) {
        val candidates = (listOf(baseUrl) + fallbackUrls).distinct()
        val chosen = APIClient.selectReachableUrl(candidates) ?: baseUrl
        val client = APIClient(chosen)
        val deviceName = "${Build.MANUFACTURER} ${Build.MODEL}".trim().ifEmpty { "Android" }
        val response = client.pair(code.trim(), deviceName)

        val hostName = runCatching { java.net.URI(chosen).host }.getOrNull() ?: "OpenMausBot"
        val profileName = name?.trim()?.takeIf { it.isNotEmpty() } ?: response.serverName ?: hostName
        val profile = ServerProfile(
            id = UUID.randomUUID().toString(),
            name = profileName,
            baseURL = chosen,
            fallbackURLs = candidates.filter { !it.equals(chosen, ignoreCase = true) },
            deviceId = response.device?.id,
        )
        vault.saveToken(profile.id, response.token)

        val nextProfiles = listOf(profile) + profiles.filterNot { it.baseURL.equals(profile.baseURL, ignoreCase = true) }
        profiles = nextProfiles
        activeProfileId = profile.id
        vault.saveProfiles(nextProfiles)
        vault.saveActiveProfileId(profile.id)
        pendingInvite = null

        connect(profile, response.token)
    }

    suspend fun switchServer(profile: ServerProfile) {
        val token = vault.loadToken(profile.id) ?: return
        activeProfileId = profile.id
        vault.saveActiveProfileId(profile.id)
        sseCursor = null
        liveEngine.reset()
        messagesByThread = emptyMap()
        pendingQueuedByThread = emptyMap()
        failedSendsByThread = emptyMap()
        serverComputerConfig = null
        connect(profile, token)
    }

    fun signOutCurrentServer() {
        sseJob?.cancel()
        sseJob = null
        sseCursor = null
        activeProfile?.let { cur ->
            vault.deleteToken(cur.id)
            val next = profiles.filterNot { it.id == cur.id }
            profiles = next
            activeProfileId = next.firstOrNull()?.id
            vault.saveProfiles(next)
            vault.saveActiveProfileId(activeProfileId)
        }
        apiClient = null
        activeEndpointUrl = null
        activeEndpointRttMs = null
        bots = emptyList()
        groups = emptyList()
        messagesByThread = emptyMap()
        pendingQueuedByThread = emptyMap()
        failedSendsByThread = emptyMap()
        serverComputerConfig = null
        hasMoreByThread = emptyMap()
        liveEngine.reset()
        connectionState = ConnectionState.Disconnected
    }

    suspend fun addFallbackEndpoint(rawAddress: String) {
        val normalized = PairingInvite.normalizeServerUrl(rawAddress) ?: throw OpenMausBotApiException.InvalidUrl()
        val cur = activeProfile ?: throw OpenMausBotApiException.Unauthorized("尚未连接服务器")
        val token = vault.loadToken(cur.id) ?: throw OpenMausBotApiException.Unauthorized("尚未连接服务器")
        if (!cur.baseURL.equals(normalized, ignoreCase = true)) {
            val nextFallbacks = listOf(normalized) + cur.fallbackURLs.filterNot { it.equals(normalized, ignoreCase = true) }
            val updated = cur.copy(fallbackURLs = nextFallbacks)
            val nextProfiles = profiles.map { if (it.id == cur.id) updated else it }
            profiles = nextProfiles
            vault.saveProfiles(nextProfiles)
            connect(updated, token)
        } else {
            connect(cur, token)
        }
    }

    fun removeFallbackEndpoint(url: String) {
        val cur = activeProfile ?: return
        val updated = cur.copy(fallbackURLs = cur.fallbackURLs.filterNot { it == url })
        val nextProfiles = profiles.map { if (it.id == cur.id) updated else it }
        profiles = nextProfiles
        vault.saveProfiles(nextProfiles)
    }

    suspend fun reselectFastestEndpoint() {
        val cur = activeProfile ?: return
        val token = vault.loadToken(cur.id) ?: return
        connect(cur, token)
    }

    // MARK: - 连接与实时 SSE 事件流

    private suspend fun connect(profile: ServerProfile, token: String) {
        sseJob?.cancel()
        sseJob = null
        connectionState = ConnectionState.Connecting

        val chosen = APIClient.selectReachableUrl(profile.allCandidateUrls) ?: profile.baseURL
        val client = APIClient(chosen, token)
        apiClient = client
        activeEndpointUrl = chosen
        activeEndpointRttMs = client.measureHealthRttMs()

        try {
            refreshSnapshot()
            startEventStreamLoop()
            scope.launch { loadInstances() }
            scope.launch { loadBrowserIsolationState() }
        } catch (e: OpenMausBotApiException.Unauthorized) {
            bannerError = e.message
            connectionState = ConnectionState.Disconnected
        } catch (e: Throwable) {
            bannerError = e.localizedMessage ?: "连接失败"
            connectionState = ConnectionState.Reconnecting(e.localizedMessage)
            startEventStreamLoop()
        }
    }

    suspend fun refreshSnapshot() {
        val client = apiClient ?: return
        val snap = client.fetchBotsAndGroups(messagesLimit = 40, tail = 1)
        bots = snap.bots.filter { it.hidden != true }
        groups = snap.groups
        sections = snap.sections.orEmpty()
        for (bot in bots) {
            bot.messages?.let { mergeTranscript(bot.threadId, it, bot.hasMore) }
        }
        for (group in groups) {
            group.messages?.let { mergeTranscript(group.threadId, it, group.hasMore) }
        }
        connectionState = ConnectionState.Connected
        bannerError = null
        liveRevision++
    }

    private fun startEventStreamLoop() {
        sseJob?.cancel()
        sseJob = scope.launch {
            var backoffMs = 1000L
            while (isActive) {
                val client = apiClient ?: return@launch
                try {
                    client.openEventStream(sseCursor, includeScreens = liveScreensEnabled).collect { envelope ->
                        backoffMs = 1000L
                        if (!envelope.id.isNullOrEmpty()) {
                            sseCursor = envelope.id
                        }
                        handleFrame(envelope.frame)
                    }
                    if (isActive) {
                        connectionState = ConnectionState.Reconnecting("连接中断，正在重连…")
                        delay(backoffMs)
                        backoffMs = (backoffMs * 2).coerceAtMost(12_000L)
                    }
                } catch (e: OpenMausBotApiException.Unauthorized) {
                    bannerError = e.message
                    connectionState = ConnectionState.Disconnected
                    return@launch
                } catch (e: Throwable) {
                    if (!isActive) break
                    connectionState = ConnectionState.Reconnecting("网络波动，重连中…")
                    delay(backoffMs)
                    backoffMs = (backoffMs * 2).coerceAtMost(12_000L)
                }
            }
        }
    }

    private suspend fun handleFrame(frame: ServerFrame) {
        when (frame) {
            is ServerFrame.Hello -> {
                if (frame.cursor.isNotEmpty()) sseCursor = frame.cursor
                connectionState = ConnectionState.Connected
                bannerError = null
                if (!frame.resumed) {
                    liveEngine.markStreamGap()
                    liveRevision++
                    if (liveRevisionByThread.isNotEmpty()) {
                        liveRevisionByThread = liveRevisionByThread.mapValues { (_, v) -> v + 1 }
                    }
                    runCatching { refreshSnapshot() }
                }
            }
            is ServerFrame.Message -> {
                if (!frame.message.isUser) {
                    pendingThinkingThreads = pendingThinkingThreads - frame.threadId
                } else {
                    consumePendingQueuedIfMatched(frame.threadId, frame.message)
                }
                liveEngine.noteSavedMessage(frame.threadId, frame.message)
                appendOrReplaceMessage(frame.threadId, frame.message)
                bumpThreadRevision(frame.threadId)
            }
            is ServerFrame.MessagePatch -> {
                appendOrReplaceMessage(frame.threadId, frame.message)
                bumpThreadRevision(frame.threadId)
            }
            is ServerFrame.Bot -> {
                val updated = frame.bot
                if (updated.hidden == true) {
                    bots = bots.filterNot { it.id == updated.id }
                    return
                }
                bots = if (bots.any { it.id == updated.id }) {
                    bots.map { if (it.id == updated.id) updated else it }
                } else {
                    listOf(updated) + bots
                }
                updated.messages?.let { mergeTranscript(updated.threadId, it, updated.hasMore) }
            }
            is ServerFrame.BotDeleted -> {
                bots = bots.filterNot { it.id == frame.botId }
            }
            is ServerFrame.Group -> {
                val updated = frame.group
                groups = if (groups.any { it.id == updated.id }) {
                    groups.map { if (it.id == updated.id) updated else it }
                } else {
                    listOf(updated) + groups
                }
                updated.messages?.let { mergeTranscript(updated.threadId, it, updated.hasMore) }
            }
            is ServerFrame.GroupDeleted -> {
                groups = groups.filterNot { it.id == frame.groupId }
            }
            is ServerFrame.Sections -> sections = frame.sections
            is ServerFrame.BotsOrder -> {
                val order = frame.botIds.withIndex().associate { (idx, id) -> id to idx }
                bots = bots.sortedBy { order[it.id] ?: Int.MAX_VALUE }
            }
            is ServerFrame.GroupsOrder -> {
                val order = frame.groupIds.withIndex().associate { (idx, id) -> id to idx }
                groups = groups.sortedBy { order[it.id] ?: Int.MAX_VALUE }
            }
            is ServerFrame.Runtime -> {
                val event = frame.event
                liveEngine.apply(event)
                if (event.type == "content.delta") {
                    pendingThinkingThreads = pendingThinkingThreads - event.threadId
                    scheduleLiveFlush(event.threadId)
                } else {
                    if (event.type == "turn.completed" || event.type == "runtime.error" || event.type == "session.exited") {
                        pendingThinkingThreads = pendingThinkingThreads - event.threadId
                    }
                    bumpThreadRevision(event.threadId)
                }
            }
            is ServerFrame.Screen -> {
                if (frame.botId.isNotEmpty() && frame.png.isNotEmpty()) {
                    decodeBase64Bitmap(frame.png)?.let { bmp ->
                        liveScreenFramesByBot = liveScreenFramesByBot + (
                            frame.botId to LiveScreenFrame(bmp, frame.surface, System.currentTimeMillis())
                        )
                    }
                }
            }
            is ServerFrame.Unknown -> Unit
        }
    }

    private fun scheduleLiveFlush(threadId: String) {
        if (threadId.isNotEmpty()) {
            pendingLiveFlushThreads.add(threadId)
        }
        if (liveFlushJob?.isActive == true) return
        liveFlushJob = scope.launch {
            delay(65L)
            liveFlushJob = null
            if (pendingLiveFlushThreads.isNotEmpty()) {
                val updated = liveRevisionByThread.toMutableMap()
                for (tid in pendingLiveFlushThreads) {
                    updated[tid] = (updated[tid] ?: 0) + 1
                }
                pendingLiveFlushThreads.clear()
                liveRevisionByThread = updated
            }
        }
    }

    // MARK: - 聊天读写与防断流同步

    fun displayedMessages(target: ChatTarget): List<WireMessage> {
        val threadId: String
        val resolver: (String?) -> MessageSpeaker?
        when (target) {
            is ChatTarget.Bot -> {
                val bot = bots.firstOrNull { it.id == target.botId } ?: return emptyList()
                threadId = bot.threadId
                resolver = { MessageSpeaker(bot.id, bot.name, bot.color) }
            }
            is ChatTarget.Group -> {
                val group = groups.firstOrNull { it.id == target.groupId } ?: return emptyList()
                threadId = group.threadId
                val map = bots.associateBy { it.id }
                resolver = { botId ->
                    val id = botId ?: group.busyBotId
                    id?.let { map[it] }?.let { MessageSpeaker(it.id, it.name, it.color) }
                }
            }
        }
        // 仅订阅当前会话修订号，其他群流式输出零触发当前聊天重组
        val rev = liveRevisionByThread[threadId] ?: 0
        if (rev < 0) return emptyList()
        val saved = messagesByThread[threadId].orEmpty()
        val live = liveEngine.liveMessages(threadId, saved, resolver)
        return if (live.isEmpty()) saved else (saved + live)
    }

    suspend fun ensureThreadLoaded(threadId: String) {
        val client = apiClient ?: return
        runCatching { client.fetchThreadMessages(threadId, limit = 40) }.getOrNull()?.let { page ->
            mergeTranscript(threadId, page.messages, page.hasMore)
        }
    }

    suspend fun loadOlderMessages(threadId: String): Int {
        val client = apiClient ?: return 0
        if (hasMoreByThread[threadId] != true || loadingOlderThreads.contains(threadId)) return 0
        val oldestId = messagesByThread[threadId]?.firstOrNull()?.id ?: return 0
        loadingOlderThreads = loadingOlderThreads + threadId
        return try {
            val page = client.fetchThreadMessages(threadId, before = oldestId, limit = 40)
            val existing = messagesByThread[threadId].orEmpty()
            val existingIds = existing.mapTo(HashSet()) { it.id }
            val prepended = page.messages.filterNot { existingIds.contains(it.id) }
            if (prepended.isNotEmpty()) {
                messagesByThread = messagesByThread + (threadId to (prepended + existing))
                bumpThreadRevision(threadId)
            }
            hasMoreByThread = hasMoreByThread + (threadId to (page.hasMore == true))
            prepended.size
        } catch (e: Throwable) {
            bannerError = e.localizedMessage
            0
        } finally {
            loadingOlderThreads = loadingOlderThreads - threadId
        }
    }

    suspend fun sendMessage(
        target: ChatTarget,
        text: String,
        attachments: List<ParsedInlineAttachment> = emptyList(),
        replyToId: String? = null,
        mentions: List<String>? = null,
        existingSendId: String? = null,
    ) {
        val fullText = AttachmentMarkup.compose(text, attachments)
        if (fullText.isEmpty()) return

        val sendId = existingSendId ?: UUID.randomUUID().toString()
        val nowMs = System.currentTimeMillis().toDouble()

        if (apiClient == null) {
            val threadId = when (target) {
                is ChatTarget.Bot -> bots.firstOrNull { it.id == target.botId }?.threadId
                is ChatTarget.Group -> groups.firstOrNull { it.id == target.groupId }?.threadId
            }
            val msg = "尚未连接到服务器，请检查网络或重新连接"
            if (threadId != null) {
                recordFailedSend(
                    FailedSendItem(
                        sendId = sendId,
                        target = target,
                        threadId = threadId,
                        text = text,
                        attachments = attachments,
                        replyToId = replyToId,
                        mentions = mentions,
                        errorMessage = msg,
                        createdAt = nowMs,
                    )
                )
            }
            bannerError = msg
            return
        }

        when (target) {
            is ChatTarget.Bot -> {
                val bot = bots.firstOrNull { it.id == target.botId } ?: return
                val threadId = bot.threadId
                dismissFailedSend(threadId, sendId)
                val optimistic = WireMessage(
                    id = "optimistic-$sendId",
                    role = "user",
                    kind = "text",
                    text = fullText,
                    at = nowMs,
                    replyToId = replyToId,
                    sendId = sendId,
                )
                appendOrReplaceMessage(threadId, optimistic)
                pendingThinkingThreads = pendingThinkingThreads + threadId
                try {
                    val receipt = executeSendWithFailover { activeClient ->
                        activeClient.sendBotMessage(
                            botId = bot.id,
                            threadId = threadId,
                            text = fullText,
                            sendId = sendId,
                            replyToId = replyToId,
                            followUp = if (bot.isWorking) "steer" else null,
                        )
                    }
                    val resolvedThreadId = receipt.threadId ?: threadId
                    val confirmed = receipt.message
                    val qid = receipt.queueId
                    if (confirmed != null) {
                        appendOrReplaceMessage(resolvedThreadId, confirmed)
                    } else if (receipt.queued == true && !qid.isNullOrEmpty()) {
                        removeMessage(threadId, optimistic.id)
                        val wasEmpty = pendingQueuedByThread[resolvedThreadId].isNullOrEmpty()
                        enqueuePending(
                            PendingQueuedMessage(
                                queueId = qid,
                                threadId = resolvedThreadId,
                                text = fullText,
                                sendId = sendId,
                                steering = wasEmpty,
                            )
                        )
                        if (wasEmpty) {
                            steerPendingQueued(target, qid, quiet = true)
                        }
                    }
                    scheduleReplySyncFallback(resolvedThreadId, nowMs)
                } catch (e: Throwable) {
                    val errMsg = e.localizedMessage?.takeIf { it.isNotBlank() } ?: "网络异常，发送失败"
                    pendingThinkingThreads = pendingThinkingThreads - threadId
                    removeMessage(threadId, optimistic.id)
                    recordFailedSend(
                        FailedSendItem(
                            sendId = sendId,
                            target = target,
                            threadId = threadId,
                            text = text,
                            attachments = attachments,
                            replyToId = replyToId,
                            mentions = mentions,
                            errorMessage = errMsg,
                            createdAt = nowMs,
                        )
                    )
                    bannerError = "消息发送失败：$errMsg"
                }
            }
            is ChatTarget.Group -> {
                val group = groups.firstOrNull { it.id == target.groupId } ?: return
                val threadId = group.threadId
                dismissFailedSend(threadId, sendId)
                val optimistic = WireMessage(
                    id = "optimistic-$sendId",
                    role = "user",
                    kind = "text",
                    text = fullText,
                    at = nowMs,
                    replyToId = replyToId,
                    sendId = sendId,
                )
                appendOrReplaceMessage(threadId, optimistic)
                pendingThinkingThreads = pendingThinkingThreads + threadId
                try {
                    val receipt = executeSendWithFailover { activeClient ->
                        activeClient.sendGroupMessage(
                            groupId = group.id,
                            threadId = threadId,
                            text = fullText,
                            sendId = sendId,
                            replyToId = replyToId,
                            mentions = mentions?.takeIf { it.isNotEmpty() },
                        )
                    }
                    val resolvedThreadId = receipt.threadId ?: threadId
                    val confirmed = receipt.message
                    val qid = receipt.queueId
                    if (confirmed != null) {
                        appendOrReplaceMessage(resolvedThreadId, confirmed)
                    } else if (receipt.queued == true && !qid.isNullOrEmpty()) {
                        removeMessage(threadId, optimistic.id)
                        val wasEmpty = pendingQueuedByThread[resolvedThreadId].isNullOrEmpty()
                        enqueuePending(
                            PendingQueuedMessage(
                                queueId = qid,
                                threadId = resolvedThreadId,
                                text = fullText,
                                sendId = sendId,
                                steering = wasEmpty,
                            )
                        )
                        if (wasEmpty) {
                            steerPendingQueued(target, qid, quiet = true)
                        }
                    }
                    scheduleReplySyncFallback(resolvedThreadId, nowMs)
                } catch (e: Throwable) {
                    val errMsg = e.localizedMessage?.takeIf { it.isNotBlank() } ?: "网络异常，发送失败"
                    pendingThinkingThreads = pendingThinkingThreads - threadId
                    removeMessage(threadId, optimistic.id)
                    recordFailedSend(
                        FailedSendItem(
                            sendId = sendId,
                            target = target,
                            threadId = threadId,
                            text = text,
                            attachments = attachments,
                            replyToId = replyToId,
                            mentions = mentions,
                            errorMessage = errMsg,
                            createdAt = nowMs,
                        )
                    )
                    bannerError = "消息发送失败：$errMsg"
                }
            }
        }
    }

    /** 幂等发送 + 自动瞬断重试 + 多线路故障自动切换（沿用同一 sendId 杜绝丢消息或重复消息）。 */
    private suspend fun executeSendWithFailover(
        operation: suspend (APIClient) -> SendMessageReceipt,
    ): SendMessageReceipt {
        val initialClient = apiClient ?: throw OpenMausBotApiException.Unauthorized("尚未连接到服务器")
        return try {
            operation(initialClient)
        } catch (firstError: Throwable) {
            if (!isRetryableSendError(firstError)) throw firstError
            // 第 1 次重试：350ms 后快速重连，克服锁屏/后台恢复 TCP keep-alive 复位
            delay(350L)
            try {
                operation(apiClient ?: initialClient)
            } catch (secondError: Throwable) {
                if (!isRetryableSendError(secondError)) throw secondError
                // 第 2 次重试：若配置了多条候选线路（局域网 / Tailscale / 公网），自动竞速切换到可达线路再发
                val profile = activeProfile
                val token = profile?.let { vault.loadToken(it.id) }
                if (profile != null && !token.isNullOrEmpty() && profile.allCandidateUrls.size > 1) {
                    val switched = APIClient.selectReachableUrl(profile.allCandidateUrls)
                    if (!switched.isNullOrEmpty()) {
                        val nextClient = APIClient(switched, token)
                        apiClient = nextClient
                        activeEndpointUrl = switched
                        activeEndpointRttMs = nextClient.measureHealthRttMs()
                        startEventStreamLoop()
                        return operation(nextClient)
                    }
                }
                delay(600L)
                operation(apiClient ?: initialClient)
            }
        }
    }

    private fun isRetryableSendError(error: Throwable): Boolean = when (error) {
        is OpenMausBotApiException.Network -> true
        is OpenMausBotApiException.ServerError -> error.status >= 500 || error.status == 408 || error.status == 429
        is OpenMausBotApiException -> false
        else -> true
    }

    private fun recordFailedSend(item: FailedSendItem) {
        val current = failedSendsByThread[item.threadId].orEmpty().filterNot { it.sendId == item.sendId }
        failedSendsByThread = failedSendsByThread + (item.threadId to (current + item))
    }

    suspend fun retryFailedSend(threadId: String, sendId: String) {
        val item = failedSendsByThread[threadId]?.firstOrNull { it.sendId == sendId } ?: return
        sendMessage(
            target = item.target,
            text = item.text,
            attachments = item.attachments,
            replyToId = item.replyToId,
            mentions = item.mentions,
            existingSendId = item.sendId,
        )
    }

    fun dismissFailedSend(threadId: String, sendId: String) {
        val current = failedSendsByThread[threadId] ?: return
        val next = current.filterNot { it.sendId == sendId }
        failedSendsByThread = if (next.isEmpty()) {
            failedSendsByThread - threadId
        } else {
            failedSendsByThread + (threadId to next)
        }
    }

    /** 主动尝试将排队中的补充消息直接插入当前正在说话的 Bot 回合。 */
    suspend fun steerPendingQueued(target: ChatTarget, queueId: String, quiet: Boolean = false) {
        val client = apiClient ?: return
        val threadId = when (target) {
            is ChatTarget.Bot -> bots.firstOrNull { it.id == target.botId }?.threadId ?: return
            is ChatTarget.Group -> groups.firstOrNull { it.id == target.groupId }?.threadId ?: return
        }
        setPendingQueuedState(threadId, queueId, steering = true, hint = null)
        try {
            val receipt = when (target) {
                is ChatTarget.Bot -> client.steerBotQueued(target.botId, queueId, threadId)
                is ChatTarget.Group -> client.steerGroupQueued(target.groupId, queueId, threadId)
            }
            val targetThread = receipt.threadId ?: threadId
            if (receipt.steered == true) {
                receipt.messages?.forEach { appendOrReplaceMessage(targetThread, it) }
                val consumed = (receipt.queueIds ?: listOf(queueId)).toSet()
                removePendingQueued(targetThread, consumed)
                bumpThreadRevision(targetThread)
            } else {
                val reasonHint = when {
                    receipt.blockedBy == "images" -> "含图片消息无法中途插入，将在本轮结束后自动发送"
                    quiet -> null
                    else -> "当前发言不支持中途插入，可点「打断发送」立刻发出"
                }
                setPendingQueuedState(targetThread, queueId, steering = false, hint = reasonHint)
            }
        } catch (e: Throwable) {
            setPendingQueuedState(threadId, queueId, steering = false, hint = null)
            if (e is OpenMausBotApiException.ServerError && e.status == 404) {
                removePendingQueued(threadId, setOf(queueId))
                ensureThreadLoaded(threadId)
            } else if (!quiet) {
                bannerError = e.localizedMessage ?: "插入对话失败"
            }
        }
    }

    /** 立即打断当前正在说话的 Bot，让服务端马上把待发队列里的补充消息发进对话。 */
    suspend fun interruptAndSendPendingQueued(target: ChatTarget) {
        stopWorking(target)
        val threadId = when (target) {
            is ChatTarget.Bot -> bots.firstOrNull { it.id == target.botId }?.threadId
            is ChatTarget.Group -> groups.firstOrNull { it.id == target.groupId }?.threadId
        }
        if (threadId != null) {
            scope.launch {
                delay(700L)
                ensureThreadLoaded(threadId)
            }
        }
    }

    /** 撤回一条排队中的补充消息并返回原文，便于自动回填到输入框继续编辑。 */
    suspend fun cancelPendingQueued(target: ChatTarget, queueId: String): String? {
        val client = apiClient ?: return null
        val threadId = when (target) {
            is ChatTarget.Bot -> bots.firstOrNull { it.id == target.botId }?.threadId ?: return null
            is ChatTarget.Group -> groups.firstOrNull { it.id == target.groupId }?.threadId ?: return null
        }
        val savedText = pendingQueuedByThread[threadId]?.firstOrNull { it.queueId == queueId }?.text
        return try {
            when (target) {
                is ChatTarget.Bot -> client.cancelBotQueued(target.botId, queueId, threadId)
                is ChatTarget.Group -> client.cancelGroupQueued(target.groupId, queueId)
            }
            removePendingQueued(threadId, setOf(queueId))
            savedText
        } catch (e: Throwable) {
            if (e is OpenMausBotApiException.ServerError && e.status == 404) {
                removePendingQueued(threadId, setOf(queueId))
                ensureThreadLoaded(threadId)
            } else {
                bannerError = e.localizedMessage ?: "撤回失败"
            }
            null
        }
    }

    private fun scheduleReplySyncFallback(threadId: String, sentAfterMs: Double) {
        scope.launch {
            for (delaySec in listOf(4L, 10L, 20L)) {
                delay(delaySec * 1000L)
                val client = apiClient ?: return@launch
                val alreadyReplied = messagesByThread[threadId].orEmpty().any {
                    !it.isUser && it.kind == "text" && it.at >= sentAfterMs - 1000.0
                }
                if (alreadyReplied && !pendingThinkingThreads.contains(threadId)) return@launch
                val page = runCatching { client.fetchThreadMessages(threadId, limit = 40) }.getOrNull() ?: continue
                mergeTranscript(threadId, page.messages, page.hasMore)
                val arrived = page.messages.any { !it.isUser && it.kind == "text" && it.at >= sentAfterMs - 1000.0 }
                if (arrived) {
                    pendingThinkingThreads = pendingThinkingThreads - threadId
                    bumpThreadRevision(threadId)
                    return@launch
                }
            }
        }
    }

    suspend fun stopWorking(target: ChatTarget) {
        val client = apiClient ?: return
        runCatching {
            when (target) {
                is ChatTarget.Bot -> {
                    val bot = bots.firstOrNull { it.id == target.botId } ?: return
                    pendingThinkingThreads = pendingThinkingThreads - bot.threadId
                    liveEngine.stop(bot.threadId)
                    bumpThreadRevision(bot.threadId)
                    client.interruptBot(bot.id, bot.threadId)
                }
                is ChatTarget.Group -> {
                    val group = groups.firstOrNull { it.id == target.groupId } ?: return
                    pendingThinkingThreads = pendingThinkingThreads - group.threadId
                    liveEngine.stop(group.threadId)
                    bumpThreadRevision(group.threadId)
                    client.interruptGroup(group.id, group.threadId)
                }
            }
        }.onFailure { bannerError = it.localizedMessage }
    }

    suspend fun markRead(target: ChatTarget) {
        val client = apiClient ?: return
        when (target) {
            is ChatTarget.Bot -> {
                val bot = bots.firstOrNull { it.id == target.botId } ?: return
                if (!bot.unread) return
                runCatching { client.markBotRead(bot.id, bot.threadId) }
            }
            is ChatTarget.Group -> {
                val group = groups.firstOrNull { it.id == target.groupId } ?: return
                if (!group.unread) return
                runCatching { client.markGroupRead(group.id, group.threadId) }
            }
        }
    }

    suspend fun respondToCard(threadId: String, requestId: String, behavior: String, message: String? = null, always: Boolean = false) {
        val client = apiClient ?: return
        runCatching { client.respondToRequest(threadId, requestId, behavior, message, always) }
            .onFailure { bannerError = it.localizedMessage }
    }

    suspend fun toggleReaction(threadId: String, messageId: String, emoji: String) {
        val client = apiClient ?: return
        runCatching { client.toggleReaction(threadId, messageId, emoji) }
            .onFailure { bannerError = it.localizedMessage }
    }

    // MARK: - Bot 创建、主角置顶、换模型与全员提速

    suspend fun setHeroBot(botId: String) {
        preferredHeroBotId = botId
        vault.saveHeroBotId(botId)
        val client = apiClient ?: return
        runCatching { client.patchBotPinned(botId, true) }.getOrNull()?.let { updated ->
            bots = bots.map { if (it.id == updated.id) updated else it }
        }
    }

    suspend fun createBot(
        name: String,
        color: MausColor,
        mascotBody: String,
        localShapeId: String,
        mascotBodyColor: String,
        mascotFaceColor: String?,
    ): WireBot {
        val client = apiClient ?: throw OpenMausBotApiException.Unauthorized("尚未连接服务器")
        val created = client.createBot(name, color, mascotBody, mascotBodyColor, mascotFaceColor)
        saveLocalMascotShape(localShapeId, created.id)
        if (bots.none { it.id == created.id }) {
            bots = listOf(created) + bots
        }
        return created
    }

    suspend fun loadInstances(fresh: Boolean = false) {
        val client = apiClient ?: return
        loadingInstances = true
        try {
            runCatching { client.fetchInstances(fresh) }.getOrNull()?.let { instances = it }
        } finally {
            loadingInstances = false
        }
    }

    suspend fun updateBotModel(botId: String, selection: ModelSelection) {
        val client = apiClient ?: throw OpenMausBotApiException.Unauthorized("尚未连接服务器")
        val threadId = bots.firstOrNull { it.id == botId }?.threadId
        val updated = client.setBotModel(botId, selection, threadId)
        bots = if (updated != null) {
            bots.map { if (it.id == updated.id) updated else it }
        } else {
            bots.map { if (it.id == botId) it.copy(modelSelection = selection) else it }
        }
    }

    fun recommendedFastSelection(bot: WireBot, targetLevel: String = "medium"): ModelSelection? {
        val current = bot.modelSelection ?: return null
        val inst = instances.firstOrNull { it.instanceId == current.instanceId }
        val options = inst?.models?.options.orEmpty()
        val fastId = if (current.model.endsWith("+priority")) current.model else "${current.model}+priority"
        val matchedFast = options.firstOrNull { it.id == fastId }
        val chosenOption = matchedFast ?: options.firstOrNull { it.id == current.model }
        val nextModelId = matchedFast?.id ?: current.model

        val variants = chosenOption?.variants.orEmpty()
        if (variants.isNotEmpty()) {
            val picked = variants.firstOrNull { it.id == targetLevel }?.id
                ?: variants.firstOrNull { it.id == "medium" }?.id
                ?: variants.first().id
            return ModelSelection(current.instanceId, nextModelId, effort = null, variant = picked)
        }

        val efforts = chosenOption?.effortLevels ?: inst?.capabilities?.effortLevels.orEmpty()
        if (efforts.isNotEmpty()) {
            val picked = efforts.firstOrNull { it == targetLevel }
                ?: efforts.firstOrNull { it == "medium" }
                ?: efforts.first()
            return ModelSelection(current.instanceId, nextModelId, effort = picked, variant = null)
        }

        return ModelSelection(
            current.instanceId,
            nextModelId,
            effort = if (current.effort != null) targetLevel else null,
            variant = if (current.variant != null) targetLevel else null,
        )
    }

    suspend fun applyFastSpeedToAllBots(targetLevel: String = "medium"): Int {
        if (instances.isEmpty()) loadInstances()
        var count = 0
        for (bot in bots) {
            val fast = recommendedFastSelection(bot, targetLevel) ?: continue
            if (fast == bot.modelSelection) continue
            if (runCatching { updateBotModel(bot.id, fast) }.isSuccess) {
                count++
            }
        }
        return count
    }

    fun displayModelBadge(bot: WireBot): String {
        val sel = bot.modelSelection ?: return "选择模型"
        val inst = instances.firstOrNull { it.instanceId == sel.instanceId }
        val label = inst?.models?.options?.firstOrNull { it.id == sel.model }?.label ?: sel.model
        val levelRaw = sel.variant ?: sel.effort
        return if (!levelRaw.isNullOrEmpty()) "$label · ${speedLabel(levelRaw)}" else label
    }

    // MARK: - 群设置、建群、连接器

    suspend fun uploadImageBytes(bytes: ByteArray, mime: String = "image/jpeg"): UploadedAttachment {
        val client = apiClient ?: throw OpenMausBotApiException.Unauthorized("尚未连接服务器")
        return client.uploadImage(bytes, mime)
    }

    suspend fun updateGroup(groupId: String, patch: GroupPatchPayload) {
        val client = apiClient ?: throw OpenMausBotApiException.Unauthorized("尚未连接服务器")
        client.patchGroup(groupId, patch)?.let { updated ->
            groups = groups.map { if (it.id == updated.id) updated else it }
        }
    }

    suspend fun createGroup(
        name: String,
        memberIds: List<String>,
        avatarUrl: String?,
        defaultResponder: GroupDefaultResponder,
    ): WireGroup? {
        val client = apiClient ?: throw OpenMausBotApiException.Unauthorized("尚未连接服务器")
        val created = client.createGroup(name, memberIds, avatarUrl, defaultResponder)
        if (created != null && groups.none { it.id == created.id }) {
            groups = listOf(created) + groups
        }
        return created
    }

    suspend fun switchGroupTask(groupId: String, threadId: String) {
        val client = apiClient ?: return
        runCatching { client.switchGroupTask(groupId, threadId) }.getOrNull()?.let { updated ->
            groups = groups.map { if (it.id == updated.id) updated else it }
            updated.messages?.let { mergeTranscript(updated.threadId, it, updated.hasMore) }
        }
    }

    suspend fun setGroupHold(groupId: String, botId: String, held: Boolean) {
        val client = apiClient ?: return
        runCatching { client.setGroupHold(groupId, botId, held) }.getOrNull()?.let { updated ->
            groups = groups.map { if (it.id == updated.id) updated else it }
        }
    }

    suspend fun loadConnectors(fresh: Boolean = false) {
        val client = apiClient ?: return
        loadingConnectors = true
        try {
            val catDef = scope.async { runCatching { client.fetchConnectorCatalog() }.getOrNull() }
            val connDef = scope.async { runCatching { client.fetchConnectedConnectors(fresh) }.getOrNull() }
            val sugDef = scope.async { runCatching { client.fetchConnectorSuggestions() }.getOrNull() }
            val mcpDef = scope.async { runCatching { client.fetchMCPServers() }.getOrNull() }

            catDef.await()?.let {
                connectorCatalog = it.cards
                connectorsConfigured = it.configured ?: true
            }
            connDef.await()?.let {
                connectorStates = it.services
                it.configured?.let { cfg -> connectorsConfigured = cfg }
            }
            sugDef.await()?.cards?.let { connectorSuggestions = it }
            mcpDef.await()?.let { mcpServers = it }
        } finally {
            loadingConnectors = false
        }
    }

    suspend fun startAuthorizeConnector(slug: String): String? {
        val client = apiClient ?: throw OpenMausBotApiException.Unauthorized("尚未连接服务器")
        val res = client.authorizeConnector(slug)
        if (!res.url.isNullOrEmpty()) return res.url
        if (!res.error.isNullOrEmpty()) throw OpenMausBotApiException.ServerError(400, res.error)
        return null
    }

    suspend fun disconnectConnector(slug: String, accountId: String? = null) {
        val client = apiClient ?: throw OpenMausBotApiException.Unauthorized("尚未连接服务器")
        client.disconnectConnector(slug, accountId)
        loadConnectors(fresh = true)
    }

    // MARK: - Bot 屏幕、工作位置与云电脑管理

    suspend fun loadServerComputerConfig() {
        val client = apiClient ?: return
        runCatching { client.fetchServerComputerConfig() }.getOrNull()?.let {
            serverComputerConfig = it
        }
    }

    /** 并发刷新原生浏览器资料列表（`/api/config`）与真实 Chrome 资料驻留 MCP 列表（`/api/mcp/servers`）。 */
    suspend fun loadBrowserIsolationState() = coroutineScope {
        val client = apiClient ?: return@coroutineScope
        val cfgDef = async { runCatching { client.fetchServerComputerConfig() }.getOrNull() }
        val mcpDef = async { runCatching { client.fetchMCPServers() }.getOrNull() }
        cfgDef.await()?.let { serverComputerConfig = it }
        mcpDef.await()?.let { mcpServers = it }
    }

    val browserProfiles: List<WireBrowserProfile>
        get() = serverComputerConfig?.browserProfiles.orEmpty()

    val chromeHomeServers: List<MCPServerSummary>
        get() = mcpServers.filter { it.isChromeHomeBridge }

    val localMacBotsCount: Int
        get() = bots.count { it.computer == "local" }

    val chromeHomeTemplate: Pair<String, String>?
        get() {
            for (srv in chromeHomeServers) {
                val cmd = srv.command?.takeIf { it.isNotEmpty() }
                val script = srv.chromeHomeScriptPath?.takeIf { it.isNotEmpty() }
                if (cmd != null && script != null) return cmd to script
            }
            return null
        }

    fun chromeHomeDisplayLabel(bot: WireBot): String {
        val mcpName = bot.chromeHomeMcpName ?: return ""
        val matched = chromeHomeServers.firstOrNull { it.name == mcpName }
        if (matched != null) return matched.chromeHomeLabel
        return if (mcpName.startsWith("chrome_home_")) mcpName.removePrefix("chrome_home_") else mcpName
    }

    fun nativeBrowserProfileName(bot: WireBot): String {
        val pid = bot.browserProfile?.takeIf { it.isNotEmpty() } ?: return "默认独立槽"
        return browserProfiles.firstOrNull { it.id == pid }?.name ?: pid
    }

    fun computerPlaceShortLabel(bot: WireBot): String {
        if (bot.isUsingRealChromeHome && bot.computer != "local") {
            val label = chromeHomeDisplayLabel(bot)
            return if (label.isEmpty()) "Chrome 驻留" else "Chrome · $label"
        }
        return when (bot.computer) {
            null, "" -> "自动"
            "cloud" -> if (bot.cloudBackend == "vps") "VPS 云电脑" else "云端桌面"
            "vm" -> "私有桌面"
            "local" -> "这台 Mac"
            "browser" -> {
                if (!bot.browserProfile.isNullOrEmpty()) "浏览器 · ${nativeBrowserProfileName(bot)}" else "浏览器"
            }
            "off" -> "关闭"
            else -> bot.computer
        }
    }

    suspend fun updateBotComputer(
        botId: String,
        computer: String? = null,
        clearComputer: Boolean = false,
        cloudBackend: String? = null,
        browser: Boolean? = null,
        browserProfile: String? = null,
        clearBrowserProfile: Boolean = false,
        mcpServers: List<String>? = null,
        clearMcpServers: Boolean = false,
        acknowledgeLocalAuto: Boolean? = null,
    ) {
        val client = apiClient ?: throw OpenMausBotApiException.Unauthorized("尚未连接服务器")
        client.patchBotComputer(
            botId = botId,
            computer = computer,
            clearComputer = clearComputer,
            cloudBackend = cloudBackend,
            browser = browser,
            browserProfile = browserProfile,
            clearBrowserProfile = clearBrowserProfile,
            mcpServers = mcpServers,
            clearMcpServers = clearMcpServers,
            acknowledgeLocalAuto = acknowledgeLocalAuto,
        )?.let { updated ->
            bots = bots.map { if (it.id == updated.id) updated else it }
        }
    }

    /** 轨道一：将 Bot 绑定到原生多资料浏览器槽（null 表示默认独立槽），彻底脱离物理 Mac 鼠标。 */
    suspend fun assignBotToNativeBrowserProfile(botId: String, profileId: String?) {
        val cleaned = profileId?.trim()?.takeIf { it.isNotEmpty() }
        updateBotComputer(
            botId = botId,
            computer = "browser",
            browser = true,
            browserProfile = cleaned,
            clearBrowserProfile = cleaned == null,
        )
    }

    /** 轨道二：将 Bot 住进指定「真实 Chrome 资料驻留」MCP 槽位，默认同时关闭物理鼠标控制（`computer: "off"`）。 */
    suspend fun assignBotToChromeHome(
        botId: String,
        mcpServerName: String,
        disablePhysicalMouse: Boolean = true,
    ) {
        val existingMcps = bots.firstOrNull { it.id == botId }?.mcpServers.orEmpty()
        val kept = existingMcps.filterNot { it.startsWith("chrome_home_") }.toMutableList()
        if (!kept.contains(mcpServerName)) {
            kept.add(mcpServerName)
        }
        updateBotComputer(
            botId = botId,
            computer = if (disablePhysicalMouse) "off" else null,
            mcpServers = kept,
        )
    }

    /** 解除 Bot 的真实 Chrome 资料驻留绑定，并按需恢复工作位置（null 切回自动）。 */
    suspend fun releaseBotFromChromeHome(botId: String, restoreComputer: String? = null) {
        val existingMcps = bots.firstOrNull { it.id == botId }?.mcpServers.orEmpty()
        val remaining = existingMcps.filterNot { it.startsWith("chrome_home_") }
        updateBotComputer(
            botId = botId,
            computer = restoreComputer,
            clearComputer = restoreComputer == null,
            mcpServers = remaining.takeIf { it.isNotEmpty() },
            clearMcpServers = remaining.isEmpty(),
        )
    }

    /** 手机端基于本机已有模板一键新建一个新的真实 Chrome 资料驻留槽（自动分配 9321+ 空闲端口）。 */
    suspend fun createChromeHomeSlotFromMobile(
        slotRaw: String,
        label: String,
        preferredPort: Int? = null,
    ): MCPServerSummary {
        val client = apiClient ?: throw OpenMausBotApiException.Unauthorized("尚未连接服务器")
        val template = chromeHomeTemplate
            ?: throw OpenMausBotApiException.ServerError(
                400,
                "请先在 Mac 上双击仓库中的 scripts/start-chrome-bot-homes.command 初始化首个 Chrome 资料槽，之后即可在手机端直接新增槽位。",
            )
        val cleanLabel = label.trim()
        val normalized = slotRaw.trim().lowercase()
            .replace(Regex("[^a-z0-9_-]+"), "_")
            .trim('_', '-')
            .ifEmpty { "slot_${(System.currentTimeMillis() / 1000L) % 100000L}" }
            .let { if (it.first().isLetterOrDigit()) it else "s$it" }
            .take(20)
        val mcpName = "chrome_home_$normalized"
        val usedPorts = chromeHomeServers.mapNotNull { it.chromeHomePort }.toSet()
        val chosenPort = if (preferredPort != null && preferredPort in 1024..65535 && preferredPort !in usedPorts) {
            preferredPort
        } else {
            (9321..9399).firstOrNull { it !in usedPorts } ?: 9321
        }
        val displayLabel = cleanLabel.ifEmpty { normalized }
        val args = listOf(
            template.second,
            "--slot", normalized,
            "--port", chosenPort.toString(),
            "--label", displayLabel,
        )
        val updated = client.createMCPServer(name = mcpName, command = template.first, args = args, enabled = true)
        mcpServers = updated
        return updated.firstOrNull { it.name == mcpName }
            ?: MCPServerSummary(name = mcpName, command = template.first, args = args, enabled = true)
    }

    suspend fun deleteChromeHomeSlot(name: String) {
        val client = apiClient ?: throw OpenMausBotApiException.Unauthorized("尚未连接服务器")
        val updated = client.deleteMCPServer(name)
        mcpServers = updated
    }

    suspend fun fetchBotComputerStatus(botId: String, threadId: String): BotComputerStatus {
        val client = apiClient ?: throw OpenMausBotApiException.Unauthorized("尚未连接服务器")
        return client.fetchBotComputerStatus(botId, threadId)
    }

    suspend fun fetchBotLocalVmStatus(botId: String, threadId: String): LocalVmStatus {
        val client = apiClient ?: throw OpenMausBotApiException.Unauthorized("尚未连接服务器")
        return client.fetchBotLocalVmStatus(botId, threadId)
    }

    suspend fun fetchBotComputerControl(botId: String, threadId: String): BotComputerControlSnapshot {
        val client = apiClient ?: throw OpenMausBotApiException.Unauthorized("尚未连接服务器")
        return client.fetchBotComputerControl(botId, threadId)
    }

    suspend fun setBotComputerControl(
        botId: String,
        threadId: String,
        action: String,
        controlLeaseId: String? = null,
        target: String? = null,
    ): BotComputerControlSnapshot {
        val client = apiClient ?: throw OpenMausBotApiException.Unauthorized("尚未连接服务器")
        return client.postBotComputerControl(botId, threadId, action, controlLeaseId, target)
    }

    suspend fun captureBotComputerScreenshot(botId: String, threadId: String): Bitmap? {
        val client = apiClient ?: throw OpenMausBotApiException.Unauthorized("尚未连接服务器")
        val res = client.captureBotComputerScreenshot(botId, threadId)
        val raw = res.png?.takeIf { it.isNotEmpty() } ?: return null
        return decodeBase64Bitmap(raw)
    }

    suspend fun captureBotLocalVmScreenshot(botId: String, threadId: String): Bitmap? {
        val client = apiClient ?: throw OpenMausBotApiException.Unauthorized("尚未连接服务器")
        val res = client.captureBotLocalVmScreenshot(botId, threadId)
        val raw = res.image?.takeIf { it.isNotEmpty() } ?: return null
        return decodeBase64Bitmap(raw)
    }

    suspend fun runBotComputerAction(botId: String, action: String): BotComputerStatus {
        val client = apiClient ?: throw OpenMausBotApiException.Unauthorized("尚未连接服务器")
        return client.runBotComputerAction(botId, action)
    }

    suspend fun joinBotComputerUrl(botId: String, threadId: String): String? {
        val client = apiClient ?: throw OpenMausBotApiException.Unauthorized("尚未连接服务器")
        val res = client.joinBotComputer(botId, threadId)
        val raw = res.joinUrl?.takeIf { it.isNotEmpty() } ?: return null
        return client.resolveAbsoluteUrl(raw)
    }

    suspend fun runBotLocalVmAction(botId: String, action: String, sharedMode: Boolean): LocalVmStatus {
        val client = apiClient ?: throw OpenMausBotApiException.Unauthorized("尚未连接服务器")
        return client.runBotLocalVmAction(botId, action, sharedMode)
    }

    suspend fun fetchBotComputersOverview(): BotComputersPayload {
        val client = apiClient ?: throw OpenMausBotApiException.Unauthorized("尚未连接服务器")
        return client.fetchBotComputersOverview()
    }

    suspend fun fetchManagedBoats(): ManagedBoatsPayload {
        val client = apiClient ?: throw OpenMausBotApiException.Unauthorized("尚未连接服务器")
        return client.fetchManagedBoats()
    }

    suspend fun sleepManagedBoat(boxId: String) {
        val client = apiClient ?: throw OpenMausBotApiException.Unauthorized("尚未连接服务器")
        client.sleepManagedBoat(boxId)
    }

    suspend fun fetchManagedVps(): ManagedVpsPayload {
        val client = apiClient ?: throw OpenMausBotApiException.Unauthorized("尚未连接服务器")
        return client.fetchManagedVps()
    }

    suspend fun fetchLocalVmInventory(): LocalVmInventoryPayload {
        val client = apiClient ?: throw OpenMausBotApiException.Unauthorized("尚未连接服务器")
        return client.fetchLocalVmInventory()
    }

    suspend fun joinBotLocalVmUrl(botId: String, threadId: String, controlLeaseId: String): String? {
        val client = apiClient ?: throw OpenMausBotApiException.Unauthorized("尚未连接服务器")
        val res = client.joinBotLocalVm(botId, threadId, controlLeaseId)
        val raw = res.joinUrl?.takeIf { it.isNotEmpty() } ?: return null
        return client.resolveAbsoluteUrl(raw)
    }

    suspend fun captureHostScreen(maxWidth: Int = 1280, quality: Int = 68): Bitmap? {
        val client = apiClient ?: throw OpenMausBotApiException.Unauthorized("尚未连接服务器")
        val res = client.fetchHostScreen(
            customBaseUrl = hostScreenUrl.takeIf { it.isNotEmpty() },
            customToken = hostScreenToken.takeIf { it.isNotEmpty() },
            maxWidth = maxWidth,
            quality = quality,
        )
        val raw = res.png?.takeIf { it.isNotEmpty() } ?: return null
        return decodeBase64Bitmap(raw)
    }

    fun openBrowserLiveStream(botId: String, threadId: String?, width: Int = 1080, height: Int = 720): Flow<BrowserLiveEvent>? {
        val client = apiClient ?: return null
        return client.openBrowserLiveStream(botId, threadId, width, height)
    }

    suspend fun sendBrowserAction(botId: String, threadId: String?, body: JsonObject) {
        val client = apiClient ?: throw OpenMausBotApiException.Unauthorized("尚未连接服务器")
        client.postBrowserAction(botId, threadId, body)
    }

    fun screenMessageImagePath(threadId: String, messageId: String): String {
        val client = apiClient
        return client?.screenMessageImagePath(threadId, messageId)
            ?: "/api/threads/$threadId/messages/$messageId/image"
    }

    fun latestScreenMessage(threadId: String): WireMessage? =
        messagesByThread[threadId]?.lastOrNull { it.kind == "screen" && (it.hasImage == true || !it.png.isNullOrEmpty()) }

    fun cachedBase64Bitmap(cacheKey: String): Bitmap? = inlineBase64BitmapCache.get(cacheKey)

    suspend fun loadOrDecodeBase64Bitmap(cacheKey: String, raw: String): Bitmap? {
        inlineBase64BitmapCache.get(cacheKey)?.let { return it }
        val decoded = decodeBase64Bitmap(raw)
        if (decoded != null) {
            inlineBase64BitmapCache.put(cacheKey, decoded)
        }
        return decoded
    }

    suspend fun decodeBase64Bitmap(raw: String): Bitmap? = withContext(Dispatchers.Default) {
        val pure = if (raw.startsWith("data:") && raw.contains(",")) {
            raw.substringAfter(",")
        } else {
            raw
        }
        runCatching {
            val bytes = Base64.decode(pure, Base64.DEFAULT)
            BitmapFactory.decodeByteArray(bytes, 0, bytes.size)
        }.getOrNull()
    }

    // MARK: - 带鉴权图片缓存与语音播放

    fun cachedBitmap(path: String): Bitmap? = imageCache.get(path)

    fun clearImageCache() {
        imageCache.evictAll()
        inlineBase64BitmapCache.evictAll()
    }

    suspend fun loadBitmap(path: String): Bitmap? {
        imageCache.get(path)?.let { return it }
        inFlightImages[path]?.let { return it.await() }
        val client = apiClient ?: return null
        val deferred = scope.async(Dispatchers.IO) {
            runCatching {
                val bytes = client.fetchAuthenticatedBytes(path)
                BitmapFactory.decodeByteArray(bytes, 0, bytes.size)
            }.getOrNull()
        }
        inFlightImages[path] = deferred
        val bmp = deferred.await()
        inFlightImages.remove(path)
        if (bmp != null) imageCache.put(path, bmp)
        return bmp
    }

    suspend fun toggleSpeak(messageId: String, text: String, botId: String? = null, voiceId: String? = null) {
        if (speakingMessageId == messageId) {
            stopAudioPlayback()
            return
        }
        val client = apiClient ?: return
        speakingMessageId = messageId
        try {
            val bytes = client.speakText(text, botId, voiceId)
            playAudioBytes(bytes, messageId)
        } catch (e: Throwable) {
            speakingMessageId = null
            bannerError = "语音朗读暂不可用：${e.localizedMessage ?: "未知错误"}"
        }
    }

    suspend fun playAttachmentAudio(path: String, messageId: String) {
        if (speakingMessageId == messageId) {
            stopAudioPlayback()
            return
        }
        val client = apiClient ?: return
        speakingMessageId = messageId
        try {
            val bytes = client.fetchAuthenticatedBytes(path)
            playAudioBytes(bytes, messageId)
        } catch (_: Throwable) {
            speakingMessageId = null
            bannerError = "语音播放失败"
        }
    }

    private suspend fun playAudioBytes(bytes: ByteArray, tag: String) {
        stopAudioPlayback()
        speakingMessageId = tag
        withContext(Dispatchers.IO) {
            val tmp = File(appContext.cacheDir, "omb_audio_${System.currentTimeMillis()}.mp3")
            tmp.writeBytes(bytes)
            withContext(Dispatchers.Main) {
                runCatching {
                    val mp = MediaPlayer()
                    mp.setDataSource(tmp.absolutePath)
                    mp.setOnCompletionListener {
                        if (speakingMessageId == tag) speakingMessageId = null
                        runCatching { it.release() }
                        tmp.delete()
                    }
                    mp.prepare()
                    mp.start()
                    mediaPlayer = mp
                }.onFailure {
                    speakingMessageId = null
                    tmp.delete()
                }
            }
        }
    }

    fun stopAudioPlayback() {
        runCatching { mediaPlayer?.stop() }
        runCatching { mediaPlayer?.release() }
        mediaPlayer = null
        speakingMessageId = null
    }

    // MARK: - 内部消息合并与待发队列同步

    private fun enqueuePending(item: PendingQueuedMessage) {
        val current = pendingQueuedByThread[item.threadId].orEmpty()
        if (current.none { it.queueId == item.queueId }) {
            pendingQueuedByThread = pendingQueuedByThread + (item.threadId to (current + item))
        }
    }

    private fun setPendingQueuedState(threadId: String, queueId: String, steering: Boolean, hint: String?) {
        val current = pendingQueuedByThread[threadId] ?: return
        val next = current.map { item ->
            if (item.queueId == queueId) item.copy(steering = steering, hint = hint) else item
        }
        pendingQueuedByThread = pendingQueuedByThread + (threadId to next)
    }

    private fun removePendingQueued(threadId: String, queueIds: Set<String>) {
        val current = pendingQueuedByThread[threadId] ?: return
        val next = current.filterNot { queueIds.contains(it.queueId) }
        pendingQueuedByThread = if (next.isEmpty()) {
            pendingQueuedByThread - threadId
        } else {
            pendingQueuedByThread + (threadId to next)
        }
    }

    private fun consumePendingQueuedIfMatched(threadId: String, message: WireMessage) {
        val current = pendingQueuedByThread[threadId] ?: return
        if (current.isEmpty()) return
        val next = current.filterNot { item ->
            (!message.queueId.isNullOrEmpty() && message.queueId == item.queueId) ||
                (!message.sendId.isNullOrEmpty() && !item.sendId.isNullOrEmpty() && message.sendId == item.sendId)
        }
        if (next.size != current.size) {
            pendingQueuedByThread = if (next.isEmpty()) {
                pendingQueuedByThread - threadId
            } else {
                pendingQueuedByThread + (threadId to next)
            }
        }
    }

    private fun mergeTranscript(threadId: String, incoming: List<WireMessage>, hasMore: Boolean?) {
        val existing = messagesByThread[threadId].orEmpty()
        val incomingSendIds = incoming.mapNotNullTo(HashSet()) { it.sendId }
        val incomingQueueIds = incoming.mapNotNullTo(HashSet()) { it.queueId }

        val queuedList = pendingQueuedByThread[threadId]
        if (!queuedList.isNullOrEmpty()) {
            val remaining = queuedList.filterNot { item ->
                incomingQueueIds.contains(item.queueId) || (item.sendId != null && incomingSendIds.contains(item.sendId))
            }
            if (remaining.size != queuedList.size) {
                pendingQueuedByThread = if (remaining.isEmpty()) {
                    pendingQueuedByThread - threadId
                } else {
                    pendingQueuedByThread + (threadId to remaining)
                }
            }
        }

        val queuedSendIds = pendingQueuedByThread[threadId].orEmpty().mapNotNullTo(HashSet()) { it.sendId }
        val stillInFlightOptimistic = existing.filter { msg ->
            if (!msg.isOptimistic) false
            else {
                val sid = msg.sendId
                sid == null || (!incomingSendIds.contains(sid) && !queuedSendIds.contains(sid))
            }
        }

        val baseMerged = if (existing.isNotEmpty() && incoming.isNotEmpty()) {
            val firstId = incoming.first().id
            val overlap = existing.indexOfFirst { it.id == firstId }
            if (overlap > 0) {
                val olderPrefix = existing.subList(0, overlap).filterNot { it.isOptimistic }
                val incomingIds = incoming.mapTo(HashSet()) { it.id }
                olderPrefix.filterNot { incomingIds.contains(it.id) } + incoming
            } else {
                incoming
            }
        } else {
            incoming
        }
        val merged = if (stillInFlightOptimistic.isNotEmpty()) baseMerged + stillInFlightOptimistic else baseMerged
        if (merged != existing) {
            messagesByThread = messagesByThread + (threadId to merged)
            bumpThreadRevision(threadId)
        }
        if (hasMore != null && existing.isEmpty()) {
            hasMoreByThread = hasMoreByThread + (threadId to hasMore)
        } else if (hasMore != null && !hasMoreByThread.containsKey(threadId)) {
            hasMoreByThread = hasMoreByThread + (threadId to hasMore)
        }
    }

    private fun appendOrReplaceMessage(threadId: String, message: WireMessage) {
        val list = messagesByThread[threadId].orEmpty().toMutableList()
        val idIdx = list.indexOfFirst { it.id == message.id }
        if (idIdx >= 0) {
            if (list[idIdx] == message) return
            list[idIdx] = message
        } else {
            val sendId = message.sendId
            val optIdx = if (!sendId.isNullOrEmpty()) {
                list.indexOfFirst { it.id == "optimistic-$sendId" || (it.isOptimistic && it.sendId == sendId) }
            } else -1
            if (optIdx >= 0) {
                list[optIdx] = message
            } else {
                list.add(message)
            }
        }
        messagesByThread = messagesByThread + (threadId to list)
        bumpThreadRevision(threadId)
    }

    private fun removeMessage(threadId: String, id: String) {
        val cur = messagesByThread[threadId] ?: return
        val next = cur.filterNot { it.id == id }
        if (next.size != cur.size) {
            messagesByThread = messagesByThread + (threadId to next)
            bumpThreadRevision(threadId)
        }
    }

    companion object {
        fun speedLabel(level: String): String = when (level.lowercase()) {
            "low" -> "极速"
            "medium" -> "均衡"
            "high" -> "深度"
            "xhigh" -> "超深"
            "max", "ultra" -> "极限"
            else -> level
        }
    }
}
