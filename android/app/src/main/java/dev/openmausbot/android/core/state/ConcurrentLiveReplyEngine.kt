package dev.openmausbot.android.core.state

import dev.openmausbot.android.core.models.MessageSpeaker
import dev.openmausbot.android.core.models.RuntimeEvent
import dev.openmausbot.android.core.models.WireMessage

data class LiveReplyItem(
    val key: String,
    val itemId: String? = null,
    val turnId: String? = null,
    val botId: String? = null,
    var text: String = "",
    var thinking: String = "",
    val at: Double,
    var done: Boolean = false,
    var savedAs: String? = null,
)

/**
 * 纯 Kotlin 多 Bot 并发流式气泡状态机（1:1 对齐 iOS `ConcurrentLiveReplyEngine` 与 Web `live-reply.ts`）：
 * 1. 同一群聊线程内允许多个不同 botId 的流式气泡并行生长，互不清空；
 * 2. 单成员 `turn.started` / `turn.completed` 仅收敛自身未落盘项，不影响并发队友；
 * 3. 支持实时 `reasoning_text` 思考态流式预览，正文到达后平滑无缝替换；
 * 4. 持久化 `WireMessage` 落盘匹配后自动无缝接管，零重复气泡与闪烁。
 */
class ConcurrentLiveReplyEngine {
    private data class ThreadState(
        val items: MutableList<LiveReplyItem> = mutableListOf(),
        var skipping: Boolean = false,
    )

    private val threads = LinkedHashMap<String, ThreadState>()
    private val seenEventIds = ArrayDeque<String>()
    private val seenEventSet = HashSet<String>()
    private val maxSeenEvents = 4096
    private val maxItemsPerThread = 32
    private var gapped = false
    private val boundarySinceGap = HashSet<String>()

    @Synchronized
    fun items(threadId: String): List<LiveReplyItem> =
        threads[threadId]?.items?.map { it.copy() } ?: emptyList()

    @Synchronized
    fun apply(event: RuntimeEvent, nowMs: Double = System.currentTimeMillis().toDouble()) {
        val threadId = event.threadId
        val state = threads[threadId] ?: ThreadState()

        when (event.type) {
            "content.delta" -> {
                val isText = event.streamKind == "assistant_text"
                val isThinking = event.streamKind == "reasoning_text"
                val delta = event.delta
                if ((!isText && !isThinking) || delta.isNullOrEmpty() || !markFirstSeen(event.eventId) || state.skipping) {
                    return
                }
                if (gapped && !boundarySinceGap.contains(threadId)) return

                val idx = matchingOpenIndex(
                    items = state.items,
                    itemId = if (isText) event.itemId else null,
                    turnId = event.turnId,
                    botId = event.botId,
                )
                if (idx != null) {
                    val cur = state.items[idx]
                    if (!cur.done) {
                        if (isText) {
                            cur.text += delta
                        } else {
                            cur.thinking += delta
                            if (cur.thinking.length > 400) {
                                cur.thinking = cur.thinking.takeLast(320)
                            }
                        }
                    }
                } else {
                    state.items.removeAll { item ->
                        !item.done && (event.botId == null || item.botId == null || item.botId == event.botId)
                    }
                    state.items.add(
                        LiveReplyItem(
                            key = event.itemId ?: event.eventId,
                            itemId = if (isText) event.itemId else null,
                            turnId = event.turnId,
                            botId = event.botId,
                            text = if (isText) delta else "",
                            thinking = if (isThinking) delta else "",
                            at = nowMs,
                            done = false,
                        )
                    )
                    if (state.items.size > maxItemsPerThread) {
                        val drop = state.items.size - maxItemsPerThread
                        repeat(drop) { state.items.removeAt(0) }
                    }
                }
                save(state, threadId)
            }

            "item.completed" -> {
                if (event.itemType != "assistant_text" || !markFirstSeen(event.eventId)) return
                if (gapped) boundarySinceGap.add(threadId)
                val idx = matchingOpenIndex(state.items, event.itemId, event.turnId, event.botId)
                if (idx != null && !state.items[idx].done) {
                    event.text?.let { state.items[idx].text = it }
                    state.items[idx].done = true
                }
                state.skipping = false
                save(state, threadId)
            }

            "item.started" -> {
                if (event.itemType == "tool" && gapped) {
                    boundarySinceGap.add(threadId)
                }
            }

            "turn.started" -> {
                if (gapped) boundarySinceGap.add(threadId)
                val kept = state.items.filter { item ->
                    if (event.botId != null && item.botId != null && item.botId != event.botId) {
                        true
                    } else {
                        item.savedAs != null && event.turnId != null && item.turnId == event.turnId
                    }
                }
                state.items.clear()
                state.items.addAll(kept)
                state.skipping = false
                save(state, threadId)
            }

            "turn.completed", "cap.exhausted", "session.exited" -> {
                handleTurnEnd(event, state, threadId)
            }

            "runtime.error" -> {
                if (event.terminal == true) {
                    handleTurnEnd(event, state, threadId)
                }
            }
        }
    }

    @Synchronized
    fun noteSavedMessage(threadId: String, message: WireMessage) {
        if (message.role != "bot" || message.kind != "text") return
        val state = threads[threadId] ?: return
        if (state.items.any { it.savedAs == message.id }) return

        val idx = if (message.itemId != null) {
            state.items.indexOfFirst { it.itemId == message.itemId }
        } else {
            state.items.indexOfFirst { item ->
                item.itemId == null && item.done && item.savedAs == null && sameTurn(item.turnId, message.turnId)
            }
        }
        if (idx >= 0) {
            state.items[idx].savedAs = message.id
            save(state, threadId)
        }
    }

    @Synchronized
    fun liveMessages(
        threadId: String,
        transcript: List<WireMessage>,
        speakerResolver: (String?) -> MessageSpeaker?,
    ): List<WireMessage> {
        val state = threads[threadId] ?: return emptyList()
        if (state.items.isEmpty()) return emptyList()

        val savedIds = transcript.mapTo(HashSet()) { it.id }
        val savedItemIds = transcript.mapNotNullTo(HashSet()) { it.itemId }

        val remaining = mutableListOf<LiveReplyItem>()
        val rows = mutableListOf<WireMessage>()

        for (item in state.items) {
            val settledByItem = item.itemId?.let { savedItemIds.contains(it) } == true
            val settledById = item.savedAs?.let { savedIds.contains(it) } == true
            if (settledByItem || settledById) continue

            remaining.add(item)
            val shown = item.text.trim()
            if (shown.isNotEmpty()) {
                rows.add(
                    WireMessage(
                        id = "live:${item.key}",
                        role = "bot",
                        kind = "text",
                        text = item.text,
                        at = item.at,
                        turnId = item.turnId,
                        itemId = item.itemId,
                        from = speakerResolver(item.botId),
                    )
                )
            } else if (item.thinking.trim().isNotEmpty() && !item.done) {
                val compact = item.thinking.replace('\n', ' ').trim()
                val preview = if (compact.length > 72) "…${compact.takeLast(72)}" else compact
                rows.add(
                    WireMessage(
                        id = "live:thinking:${item.key}",
                        role = "bot",
                        kind = "thinking",
                        text = preview,
                        at = item.at,
                        turnId = item.turnId,
                        itemId = item.itemId,
                        from = speakerResolver(item.botId),
                    )
                )
            }
        }

        if (remaining.size != state.items.size) {
            state.items.clear()
            state.items.addAll(remaining)
            save(state, threadId)
        }
        return rows
    }

    @Synchronized
    fun stop(threadId: String) {
        val state = threads[threadId] ?: ThreadState()
        state.skipping = true
        save(state, threadId)
    }

    @Synchronized
    fun markStreamGap() {
        gapped = true
        boundarySinceGap.clear()
        val iterator = threads.entries.iterator()
        while (iterator.hasNext()) {
            val (_, state) = iterator.next()
            state.items.removeAll { it.savedAs == null }
            if (state.items.isEmpty() && !state.skipping) {
                iterator.remove()
            }
        }
    }

    @Synchronized
    fun reset() {
        threads.clear()
        seenEventIds.clear()
        seenEventSet.clear()
        gapped = false
        boundarySinceGap.clear()
    }

    private fun handleTurnEnd(event: RuntimeEvent, state: ThreadState, threadId: String) {
        if (gapped) boundarySinceGap.add(threadId)
        val scopedEnd = event.botId != null
        val kept = state.items.filter { item ->
            if (item.savedAs != null) return@filter true
            if (scopedEnd && item.botId != null && item.botId != event.botId) return@filter true
            if (scopedEnd && event.turnId != null && item.turnId != null && item.turnId != event.turnId) return@filter true
            false
        }
        state.items.clear()
        state.items.addAll(kept)
        state.skipping = false
        save(state, threadId)
    }

    private fun matchingOpenIndex(
        items: List<LiveReplyItem>,
        itemId: String?,
        turnId: String?,
        botId: String?,
    ): Int? {
        if (itemId != null) {
            val idx = items.indexOfFirst { it.itemId == itemId }
            return if (idx >= 0) idx else null
        }
        for (i in items.indices.reversed()) {
            val item = items[i]
            if (item.itemId == null && !item.done && sameTurn(item.turnId, turnId) &&
                (botId == null || item.botId == null || item.botId == botId)
            ) {
                return i
            }
            if (botId == null) break
        }
        return null
    }

    private fun sameTurn(a: String?, b: String?): Boolean = a == null || b == null || a == b

    private fun markFirstSeen(eventId: String): Boolean {
        if (!seenEventSet.add(eventId)) return false
        seenEventIds.addLast(eventId)
        if (seenEventIds.size > maxSeenEvents) {
            seenEventSet.remove(seenEventIds.removeFirst())
        }
        return true
    }

    private fun save(state: ThreadState, threadId: String) {
        if (state.items.isEmpty() && !state.skipping) {
            threads.remove(threadId)
        } else {
            threads[threadId] = state
        }
    }
}
