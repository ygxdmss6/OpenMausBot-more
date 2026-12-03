package dev.openmausbot.android.core.network

import dev.openmausbot.android.core.models.*
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.async
import kotlinx.coroutines.awaitAll
import kotlinx.coroutines.channels.awaitClose
import kotlinx.coroutines.coroutineScope
import kotlinx.coroutines.flow.Flow
import kotlinx.coroutines.flow.callbackFlow
import kotlinx.coroutines.flow.flowOn
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import kotlinx.serialization.Serializable
import kotlinx.serialization.encodeToString
import kotlinx.serialization.json.JsonNull
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.buildJsonArray
import kotlinx.serialization.json.buildJsonObject
import kotlinx.serialization.json.encodeToJsonElement
import okhttp3.HttpUrl.Companion.toHttpUrlOrNull
import okhttp3.MediaType.Companion.toMediaType
import okhttp3.OkHttpClient
import okhttp3.Request
import okhttp3.RequestBody.Companion.toRequestBody
import java.io.IOException
import java.net.URLEncoder
import java.nio.charset.StandardCharsets
import java.util.UUID
import java.util.concurrent.TimeUnit

// 顶层私有序列化请求体（避免局部类 @Serializable 编译报错）
@Serializable private data class PairBody(val credential: String, val code: String, val deviceName: String, val pairRequestId: String)
@Serializable private data class BotMessageBody(val text: String, val threadId: String, val sendId: String, val replyToId: String? = null, val followUp: String? = null)
@Serializable private data class GroupMessageBody(val text: String, val threadId: String, val sendId: String, val mode: String = "chat", val replyToId: String? = null, val mentions: List<String>? = null)
@Serializable private data class ThreadOnlyBody(val threadId: String)
@Serializable private data class InterruptBody(val threadId: String, val stopId: String)
@Serializable private data class MarkReadBody(val threadId: String)
@Serializable private data class RespondBody(val requestId: String, val behavior: String, val message: String? = null, val always: Boolean = false)
@Serializable private data class ReactionBody(val emoji: String, val on: Boolean? = null)
@Serializable private data class GroupSetupBody(val bulletin: String, val defaultResponder: GroupDefaultResponder)
@Serializable private data class CreateGroupBody(val name: String, val memberIds: List<String>, val avatarUrl: String? = null, val setup: GroupSetupBody)
@Serializable private data class HoldBody(val botId: String, val held: Boolean)
@Serializable private data class CreateBotBody(val name: String, val color: String, val mascotBody: String? = null, val mascotBodyColor: String? = null, val mascotFaceColor: String? = null)
@Serializable private data class PinBotBody(val pinned: Boolean)
@Serializable private data class BotModelBody(val modelSelection: ModelSelection, val threadId: String? = null)
@Serializable private data class AuthorizeConnectorBody(val alias: String? = null)
@Serializable private data class SpeakBody(val text: String, val botId: String? = null, val voiceId: String? = null)
@Serializable private data class ComputerControlBody(val action: String, val controlLeaseId: String? = null, val target: String? = null)
@Serializable private data class CreateMcpServerBody(val name: String, val command: String, val args: List<String>, val enabled: Boolean = true)
@Serializable private data class ErrorEnvelope(val error: String? = null)

sealed class OpenMausBotApiException(override val message: String) : Exception(message) {
    class InvalidUrl : OpenMausBotApiException("服务器地址格式无效")
    class Unauthorized(msg: String) : OpenMausBotApiException(msg.ifEmpty { "登录状态已失效，请重新配对" })
    class ServerError(val status: Int, msg: String) : OpenMausBotApiException(msg.ifEmpty { "服务端返回错误（HTTP $status）" })
    class Network(msg: String) : OpenMausBotApiException("网络请求失败：$msg")
    class Decoding(msg: String) : OpenMausBotApiException("数据解析失败：$msg")
}

data class GroupPatchPayload(
    val name: String? = null,
    val description: String? = null,
    val bulletin: String? = null,
    val avatarUrl: String? = null,
    val clearAvatarUrl: Boolean = false,
    val defaultResponder: GroupDefaultResponder? = null,
) {
    fun toJsonString(): String {
        val obj = buildJsonObject {
            if (name != null) put("name", JsonPrimitive(name))
            if (description != null) put("description", JsonPrimitive(description))
            if (bulletin != null) put("bulletin", JsonPrimitive(bulletin))
            if (clearAvatarUrl) {
                put("avatarUrl", JsonNull)
            } else if (avatarUrl != null) {
                put("avatarUrl", JsonPrimitive(avatarUrl))
            }
            if (defaultResponder != null) {
                put("defaultResponder", WireJson.encodeToJsonElement(defaultResponder))
            }
        }
        return WireJson.encodeToString(JsonObject.serializer(), obj)
    }
}

data class SSEFrameEnvelope(
    val id: String?,
    val frame: ServerFrame,
)

/**
 * 纯 Kotlin + OkHttp 强类型网络层：
 * - REST 常规短连接与独立零读取超时 SSE 长连接分离，避免流式推送被超时掐断；
 * - 并发竞速探测多个候选地址（局域网 / Tailscale / 公网），自动优选毫秒级局域网线路；
 * - 逐字节流式 SSE 解析器，100% 精确捕获空行事件边界，毫秒级派发每一帧。
 */
class APIClient(
    @Volatile private var baseUrl: String,
    @Volatile private var token: String? = null,
) {
    private val jsonMedia = "application/json; charset=utf-8".toMediaType()

    private val apiClient: OkHttpClient = OkHttpClient.Builder()
        .connectTimeout(12, TimeUnit.SECONDS)
        .readTimeout(30, TimeUnit.SECONDS)
        .writeTimeout(30, TimeUnit.SECONDS)
        .retryOnConnectionFailure(true)
        .build()

    private val streamClient: OkHttpClient = OkHttpClient.Builder()
        .connectTimeout(12, TimeUnit.SECONDS)
        .readTimeout(0, TimeUnit.SECONDS)
        .writeTimeout(15, TimeUnit.SECONDS)
        .retryOnConnectionFailure(true)
        .build()

    fun currentBaseUrl(): String = baseUrl

    fun updateCredentials(newBaseUrl: String, newToken: String?) {
        baseUrl = newBaseUrl.trimEnd('/')
        token = newToken
    }

    // MARK: - 配对与健康检查

    suspend fun pair(code: String, deviceName: String, attemptId: String = UUID.randomUUID().toString()): PairResponse {
        val res: PairResponse = postJson("/api/pair", PairBody(code, code, deviceName, attemptId), authenticated = false)
        token = res.token
        return res
    }

    suspend fun measureHealthRttMs(): Int? = withContext(Dispatchers.IO) {
        val url = buildUrl("/api/health") ?: return@withContext null
        val req = Request.Builder().url(url).get().build()
        val start = System.nanoTime()
        runCatching {
            apiClient.newBuilder().callTimeout(4, TimeUnit.SECONDS).build().newCall(req).execute().use { resp ->
                if (resp.code == 200) {
                    val elapsedMs = ((System.nanoTime() - start) / 1_000_000L).toInt()
                    elapsedMs.coerceAtLeast(1)
                } else null
            }
        }.getOrNull()
    }

    // MARK: - 列表、消息与分页

    suspend fun fetchBotsAndGroups(messagesLimit: Int = 40, tail: Int = 1): BotsResponse =
        getJson("/api/bots", mapOf("messages" to messagesLimit.toString(), "tail" to tail.toString()))

    suspend fun fetchThreadMessages(threadId: String, before: String? = null, limit: Int = 40): MessagePageResponse {
        val q = LinkedHashMap<String, String>()
        q["limit"] = limit.toString()
        if (!before.isNullOrEmpty()) q["before"] = before
        return getJson("/api/threads/${encodeSegment(threadId)}/messages", q)
    }

    // MARK: - 发送消息、停止、已读、卡片、表态

    suspend fun sendBotMessage(
        botId: String,
        threadId: String,
        text: String,
        sendId: String,
        replyToId: String? = null,
        followUp: String? = null,
    ): SendMessageReceipt = postJson(
        "/api/bots/${encodeSegment(botId)}/messages",
        BotMessageBody(text, threadId, sendId, replyToId, followUp),
    )

    suspend fun sendGroupMessage(
        groupId: String,
        threadId: String,
        text: String,
        sendId: String,
        replyToId: String? = null,
        mentions: List<String>? = null,
    ): SendMessageReceipt = postJson(
        "/api/groups/${encodeSegment(groupId)}/messages",
        GroupMessageBody(text, threadId, sendId, "chat", replyToId, mentions?.takeIf { it.isNotEmpty() }),
    )

    /** 把排队中的群聊补充消息直接插入当前正在说话的 Bot 回合（对齐桌面端 steerGroupQueued）。 */
    suspend fun steerGroupQueued(
        groupId: String,
        queueId: String,
        threadId: String,
    ): SteerQueueReceipt = postJson(
        "/api/groups/${encodeSegment(groupId)}/queue/${encodeSegment(queueId)}/steer",
        ThreadOnlyBody(threadId),
    )

    /** 取消一条排队中的群聊补充消息。 */
    suspend fun cancelGroupQueued(groupId: String, queueId: String) {
        executeRaw("DELETE", "/api/groups/${encodeSegment(groupId)}/queue/${encodeSegment(queueId)}")
    }

    /** 把排队中的单聊补充消息直接插入当前正在运行的回合。 */
    suspend fun steerBotQueued(
        botId: String,
        queueId: String,
        threadId: String,
    ): SteerQueueReceipt = postJson(
        "/api/bots/${encodeSegment(botId)}/queue/${encodeSegment(queueId)}/steer",
        ThreadOnlyBody(threadId),
    )

    /** 取消一条排队中的单聊补充消息。 */
    suspend fun cancelBotQueued(botId: String, queueId: String, threadId: String) {
        val payload = WireJson.encodeToString(ThreadOnlyBody(threadId))
        executeRaw("DELETE", "/api/bots/${encodeSegment(botId)}/queue/${encodeSegment(queueId)}", rawJsonBody = payload)
    }

    suspend fun interruptBot(botId: String, threadId: String, stopId: String = UUID.randomUUID().toString()) {
        postEmpty("/api/bots/${encodeSegment(botId)}/interrupt", InterruptBody(threadId, stopId))
    }

    suspend fun interruptGroup(groupId: String, threadId: String, stopId: String = UUID.randomUUID().toString()) {
        postEmpty("/api/groups/${encodeSegment(groupId)}/interrupt", InterruptBody(threadId, stopId))
    }

    suspend fun markBotRead(botId: String, threadId: String) {
        postEmpty("/api/bots/${encodeSegment(botId)}/read", MarkReadBody(threadId))
    }

    suspend fun markGroupRead(groupId: String, threadId: String) {
        postEmpty("/api/groups/${encodeSegment(groupId)}/read", MarkReadBody(threadId))
    }

    suspend fun respondToRequest(
        threadId: String,
        requestId: String,
        behavior: String,
        message: String? = null,
        always: Boolean = false,
    ) {
        postEmpty("/api/threads/${encodeSegment(threadId)}/respond", RespondBody(requestId, behavior, message, always))
    }

    suspend fun toggleReaction(threadId: String, messageId: String, emoji: String, on: Boolean? = null) {
        postEmpty(
            "/api/threads/${encodeSegment(threadId)}/messages/${encodeSegment(messageId)}/reactions",
            ReactionBody(emoji, on),
        )
    }

    // MARK: - 群设置、建群、创建与更新 Bot

    suspend fun patchGroup(groupId: String, patch: GroupPatchPayload): WireGroup? {
        val raw = executeRaw("PATCH", "/api/groups/${encodeSegment(groupId)}", rawJsonBody = patch.toJsonString())
        return decode<GroupUpdateResponse>(raw).group
    }

    suspend fun createGroup(
        name: String,
        memberIds: List<String>,
        avatarUrl: String? = null,
        defaultResponder: GroupDefaultResponder = GroupDefaultResponder.EVERYONE,
    ): WireGroup? {
        val res: GroupUpdateResponse = postJson(
            "/api/groups",
            CreateGroupBody(name, memberIds, avatarUrl, GroupSetupBody("", defaultResponder)),
        )
        return res.group
    }

    suspend fun switchGroupTask(groupId: String, threadId: String): WireGroup? {
        val raw = executeRaw(
            "POST",
            "/api/groups/${encodeSegment(groupId)}/tasks/${encodeSegment(threadId)}",
            query = mapOf("messages" to "40"),
            rawJsonBody = "{}",
        )
        return decode<GroupUpdateResponse>(raw).group
    }

    suspend fun setGroupHold(groupId: String, botId: String, held: Boolean): WireGroup? {
        val res: GroupUpdateResponse = postJson("/api/groups/${encodeSegment(groupId)}/holds", HoldBody(botId, held))
        return res.group
    }

    suspend fun createBot(
        name: String,
        color: MausColor,
        mascotBody: String? = null,
        mascotBodyColor: String? = null,
        mascotFaceColor: String? = null,
    ): WireBot {
        val res: BotCreateResponse = postJson(
            "/api/bots",
            CreateBotBody(name, color.wireName, mascotBody, mascotBodyColor, mascotFaceColor),
        )
        return res.bot
    }

    suspend fun patchBotPinned(botId: String, pinned: Boolean): WireBot? {
        val res: BotEnvelope = patchJson("/api/bots/${encodeSegment(botId)}", PinBotBody(pinned))
        return res.bot
    }

    // MARK: - 引擎实例与模型切换

    suspend fun fetchInstances(fresh: Boolean = false): List<WireInstance> {
        val q = if (fresh) mapOf("fresh" to "1") else emptyMap()
        val res: InstancesResponse = getJson("/api/instances", q)
        return res.instances
    }

    suspend fun setBotModel(botId: String, selection: ModelSelection, threadId: String? = null): WireBot? {
        val res: BotEnvelope = patchJson("/api/bots/${encodeSegment(botId)}", BotModelBody(selection, threadId))
        return res.bot
    }

    // MARK: - Bot 屏幕、工作位置与云电脑管理

    suspend fun fetchServerComputerConfig(): ServerComputerConfig = getJson("/api/config")

    /** 修改 Bot 工作位置（`clearComputer = true` 显式写 JSON `null` 切回自动）、原生浏览器资料槽与专属 MCP 白名单。 */
    suspend fun patchBotComputer(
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
    ): WireBot? {
        val obj = buildJsonObject {
            if (clearComputer) {
                put("computer", JsonNull)
            } else if (computer != null) {
                put("computer", JsonPrimitive(computer))
            }
            if (cloudBackend != null) put("cloudBackend", JsonPrimitive(cloudBackend))
            if (browser != null) put("browser", JsonPrimitive(browser))
            if (clearBrowserProfile) {
                put("browserProfile", JsonNull)
            } else if (browserProfile != null) {
                put("browserProfile", JsonPrimitive(browserProfile))
            }
            if (clearMcpServers) {
                put("mcpServers", JsonNull)
            } else if (mcpServers != null) {
                put(
                    "mcpServers",
                    buildJsonArray {
                        mcpServers.forEach { add(JsonPrimitive(it)) }
                    },
                )
            }
            if (acknowledgeLocalAuto != null) put("acknowledgeLocalAuto", JsonPrimitive(acknowledgeLocalAuto))
        }
        val raw = executeRaw(
            "PATCH",
            "/api/bots/${encodeSegment(botId)}",
            rawJsonBody = WireJson.encodeToString(JsonObject.serializer(), obj),
        )
        return decode<BotEnvelope>(raw).bot
    }

    suspend fun fetchBotComputerStatus(botId: String, threadId: String): BotComputerStatus =
        getJson("/api/bots/${encodeSegment(botId)}/computer", mapOf("threadId" to threadId))

    suspend fun fetchBotLocalVmStatus(botId: String, threadId: String): LocalVmStatus =
        getJson("/api/bots/${encodeSegment(botId)}/local-computer", mapOf("threadId" to threadId))

    suspend fun fetchBotComputerControl(botId: String, threadId: String): BotComputerControlSnapshot =
        getJson("/api/bots/${encodeSegment(botId)}/computer/control", mapOf("threadId" to threadId))

    suspend fun postBotComputerControl(
        botId: String,
        threadId: String,
        action: String,
        controlLeaseId: String? = null,
        target: String? = null,
    ): BotComputerControlSnapshot {
        val payload = WireJson.encodeToString(ComputerControlBody(action, controlLeaseId, target))
        val raw = executeRaw(
            "POST",
            "/api/bots/${encodeSegment(botId)}/computer/control",
            query = mapOf("threadId" to threadId),
            rawJsonBody = payload,
        )
        return decode(raw)
    }

    suspend fun captureBotComputerScreenshot(botId: String, threadId: String): ComputerScreenshotResponse {
        val raw = executeRaw(
            "POST",
            "/api/bots/${encodeSegment(botId)}/computer/screenshot",
            query = mapOf("threadId" to threadId),
            rawJsonBody = "{}",
        )
        return decode(raw)
    }

    suspend fun captureBotLocalVmScreenshot(botId: String, threadId: String): LocalVmScreenshotResponse {
        val raw = executeRaw(
            "POST",
            "/api/bots/${encodeSegment(botId)}/local-computer/screenshot",
            query = mapOf("threadId" to threadId),
            rawJsonBody = "{}",
        )
        return decode(raw)
    }

    suspend fun runBotComputerAction(botId: String, action: String): BotComputerStatus {
        val raw = executeRaw("POST", "/api/bots/${encodeSegment(botId)}/computer/${encodeSegment(action)}", rawJsonBody = "{}")
        return decode(raw)
    }

    suspend fun joinBotComputer(botId: String, threadId: String): ComputerJoinResponse {
        val raw = executeRaw(
            "POST",
            "/api/bots/${encodeSegment(botId)}/computer/join",
            query = mapOf("threadId" to threadId),
            rawJsonBody = "{}",
        )
        return decode(raw)
    }

    suspend fun runBotLocalVmAction(botId: String, action: String, sharedMode: Boolean): LocalVmStatus {
        val path = if (sharedMode && action == "start") {
            "/api/local-computer/start"
        } else {
            "/api/bots/${encodeSegment(botId)}/local-computer/${encodeSegment(action)}"
        }
        val raw = executeRaw("POST", path, rawJsonBody = "{}")
        return decode(raw)
    }

    suspend fun fetchBotComputersOverview(): BotComputersPayload = getJson("/api/computers/bots")

    suspend fun fetchManagedBoats(): ManagedBoatsPayload = getJson("/api/computers/boxes")

    suspend fun sleepManagedBoat(boxId: String) {
        executeRaw("POST", "/api/computers/boxes/${encodeSegment(boxId)}/sleep", rawJsonBody = "{}")
    }

    suspend fun fetchManagedVps(): ManagedVpsPayload = getJson("/api/computers/vps")

    suspend fun fetchLocalVmInventory(): LocalVmInventoryPayload = getJson("/api/local-computer/instances")

    suspend fun joinBotLocalVm(botId: String, threadId: String, controlLeaseId: String): ComputerJoinResponse {
        val raw = executeRaw(
            "POST",
            "/api/bots/${encodeSegment(botId)}/local-computer/join",
            query = mapOf("threadId" to threadId, "controlLeaseId" to controlLeaseId),
            rawJsonBody = "{}",
        )
        return decode(raw)
    }

    /** 聊天流内 `kind == "screen"` 截图消息的标准鉴权路径。 */
    fun screenMessageImagePath(threadId: String, messageId: String): String =
        "/api/threads/${encodeSegment(threadId)}/messages/${encodeSegment(messageId)}/image"

    /**
     * 拉取「这台 Mac」本机实时桌面画面：
     * 优先走用户指定的投屏桥接地址；否则依次尝试主服务端 `/api/host-screen` 与同主机 `:8801/api/host-screen`。
     */
    suspend fun fetchHostScreen(
        customBaseUrl: String? = null,
        customToken: String? = null,
        maxWidth: Int = 1280,
        quality: Int = 68,
    ): HostScreenResponse = withContext(Dispatchers.IO) {
        val candidates = mutableListOf<Pair<String, String?>>()
        val trimmedCustom = customBaseUrl?.trim().orEmpty()
        val trimmedToken = customToken?.trim()?.takeIf { it.isNotEmpty() }
        val effectiveToken = trimmedToken ?: token

        if (trimmedCustom.isNotEmpty()) {
            val normalized = if (trimmedCustom.startsWith("http://", true) || trimmedCustom.startsWith("https://", true)) {
                trimmedCustom.trimEnd('/')
            } else {
                "http://${trimmedCustom.trimEnd('/')}"
            }
            candidates.add(normalized to effectiveToken)
        } else {
            candidates.add(baseUrl.trimEnd('/') to (effectiveToken ?: token))
            baseUrl.toHttpUrlOrNull()?.newBuilder()?.port(8801)?.encodedPath("/")?.query(null)?.build()?.toString()?.let {
                candidates.add(it.trimEnd('/') to effectiveToken)
            }
        }

        var lastError: Throwable = OpenMausBotApiException.ServerError(404, "尚未开启本机 Mac 桌面投屏服务")
        for ((root, authToken) in candidates) {
            val baseHttp = root.toHttpUrlOrNull() ?: continue
            val path = if (baseHttp.encodedPath == "/" || baseHttp.encodedPath.isEmpty()) "/api/host-screen" else baseHttp.encodedPath
            val finalUrl = baseHttp.newBuilder()
                .encodedPath(path)
                .setQueryParameter("maxWidth", maxWidth.toString())
                .setQueryParameter("quality", quality.toString())
                .setQueryParameter("format", "json")
                .build()
                .toString()
            val reqBuilder = Request.Builder()
                .url(finalUrl)
                .get()
                .header("Accept", "application/json")
            if (!authToken.isNullOrEmpty()) {
                reqBuilder.header("Authorization", "Bearer $authToken")
            }
            try {
                val raw = executeCallForString(reqBuilder.build())
                return@withContext decode<HostScreenResponse>(raw)
            } catch (e: OpenMausBotApiException.Unauthorized) {
                lastError = e
                if (trimmedCustom.isNotEmpty()) throw e
            } catch (e: Throwable) {
                lastError = e
            }
        }
        throw lastError
    }

    // MARK: - Bot 内置浏览器实时交互流（v1 SSE + Action，原版服务端原生支持）

    fun openBrowserLiveStream(
        botId: String,
        threadId: String?,
        width: Int = 1080,
        height: Int = 720,
    ): Flow<BrowserLiveEvent> = callbackFlow {
        val query = LinkedHashMap<String, String>()
        query["width"] = width.toString()
        query["height"] = height.toString()
        if (!threadId.isNullOrEmpty()) query["threadId"] = threadId

        val url = buildUrl("/api/bots/${encodeSegment(botId)}/browser/live", query)
        if (url == null) {
            close(OpenMausBotApiException.InvalidUrl())
            return@callbackFlow
        }

        val reqBuilder = Request.Builder()
            .url(url)
            .get()
            .header("Accept", "text/event-stream")
            .header("Cache-Control", "no-cache")
        token?.let { reqBuilder.header("Authorization", "Bearer $it") }

        val call = streamClient.newCall(reqBuilder.build())
        val job = launch(Dispatchers.IO) {
            try {
                call.execute().use { resp ->
                    if (resp.code == 401 || resp.code == 403) {
                        close(OpenMausBotApiException.Unauthorized("会话已过期或未授权"))
                        return@launch
                    }
                    if (!resp.isSuccessful) {
                        val rawErr = runCatching { resp.body?.string().orEmpty() }.getOrDefault("")
                        val msg = runCatching { WireJson.decodeFromString<ErrorEnvelope>(rawErr).error }.getOrNull()
                            ?.takeIf { it.isNotBlank() } ?: "浏览器实时流不可用（HTTP ${resp.code}）"
                        close(OpenMausBotApiException.ServerError(resp.code, msg))
                        return@launch
                    }
                    val input = resp.body?.byteStream()
                    if (input == null) {
                        close()
                        return@launch
                    }
                    val decoder = SSEByteStreamDecoder()
                    val buf = ByteArray(4096)
                    while (true) {
                        val read = input.read(buf)
                        if (read < 0) break
                        if (read == 0) continue
                        val events = decoder.feed(buf, read)
                        for (ev in events) {
                            val decoded = BrowserLiveEvent.decode(ev.event, ev.data)
                            if (decoded != null) {
                                trySend(decoded)
                            }
                        }
                    }
                    close()
                }
            } catch (e: Throwable) {
                if (!call.isCanceled()) close(e) else close()
            }
        }

        awaitClose {
            call.cancel()
            job.cancel()
        }
    }.flowOn(Dispatchers.IO)

    suspend fun postBrowserAction(botId: String, threadId: String?, body: JsonObject) {
        val query = if (!threadId.isNullOrEmpty()) mapOf("threadId" to threadId) else emptyMap()
        executeRaw(
            "POST",
            "/api/bots/${encodeSegment(botId)}/browser/action",
            query = query,
            rawJsonBody = WireJson.encodeToString(JsonObject.serializer(), body),
        )
    }

    fun resolveAbsoluteUrl(pathOrUrl: String): String {
        if (pathOrUrl.startsWith("http://", ignoreCase = true) || pathOrUrl.startsWith("https://", ignoreCase = true)) {
            return pathOrUrl
        }
        val cleanBase = baseUrl.trimEnd('/')
        val path = if (pathOrUrl.startsWith("/")) pathOrUrl else "/$pathOrUrl"
        return "$cleanBase$path"
    }

    // MARK: - 关联应用（Connectors / MCP）

    suspend fun fetchConnectorCatalog(): ConnectorCatalogResponse = getJson("/api/connectors/catalog")

    suspend fun fetchConnectedConnectors(fresh: Boolean = false): ConnectorConnectedResponse {
        val headers = if (fresh) mapOf("Cache-Control" to "no-cache") else emptyMap()
        val raw = executeRaw("GET", "/api/connectors/connected", extraHeaders = headers)
        return decode(raw)
    }

    suspend fun fetchConnectorSuggestions(): ConnectorSuggestionsResponse = getJson("/api/connectors/suggestions")

    suspend fun authorizeConnector(slug: String, alias: String? = null): ConnectorAuthorizeResponse =
        postJson("/api/connectors/${encodeSegment(slug)}/authorize", AuthorizeConnectorBody(alias))

    suspend fun disconnectConnector(slug: String, accountId: String? = null) {
        val path = if (!accountId.isNullOrEmpty()) {
            "/api/connectors/${encodeSegment(slug)}/accounts/${encodeSegment(accountId)}"
        } else {
            "/api/connectors/${encodeSegment(slug)}"
        }
        executeRaw("DELETE", path)
    }

    suspend fun fetchMCPServers(): List<MCPServerSummary> {
        val res: MCPServersResponse = getJson("/api/mcp/servers")
        return res.servers.orEmpty()
    }

    suspend fun createMCPServer(
        name: String,
        command: String,
        args: List<String>,
        enabled: Boolean = true,
    ): List<MCPServerSummary> {
        val res: MCPServersResponse = postJson(
            "/api/mcp/servers",
            CreateMcpServerBody(name = name, command = command, args = args, enabled = enabled),
        )
        return res.servers.orEmpty()
    }

    suspend fun deleteMCPServer(name: String): List<MCPServerSummary> {
        val raw = executeRaw("DELETE", "/api/mcp/servers/${encodeSegment(name)}")
        return runCatching { decode<MCPServersResponse>(raw).servers.orEmpty() }.getOrElse { fetchMCPServers() }
    }

    // MARK: - 图片上传、带鉴权二进制下载与语音合成

    suspend fun uploadImage(data: ByteArray, mime: String = "image/jpeg", uploadId: String = UUID.randomUUID().toString()): UploadedAttachment =
        withContext(Dispatchers.IO) {
            val url = buildUrl("/api/attachments", mapOf("uploadId" to uploadId)) ?: throw OpenMausBotApiException.InvalidUrl()
            val reqBuilder = Request.Builder()
                .url(url)
                .post(data.toRequestBody(mime.toMediaType()))
            token?.let { reqBuilder.header("Authorization", "Bearer $it") }
            val raw = executeCallForString(reqBuilder.build())
            decode(raw)
        }

    suspend fun fetchAuthenticatedBytes(pathOrUrl: String): ByteArray = withContext(Dispatchers.IO) {
        val resolved = UploadedAttachment.httpPath(pathOrUrl)
        val fullUrl = if (resolved.startsWith("http://", ignoreCase = true) || resolved.startsWith("https://", ignoreCase = true)) {
            resolved
        } else {
            val path = if (resolved.startsWith("/")) resolved else "/$resolved"
            buildUrl(path) ?: throw OpenMausBotApiException.InvalidUrl()
        }
        val reqBuilder = Request.Builder().url(fullUrl).get()
        token?.let { reqBuilder.header("Authorization", "Bearer $it") }
        try {
            apiClient.newCall(reqBuilder.build()).execute().use { resp ->
                if (resp.code == 401 || resp.code == 403) {
                    throw OpenMausBotApiException.Unauthorized("鉴权失败")
                }
                if (!resp.isSuccessful) {
                    throw OpenMausBotApiException.ServerError(resp.code, "资源读取失败")
                }
                resp.body?.bytes() ?: ByteArray(0)
            }
        } catch (e: OpenMausBotApiException) {
            throw e
        } catch (e: IOException) {
            throw OpenMausBotApiException.Network(e.localizedMessage ?: "连接中断")
        }
    }

    suspend fun speakText(text: String, botId: String? = null, voiceId: String? = null): ByteArray =
        withContext(Dispatchers.IO) {
            val url = buildUrl("/api/tts/speak") ?: throw OpenMausBotApiException.InvalidUrl()
            val payload = WireJson.encodeToString(SpeakBody(text, botId, voiceId))
            val reqBuilder = Request.Builder()
                .url(url)
                .post(payload.toRequestBody(jsonMedia))
            token?.let { reqBuilder.header("Authorization", "Bearer $it") }
            try {
                apiClient.newCall(reqBuilder.build()).execute().use { resp ->
                    if (!resp.isSuccessful) {
                        throw OpenMausBotApiException.ServerError(resp.code, "语音合成不可用")
                    }
                    resp.body?.bytes() ?: ByteArray(0)
                }
            } catch (e: OpenMausBotApiException) {
                throw e
            } catch (e: IOException) {
                throw OpenMausBotApiException.Network(e.localizedMessage ?: "语音合成连接失败")
            }
        }

    // MARK: - 逐字节 SSE 实时事件流

    fun openEventStream(sinceCursor: String?, includeScreens: Boolean = false): Flow<SSEFrameEnvelope> = callbackFlow {
        val query = LinkedHashMap<String, String>()
        query["frames"] = "thread"
        if (!includeScreens) query["screens"] = "off"
        if (!sinceCursor.isNullOrEmpty()) query["since"] = sinceCursor

        val url = buildUrl("/api/events", query)
        if (url == null) {
            close(OpenMausBotApiException.InvalidUrl())
            return@callbackFlow
        }

        val reqBuilder = Request.Builder()
            .url(url)
            .get()
            .header("Accept", "text/event-stream")
            .header("Cache-Control", "no-cache")
        token?.let { reqBuilder.header("Authorization", "Bearer $it") }
        if (!sinceCursor.isNullOrEmpty()) {
            reqBuilder.header("Last-Event-ID", sinceCursor)
        }

        val call = streamClient.newCall(reqBuilder.build())
        val job = launch(Dispatchers.IO) {
            try {
                call.execute().use { resp ->
                    if (resp.code == 401 || resp.code == 403) {
                        close(OpenMausBotApiException.Unauthorized("会话已过期或未授权"))
                        return@launch
                    }
                    if (!resp.isSuccessful) {
                        close(OpenMausBotApiException.ServerError(resp.code, "事件流连接失败"))
                        return@launch
                    }
                    val input = resp.body?.byteStream()
                    if (input == null) {
                        close()
                        return@launch
                    }
                    val decoder = SSEByteStreamDecoder()
                    val buf = ByteArray(4096)
                    while (true) {
                        val read = input.read(buf)
                        if (read < 0) break
                        if (read == 0) continue
                        val events = decoder.feed(buf, read)
                        for (ev in events) {
                            val frame = ServerFrame.decode(ev.data)
                            if (frame != null) {
                                trySend(SSEFrameEnvelope(id = ev.id, frame = frame))
                            }
                        }
                    }
                    close()
                }
            } catch (e: Throwable) {
                if (!call.isCanceled()) {
                    close(e)
                } else {
                    close()
                }
            }
        }

        awaitClose {
            call.cancel()
            job.cancel()
        }
    }.flowOn(Dispatchers.IO)

    // MARK: - 底层 HTTP 辅助

    private fun buildUrl(path: String, query: Map<String, String> = emptyMap()): String? {
        val cleanBase = baseUrl.trimEnd('/')
        val httpUrl = "$cleanBase$path".toHttpUrlOrNull() ?: return null
        if (query.isEmpty()) return httpUrl.toString()
        val builder = httpUrl.newBuilder()
        for ((k, v) in query) {
            builder.addQueryParameter(k, v)
        }
        return builder.build().toString()
    }

    private fun encodeSegment(segment: String): String =
        URLEncoder.encode(segment, StandardCharsets.UTF_8.name()).replace("+", "%20")

    private suspend inline fun <reified T> getJson(path: String, query: Map<String, String> = emptyMap()): T {
        val raw = executeRaw("GET", path, query = query)
        return decode(raw)
    }

    private suspend inline fun <reified Body, reified T> postJson(
        path: String,
        body: Body,
        authenticated: Boolean = true,
    ): T {
        val payload = WireJson.encodeToString(body)
        val raw = executeRaw("POST", path, rawJsonBody = payload, authenticated = authenticated)
        return decode(raw)
    }

    private suspend inline fun <reified Body, reified T> patchJson(path: String, body: Body): T {
        val payload = WireJson.encodeToString(body)
        val raw = executeRaw("PATCH", path, rawJsonBody = payload)
        return decode(raw)
    }

    private suspend inline fun <reified Body> postEmpty(path: String, body: Body) {
        val payload = WireJson.encodeToString(body)
        executeRaw("POST", path, rawJsonBody = payload)
    }

    private suspend fun executeRaw(
        method: String,
        path: String,
        query: Map<String, String> = emptyMap(),
        rawJsonBody: String? = null,
        extraHeaders: Map<String, String> = emptyMap(),
        authenticated: Boolean = true,
    ): String = withContext(Dispatchers.IO) {
        val url = buildUrl(path, query) ?: throw OpenMausBotApiException.InvalidUrl()
        val builder = Request.Builder()
            .url(url)
            .header("Accept", "application/json")
        if (authenticated) {
            token?.let { builder.header("Authorization", "Bearer $it") }
        }
        for ((k, v) in extraHeaders) {
            builder.header(k, v)
        }
        when (method) {
            "GET" -> builder.get()
            "DELETE" -> if (rawJsonBody != null) builder.delete(rawJsonBody.toRequestBody(jsonMedia)) else builder.delete()
            "POST" -> builder.post((rawJsonBody ?: "{}").toRequestBody(jsonMedia))
            "PATCH" -> builder.patch((rawJsonBody ?: "{}").toRequestBody(jsonMedia))
            else -> builder.method(method, rawJsonBody?.toRequestBody(jsonMedia))
        }
        executeCallForString(builder.build())
    }

    private fun executeCallForString(request: Request): String {
        try {
            apiClient.newCall(request).execute().use { resp ->
                val text = resp.body?.string().orEmpty()
                if (resp.code == 401 || resp.code == 403) {
                    val msg = runCatching { WireJson.decodeFromString<ErrorEnvelope>(text).error }.getOrNull().orEmpty()
                    throw OpenMausBotApiException.Unauthorized(msg)
                }
                if (!resp.isSuccessful) {
                    val msg = runCatching { WireJson.decodeFromString<ErrorEnvelope>(text).error }.getOrNull().orEmpty()
                    throw OpenMausBotApiException.ServerError(resp.code, msg)
                }
                return text
            }
        } catch (e: OpenMausBotApiException) {
            throw e
        } catch (e: IOException) {
            throw OpenMausBotApiException.Network(e.localizedMessage ?: "连接失败")
        }
    }

    private inline fun <reified T> decode(raw: String): T = try {
        WireJson.decodeFromString<T>(raw)
    } catch (e: Throwable) {
        throw OpenMausBotApiException.Decoding(e.localizedMessage ?: "JSON 格式不匹配")
    }

    companion object {
        /** 并发竞速探测全部候选端点（局域网 / Tailscale / 公网），优选最快返回 HTTP 200 的地址。 */
        suspend fun selectReachableUrl(candidates: List<String>): String? = coroutineScope {
            if (candidates.isEmpty()) return@coroutineScope null
            if (candidates.size == 1) return@coroutineScope candidates[0]

            val probeClient = OkHttpClient.Builder()
                .connectTimeout(3, TimeUnit.SECONDS)
                .callTimeout(3500, TimeUnit.MILLISECONDS)
                .build()

            val results = candidates.map { candidate ->
                async(Dispatchers.IO) {
                    val url = "${candidate.trimEnd('/')}/api/health"
                    val start = System.nanoTime()
                    val ok = runCatching {
                        val req = Request.Builder().url(url).get().build()
                        probeClient.newCall(req).execute().use { it.code == 200 }
                    }.getOrDefault(false)
                    if (ok) candidate to (System.nanoTime() - start) else null
                }
            }.awaitAll().filterNotNull()

            results.minByOrNull { it.second }?.first ?: candidates.first()
        }
    }
}
