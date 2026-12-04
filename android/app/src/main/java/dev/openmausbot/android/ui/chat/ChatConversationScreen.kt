package dev.openmausbot.android.ui.chat

import android.Manifest
import android.content.pm.PackageManager
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.PickVisualMediaRequest
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.animation.AnimatedVisibility
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.animation.scaleIn
import androidx.compose.foundation.ExperimentalFoundationApi
import androidx.compose.foundation.Image
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.combinedClickable
import androidx.compose.foundation.horizontalScroll
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.IntrinsicSize
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.imePadding
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.statusBarsPadding
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.lazy.rememberLazyListState
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.BasicTextField
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.rounded.ArrowBackIos
import androidx.compose.material.icons.automirrored.rounded.Reply
import androidx.compose.material.icons.rounded.Add
import androidx.compose.material.icons.rounded.ArrowUpward
import androidx.compose.material.icons.rounded.Close
import androidx.compose.material.icons.rounded.Description
import androidx.compose.material.icons.rounded.DesktopWindows
import androidx.compose.material.icons.rounded.Error
import androidx.compose.material.icons.rounded.Image
import androidx.compose.material.icons.rounded.KeyboardArrowDown
import androidx.compose.material.icons.rounded.Mic
import androidx.compose.material.icons.rounded.MicOff
import androidx.compose.material.icons.rounded.MoreHoriz
import androidx.compose.material.icons.rounded.PlayCircle
import androidx.compose.material.icons.rounded.Refresh
import androidx.compose.material.icons.rounded.Schedule
import androidx.compose.material.icons.rounded.StopCircle
import androidx.compose.material.icons.rounded.Warning
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.DropdownMenu
import androidx.compose.material3.DropdownMenuItem
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.derivedStateOf
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableLongStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.SolidColor
import androidx.compose.ui.graphics.asImageBitmap
import androidx.compose.ui.hapticfeedback.HapticFeedbackType
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.platform.LocalClipboardManager
import androidx.compose.ui.platform.LocalConfiguration
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalHapticFeedback
import androidx.compose.ui.text.AnnotatedString
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.core.content.ContextCompat
import dev.openmausbot.android.core.models.WireAttachment
import dev.openmausbot.android.core.models.WireBot
import dev.openmausbot.android.core.models.WireGroup
import dev.openmausbot.android.core.models.WireMessage
import dev.openmausbot.android.core.text.AttachmentMarkup
import dev.openmausbot.android.core.text.ParsedInlineAttachment
import dev.openmausbot.android.state.AppStore
import dev.openmausbot.android.state.ChatTarget
import dev.openmausbot.android.state.FailedSendItem
import dev.openmausbot.android.state.PendingQueuedMessage
import dev.openmausbot.android.state.SpeechDictationController
import dev.openmausbot.android.ui.components.AuthenticatedImage
import dev.openmausbot.android.ui.components.BotMascotAvatar
import dev.openmausbot.android.ui.components.MarkdownContent
import dev.openmausbot.android.ui.components.RoomAvatar
import dev.openmausbot.android.ui.sheets.ComputerSheetTab
import dev.openmausbot.android.ui.sheets.FullscreenBitmapDialog
import dev.openmausbot.android.ui.theme.GlisseGlassVariant
import dev.openmausbot.android.ui.theme.LocalGrokColors
import dev.openmausbot.android.ui.theme.grokFloatingGlass
import dev.openmausbot.android.ui.theme.grokLiquidInteractive
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import java.io.ByteArrayOutputStream
import java.text.SimpleDateFormat
import java.util.Calendar
import java.util.Date
import java.util.Locale

private sealed interface ChatRenderEntry {
    val id: String
    val at: Double

    data class Message(
        val message: WireMessage,
        val showTimeDivider: Boolean,
        val timeDividerText: String?,
        val showSpeakerName: Boolean,
        val showSpeakerAvatar: Boolean,
        val speakerBot: WireBot?,
        val quotedMessage: WireMessage?,
        val displayText: String,
        val imagePaths: List<String>,
        val audioList: List<WireAttachment>,
        val fileNames: List<String>,
        val handoff: HandoffTarget?,
        val isShortUserPill: Boolean,
    ) : ChatRenderEntry {
        override val id: String get() = message.id
        override val at: Double get() = message.at
    }

    data class ActivityRun(
        override val id: String,
        val steps: List<WireMessage>,
        val thinking: List<String>,
        override val at: Double,
    ) : ChatRenderEntry
}

private data class ChatFeedSnapshot(
    val entries: List<ChatRenderEntry>,
    val tailSteps: List<WireMessage>,
    val tailThinking: List<String>,
)

/**
 * 1:1 像素级复刻原版 Grok Bot / iOS / 电脑版聊天页：
 * - 液态毛玻璃三件套悬浮顶栏（左返回+其他会话未读黑圆角标 / 中群头像或单聊模型副标胶囊 / 右 `···` 按钮）；
 * - 居中时间分隔行（`今天 上午11:24`）；
 * - 无描边 `#F2F2F4` Bot 气泡 + 纯黑胶囊用户短消息 + 群聊连发收尾左下角 20dp 有机小头像；
 * - 居中 `发消息给 [小吉祥物] 队友名` 协作行；
 * - 历史命令步骤自动归拢为单行折叠胶囊（`✓ 已执行 N 步操作 ⌄`），自动过滤系统通知/自动授权噪音，点开才展开命令清单；
 * - Bot 工作中在消息流末尾直接展示旋转打转的小 Bot 吉祥物 + 趣味中文状态词（`正在琢磨 ⌄` / `正在一点点推进 ⌄`），点击小框展开实时命令；
 * - 底部一体化悬浮大圆角胶囊输入栏（内嵌 `+` 选图 + 无框输入 + 语音麦克风/发送/停止三态圆钮）。
 */
@Composable
fun ChatConversationScreen(
    store: AppStore,
    target: ChatTarget,
    onBack: () -> Unit,
    onOpenRoomSettings: (String) -> Unit,
    onOpenBotModel: (String) -> Unit,
    onOpenBotComputer: (String?, ComputerSheetTab) -> Unit,
) {
    val c = LocalGrokColors.current
    val context = LocalContext.current
    val haptic = LocalHapticFeedback.current
    val scope = rememberCoroutineScope()
    val listState = rememberLazyListState()
    val screenWidthDp = LocalConfiguration.current.screenWidthDp.dp

    val group: WireGroup? = if (target is ChatTarget.Group) {
        store.groups.firstOrNull { it.id == target.groupId }
    } else null

    val bot: WireBot? = if (target is ChatTarget.Bot) {
        store.bots.firstOrNull { it.id == target.botId }
    } else null

    val threadId = group?.threadId ?: bot?.threadId ?: ""
    val botMap = remember(store.bots) { store.bots.associateBy { it.id } }
    val groupMembers = remember(group?.memberIds, botMap) {
        group?.memberIds?.mapNotNull { botMap[it] }.orEmpty()
    }
    val otherUnread = store.otherUnreadCount(excluding = target)

    val allMessages = store.displayedMessages(target)
    val messages = remember(allMessages) {
        allMessages.filter { msg ->
            if (msg.reaction != null) return@filter false
            if (msg.kind == "digest") return@filter false
            when (msg.kind) {
                "text" -> {
                    val hasText = !msg.text.isNullOrBlank()
                    val hasAtt = !msg.attachments.isNullOrEmpty()
                    hasText || hasAtt
                }
                "thinking" -> true
                "options" -> msg.card != null
                "activity" -> msg.tool != null
                "screen" -> msg.hasImage == true || !msg.png.isNullOrEmpty()
                else -> false
            }
        }
    }

    val isWorking = group?.isCurrentlyWorking ?: (bot?.isWorking == true)
    val hasLiveStreamingText = remember(messages) {
        messages.any { it.isLivePlaceholder && !it.text.isNullOrBlank() }
    }

    val concurrentWorkers = remember(group, bot, groupMembers) {
        if (group == null) {
            if (bot?.isWorking == true) listOf(bot) else emptyList()
        } else {
            val activeIds = group.activeThreadSpeakerIds
            val map = groupMembers.associateBy { it.id }
            val result = activeIds.mapNotNull { map[it] }.toMutableList()
            val seen = result.mapTo(HashSet()) { it.id }
            for (m in groupMembers) {
                if (!seen.contains(m.id) && (m.busy == true || m.waitingForTeammates == true)) {
                    result.add(m)
                }
            }
            result
        }
    }

    var draftText by remember { mutableStateOf("") }
    var replyToMessage by remember { mutableStateOf<WireMessage?>(null) }
    var pendingAttachments by remember { mutableStateOf<List<ParsedInlineAttachment>>(emptyList()) }
    var uploadingImage by remember { mutableStateOf(false) }
    var previewImagePath by remember { mutableStateOf<String?>(null) }
    var previewInlineBitmap by remember { mutableStateOf<Bitmap?>(null) }
    var rawMessageIds by remember { mutableStateOf<Set<String>>(emptySet()) }

    val dictation = remember(context) { SpeechDictationController(context) }
    DisposableEffect(dictation) {
        onDispose { dictation.destroy() }
    }

    val audioPermLauncher = rememberLauncherForActivityResult(ActivityResultContracts.RequestPermission()) { granted ->
        if (granted) {
            dictation.start(draftText) { spoken -> draftText = spoken }
        } else {
            dictation.errorMessage = "请在系统设置中允许 OpenMausBot 使用麦克风"
        }
    }

    val photoPickerLauncher = rememberLauncherForActivityResult(
        ActivityResultContracts.PickMultipleVisualMedia(4)
    ) { uris ->
        if (uris.isEmpty()) return@rememberLauncherForActivityResult
        scope.launch {
            uploadingImage = true
            try {
                for (uri in uris) {
                    val jpegBytes = withContext(Dispatchers.IO) {
                        runCatching {
                            context.contentResolver.openInputStream(uri)?.use { input ->
                                val raw = input.readBytes()
                                val bmp = BitmapFactory.decodeByteArray(raw, 0, raw.size)
                                if (bmp != null) {
                                    val baos = ByteArrayOutputStream()
                                    bmp.compress(Bitmap.CompressFormat.JPEG, 82, baos)
                                    baos.toByteArray()
                                } else raw
                            }
                        }.getOrNull()
                    } ?: continue
                    runCatching { store.uploadImageBytes(jpegBytes, "image/jpeg") }.getOrNull()?.let { uploaded ->
                        pendingAttachments = pendingAttachments + ParsedInlineAttachment(
                            kind = "image",
                            path = uploaded.path,
                            name = uploaded.name ?: "photo.jpg",
                        )
                    }
                }
            } finally {
                uploadingImage = false
            }
        }
    }

    val mentionSuggestions = remember(group, groupMembers, draftText) {
        if (group == null) return@remember emptyList<WireBot>()
        val query = AttachmentMarkup.activeMentionQuery(draftText) ?: return@remember emptyList()
        if (query.isEmpty()) groupMembers else groupMembers.filter { it.name.contains(query, ignoreCase = true) }
    }

    val shouldShowWorkingRow = concurrentWorkers.isNotEmpty() || isWorking || store.pendingThinkingThreads.contains(threadId)
    val currentThreadRev = store.threadRevision(threadId)

    val feed = remember(messages, botMap, group, shouldShowWorkingRow) {
        val msgById = messages.associateBy { it.id }
        val isGroupChat = group != null

        // 中间列表：先完成活动归拢，再单次 O(N) 预计算所有显示属性（时间分隔、连发聚拢、引用查找、附件拆分）
        val rawItems = ArrayList<Any>(messages.size)
        val runSteps = mutableListOf<WireMessage>()
        val runThinking = mutableListOf<String>()
        var runStartAt = 0.0
        var runAnchorId = ""

        fun flushBufferedRun() {
            val visibleSteps = runSteps.filter { m ->
                val t = m.tool
                t != null && !ActivityHelpers.isSystemNoise(t)
            }
            val nonEmptyThinking = runThinking.filter { it.isNotEmpty() }
            if (visibleSteps.isNotEmpty() || nonEmptyThinking.isNotEmpty()) {
                rawItems.add(
                    ChatRenderEntry.ActivityRun(
                        id = "run-$runAnchorId",
                        steps = runSteps.toList(),
                        thinking = nonEmptyThinking,
                        at = runStartAt,
                    )
                )
            }
            runSteps.clear()
            runThinking.clear()
            runStartAt = 0.0
            runAnchorId = ""
        }

        for (msg in messages) {
            if (msg.kind == "activity" && msg.tool != null) {
                val handoff = ActivityHelpers.resolveHandoff(msg, msg.tool, store.bots)
                if (handoff != null) {
                    flushBufferedRun()
                    rawItems.add(msg to handoff)
                } else {
                    if (runAnchorId.isEmpty()) {
                        runAnchorId = msg.id
                        runStartAt = msg.at
                    }
                    runSteps.add(msg)
                }
            } else if (msg.kind == "thinking") {
                val trimmed = msg.text?.trim().orEmpty()
                if (trimmed.isNotEmpty()) {
                    if (runAnchorId.isEmpty()) {
                        runAnchorId = msg.id
                        runStartAt = msg.at
                    }
                    runThinking.add(trimmed)
                }
            } else {
                flushBufferedRun()
                rawItems.add(msg to null)
            }
        }

        val tailSteps: List<WireMessage>
        val tailThinking: List<String>
        if (shouldShowWorkingRow) {
            tailSteps = runSteps.toList()
            tailThinking = runThinking.filter { it.isNotEmpty() }
        } else {
            flushBufferedRun()
            tailSteps = emptyList()
            tailThinking = emptyList()
        }

        fun rawAt(item: Any?): Double? = when (item) {
            is ChatRenderEntry.ActivityRun -> item.at
            is Pair<*, *> -> (item.first as? WireMessage)?.at
            else -> null
        }

        fun rawMessage(item: Any?): WireMessage? = (item as? Pair<*, *>)?.first as? WireMessage

        val entries = ArrayList<ChatRenderEntry>(rawItems.size)
        for (index in rawItems.indices) {
            val raw = rawItems[index]
            if (raw is ChatRenderEntry.ActivityRun) {
                entries.add(raw)
                continue
            }
            @Suppress("UNCHECKED_CAST")
            val pair = raw as Pair<WireMessage, HandoffTarget?>
            val message = pair.first
            val handoff = pair.second

            val prevRaw = if (index > 0) rawItems[index - 1] else null
            val nextRaw = if (index + 1 < rawItems.size) rawItems[index + 1] else null
            val prevMsg = rawMessage(prevRaw)
            val nextMsg = rawMessage(nextRaw)

            val showTimeDivider = shouldShowTimestampDivider(rawAt(prevRaw), message)
            val timeDividerText = if (showTimeDivider) formatChatTimestampDivider(message.at) else null

            val isSamePrevSpeaker = !showTimeDivider &&
                prevMsg != null && !prevMsg.isUser && prevMsg.kind == "text" &&
                prevMsg.from?.botId == message.from?.botId

            val nextShowsTime = nextMsg != null && shouldShowTimestampDivider(message.at, nextMsg)
            val isSameNextSpeaker = !nextShowsTime &&
                nextMsg != null && !nextMsg.isUser && nextMsg.kind == "text" &&
                nextMsg.from?.botId == message.from?.botId

            val showSpeakerName = isGroupChat && !message.isUser && message.kind == "text" && !isSamePrevSpeaker
            val showSpeakerAvatar = isGroupChat && !message.isUser && message.kind == "text" && !isSameNextSpeaker
            val speakerBot = message.from?.botId?.let { botMap[it] }
            val quotedMsg = message.replyToId?.let { msgById[it] }

            val parsed = AttachmentMarkup.split(message.text.orEmpty())
            val imagePaths = parsed.images.map { it.path } + message.attachments.orEmpty().filter { it.kind == "image" }.map { it.path }
            val audioList = message.attachments.orEmpty().filter { it.kind == "audio" }
            val fileNames = parsed.files.map { it.name } + message.attachments.orEmpty().filter { it.kind == "file" }.mapNotNull { it.name }

            val isShortUserPill = message.isUser &&
                quotedMsg == null &&
                imagePaths.isEmpty() &&
                audioList.isEmpty() &&
                fileNames.isEmpty() &&
                !parsed.displayText.contains('\n') &&
                parsed.displayText.length <= 18

            entries.add(
                ChatRenderEntry.Message(
                    message = message,
                    showTimeDivider = showTimeDivider,
                    timeDividerText = timeDividerText,
                    showSpeakerName = showSpeakerName,
                    showSpeakerAvatar = showSpeakerAvatar,
                    speakerBot = speakerBot,
                    quotedMessage = quotedMsg,
                    displayText = parsed.displayText,
                    imagePaths = imagePaths,
                    audioList = audioList,
                    fileNames = fileNames,
                    handoff = handoff,
                    isShortUserPill = isShortUserPill,
                )
            )
        }

        ChatFeedSnapshot(entries = entries, tailSteps = tailSteps, tailThinking = tailThinking)
    }

    val pendingQueued = store.pendingQueuedByThread[threadId].orEmpty()
    val failedSends = store.failedSendsByThread[threadId].orEmpty()

    var isPinnedToBottom by remember(threadId) { mutableStateOf(true) }
    var unreadBelowCount by remember(threadId) { mutableIntStateOf(0) }
    var seenTextIds by remember(threadId) { mutableStateOf<Set<String>>(emptySet()) }
    var suppressUnpinUntilMs by remember(threadId) { mutableLongStateOf(System.currentTimeMillis() + 600L) }
    // 加载更早消息前的像素级锚点（anchorEntryKey, scrollOffset），新消息前插完毕瞬间无闪烁锁回原位
    var pendingPrependAnchor by remember(threadId) { mutableStateOf<Pair<String, Int>?>(null) }

    val isAtBottom by remember {
        derivedStateOf {
            val info = listState.layoutInfo
            val total = info.totalItemsCount
            if (total == 0) return@derivedStateOf true
            val lastVisible = info.visibleItemsInfo.lastOrNull() ?: return@derivedStateOf true
            lastVisible.index >= total - 2 && (lastVisible.offset + lastVisible.size <= info.viewportEndOffset + 120)
        }
    }

    LaunchedEffect(isAtBottom, listState.isScrollInProgress) {
        if (!isAtBottom) {
            if (listState.isScrollInProgress) {
                // 用户手指主动上翻看其他 Bot 长文时，立刻解除自动跟随，绝不抢拉
                suppressUnpinUntilMs = 0L
                isPinnedToBottom = false
            } else if (System.currentTimeMillis() >= suppressUnpinUntilMs) {
                isPinnedToBottom = false
            }
        } else {
            isPinnedToBottom = true
            if (unreadBelowCount != 0) unreadBelowCount = 0
        }
    }

    val savedTextMessageIds = remember(messages) {
        messages.filter { it.kind == "text" && !it.isLivePlaceholder }.map { it.id }
    }

    LaunchedEffect(savedTextMessageIds) {
        val currentIds = savedTextMessageIds.toHashSet()
        if (seenTextIds.isNotEmpty()) {
            val newlyArrivedBotCount = messages.count {
                it.kind == "text" && !it.isLivePlaceholder && !it.isUser && !seenTextIds.contains(it.id)
            }
            if (newlyArrivedBotCount > 0 && !isPinnedToBottom) {
                unreadBelowCount += newlyArrivedBotCount
            }
        }
        seenTextIds = currentIds
    }

    LaunchedEffect(threadId) {
        if (threadId.isEmpty()) return@LaunchedEffect
        isPinnedToBottom = true
        unreadBelowCount = 0
        suppressUnpinUntilMs = System.currentTimeMillis() + 600L
        store.ensureThreadLoaded(threadId)
        store.markRead(target)
    }

    // 头部插入历史消息后，瞬间像素级锁回原阅读锚点，彻底消除「加载更早消息」瞬移
    LaunchedEffect(feed.entries.size, pendingPrependAnchor) {
        val anchor = pendingPrependAnchor ?: return@LaunchedEffect
        val (anchorKey, savedOffset) = anchor
        val entryIdx = feed.entries.indexOfFirst { it.id == anchorKey }
        if (entryIdx >= 0) {
            var headerSlots = 1 // header-spacer
            if (!store.bannerError.isNullOrEmpty()) headerSlots += 1
            if (store.hasMoreByThread[threadId] == true) headerSlots += 1
            listState.scrollToItem(index = headerSlots + entryIdx, scrollOffset = savedOffset)
            pendingPrependAnchor = null
        }
    }

    // 仅监听当前会话修订号，且仅在贴底且未手动拖拽时才精准贴底（绝不抢拉或跨群干扰）
    LaunchedEffect(feed.entries.size, shouldShowWorkingRow, failedSends.size, currentThreadRev) {
        if (pendingPrependAnchor != null) return@LaunchedEffect
        if (!isPinnedToBottom || listState.isScrollInProgress) return@LaunchedEffect
        val total = listState.layoutInfo.totalItemsCount
        if (total > 0) {
            listState.scrollToItem(index = total - 1, scrollOffset = Int.MAX_VALUE)
        }
    }

    fun jumpToBottom(animated: Boolean = true) {
        isPinnedToBottom = true
        unreadBelowCount = 0
        suppressUnpinUntilMs = System.currentTimeMillis() + 550L
        scope.launch {
            val total = listState.layoutInfo.totalItemsCount
            if (total > 0) {
                if (animated) listState.animateScrollToItem(total - 1)
                else listState.scrollToItem(total - 1)
            }
        }
    }

    fun sendCurrentDraft() {
        if (dictation.isRecording) dictation.stop()
        val textToSend = draftText
        val attToSend = pendingAttachments
        val replyId = replyToMessage?.id
        val mentions = if (group != null) {
            groupMembers.filter { textToSend.contains("@${it.name}") }.map { it.id }
        } else null
        draftText = ""
        pendingAttachments = emptyList()
        replyToMessage = null
        haptic.performHapticFeedback(HapticFeedbackType.TextHandleMove)
        jumpToBottom(animated = true)
        scope.launch {
            store.sendMessage(target, textToSend, attToSend, replyId, mentions)
        }
    }

    val maxBubbleWidth = (screenWidthDp * 0.85f - if (group != null) 28.dp else 0.dp).coerceAtLeast(236.dp)

    Box(
        modifier = Modifier
            .fillMaxSize()
            .background(c.appBackground),
    ) {
        // 主消息流
        LazyColumn(
            state = listState,
            modifier = Modifier
                .fillMaxSize()
                .imePadding(),
            contentPadding = PaddingValues(start = 14.dp, end = 14.dp, top = 0.dp, bottom = 0.dp),
            verticalArrangement = Arrangement.spacedBy(10.dp),
        ) {
            item(key = "header-spacer") {
                Spacer(
                    modifier = Modifier
                        .statusBarsPadding()
                        .height(62.dp),
                )
            }

            store.bannerError?.takeIf { it.isNotEmpty() }?.let { err ->
                item(key = "chat-error-banner") {
                    Row(
                        modifier = Modifier
                            .fillMaxWidth()
                            .clip(RoundedCornerShape(12.dp))
                            .background(c.danger.copy(alpha = 0.11f))
                            .padding(horizontal = 12.dp, vertical = 9.dp),
                        verticalAlignment = Alignment.CenterVertically,
                        horizontalArrangement = Arrangement.spacedBy(8.dp),
                    ) {
                        Icon(
                            imageVector = Icons.Rounded.Warning,
                            contentDescription = null,
                            tint = c.danger,
                            modifier = Modifier.size(16.dp),
                        )
                        Text(
                            text = err,
                            fontSize = 12.5.sp,
                            color = c.danger,
                            maxLines = 2,
                            overflow = TextOverflow.Ellipsis,
                            modifier = Modifier.weight(1f),
                        )
                        Box(
                            modifier = Modifier
                                .grokLiquidInteractive(freeDrag = false) { store.bannerError = null }
                                .clip(CircleShape)
                                .padding(3.dp),
                            contentAlignment = Alignment.Center,
                        ) {
                            Icon(
                                imageVector = Icons.Rounded.Close,
                                contentDescription = "关闭报错",
                                tint = c.danger.copy(alpha = 0.7f),
                                modifier = Modifier.size(16.dp),
                            )
                        }
                    }
                }
            }

            if (store.hasMoreByThread[threadId] == true) {
                item(key = "load-more", contentType = "load_more") {
                    Box(
                        modifier = Modifier
                            .fillMaxWidth()
                            .padding(vertical = 6.dp),
                        contentAlignment = Alignment.Center,
                    ) {
                        if (store.loadingOlderThreads.contains(threadId)) {
                            CircularProgressIndicator(strokeWidth = 2.dp, modifier = Modifier.size(18.dp))
                        } else {
                            Text(
                                text = "加载更早消息",
                                fontSize = 13.sp,
                                fontWeight = FontWeight.Medium,
                                color = c.tertiaryInk,
                                modifier = Modifier
                                    .grokLiquidInteractive(freeDrag = false) {
                                        val firstEntryVisible = listState.layoutInfo.visibleItemsInfo.firstOrNull { info ->
                                            val k = info.key as? String
                                            k != null && k != "header-spacer" && k != "chat-error-banner" && k != "load-more" && k != "empty-chat"
                                        }
                                        val anchorKey = (firstEntryVisible?.key as? String) ?: feed.entries.firstOrNull()?.id
                                        val anchorOffset = if (firstEntryVisible != null) (-firstEntryVisible.offset).coerceAtLeast(0) else 0
                                        scope.launch {
                                            val added = store.loadOlderMessages(threadId)
                                            if (added > 0 && anchorKey != null) {
                                                pendingPrependAnchor = anchorKey to anchorOffset
                                            }
                                        }
                                    }
                                    .clip(CircleShape)
                                    .padding(horizontal = 12.dp, vertical = 4.dp),
                            )
                        }
                    }
                }
            }

            if (feed.entries.isEmpty() && !shouldShowWorkingRow) {
                item(key = "empty-chat", contentType = "empty") {
                    EmptyChatPlaceholder(group = group, bot = bot, groupMembers = groupMembers, store = store)
                }
            }

            items(
                items = feed.entries,
                key = { it.id },
                contentType = { entry ->
                    when (entry) {
                        is ChatRenderEntry.ActivityRun -> "activity_run"
                        is ChatRenderEntry.Message -> "msg_${entry.message.kind}_${entry.message.isUser}"
                    }
                },
            ) { entry ->
                when (entry) {
                    is ChatRenderEntry.ActivityRun -> {
                        CollapsedActivityRunCard(
                            steps = entry.steps,
                            thinkingNotes = entry.thinking,
                            leadingPadding = if (group != null) 28.dp else 2.dp,
                        )
                    }

                    is ChatRenderEntry.Message -> {
                        Column(modifier = Modifier.fillMaxWidth()) {
                            if (entry.showTimeDivider && !entry.timeDividerText.isNullOrEmpty()) {
                                Text(
                                    text = entry.timeDividerText,
                                    fontSize = 12.sp,
                                    color = c.tertiaryInk,
                                    textAlign = TextAlign.Center,
                                    modifier = Modifier
                                        .fillMaxWidth()
                                        .padding(top = 8.dp, bottom = 6.dp),
                                )
                            }

                            ChatMessageRow(
                                store = store,
                                threadId = threadId,
                                item = entry,
                                isGroup = group != null,
                                fallbackBotName = bot?.name ?: "Bot",
                                showRaw = rawMessageIds.contains(entry.message.id),
                                isSpeaking = store.speakingMessageId == entry.message.id,
                                maxBubbleWidth = maxBubbleWidth,
                                onReply = { replyToMessage = it },
                                onPreviewImage = { previewImagePath = it },
                                onPreviewBitmap = { previewInlineBitmap = it },
                                onToggleRaw = { id ->
                                    rawMessageIds = if (rawMessageIds.contains(id)) rawMessageIds - id else rawMessageIds + id
                                },
                            )
                        }
                    }
                }
            }

            if (shouldShowWorkingRow) {
                item(key = "live-working-box") {
                    LiveWorkingActivityBox(
                        store = store,
                        group = group,
                        bot = bot,
                        groupMembers = groupMembers,
                        workers = concurrentWorkers,
                        liveSteps = feed.tailSteps,
                        liveThinking = feed.tailThinking,
                        hasLiveStreamingText = hasLiveStreamingText,
                        leadingPadding = if (group != null) 28.dp else 2.dp,
                    )
                }
            }

            if (failedSends.isNotEmpty()) {
                items(failedSends, key = { "failed-${it.sendId}" }) { failed ->
                    FailedSendBubbleRow(
                        item = failed,
                        maxBubbleWidth = maxBubbleWidth,
                        onRetry = {
                            haptic.performHapticFeedback(HapticFeedbackType.TextHandleMove)
                            scope.launch { store.retryFailedSend(threadId, failed.sendId) }
                        },
                        onEdit = {
                            haptic.performHapticFeedback(HapticFeedbackType.TextHandleMove)
                            if (failed.text.isNotEmpty()) {
                                draftText = if (draftText.isEmpty()) failed.text else "${failed.text}\n$draftText"
                            }
                            if (failed.attachments.isNotEmpty()) {
                                pendingAttachments = pendingAttachments + failed.attachments
                            }
                            store.dismissFailedSend(threadId, failed.sendId)
                        },
                        onDelete = {
                            store.dismissFailedSend(threadId, failed.sendId)
                        },
                    )
                }
            }

            item(key = "bottom-anchor") {
                Spacer(
                    modifier = Modifier
                        .navigationBarsPadding()
                        .height(96.dp),
                )
            }
        }

        // 顶部悬浮液态毛玻璃栏（左返回 + 中标题胶囊 + 右云电脑按钮与更多按钮）
        TopFloatingChatHeader(
            store = store,
            group = group,
            bot = bot,
            groupMembers = groupMembers,
            otherUnreadCount = otherUnread,
            onBack = onBack,
            onCenterTap = {
                haptic.performHapticFeedback(HapticFeedbackType.TextHandleMove)
                if (group != null) onOpenRoomSettings(group.id)
                else if (bot != null) onOpenBotModel(bot.id)
            },
            onComputerTap = {
                haptic.performHapticFeedback(HapticFeedbackType.TextHandleMove)
                if (bot != null) {
                    onOpenBotComputer(bot.id, ComputerSheetTab.SCREEN)
                } else {
                    onOpenBotComputer(groupMembers.firstOrNull()?.id, ComputerSheetTab.FLEET)
                }
            },
            onTrailingTap = {
                haptic.performHapticFeedback(HapticFeedbackType.TextHandleMove)
                if (group != null) onOpenRoomSettings(group.id)
                else if (bot != null) onOpenBotModel(bot.id)
            },
            modifier = Modifier.align(Alignment.TopCenter),
        )

        // 底部容器：上层透明槽放右下角「一键回到底部」毛玻璃悬浮钮，下层为无分割线渐隐托底 + 补充排队条 + 一体化胶囊输入栏
        Column(
            modifier = Modifier
                .fillMaxWidth()
                .align(Alignment.BottomCenter)
                .navigationBarsPadding()
                .imePadding(),
            verticalArrangement = Arrangement.spacedBy(10.dp),
        ) {
            AnimatedVisibility(
                visible = !isPinnedToBottom,
                enter = fadeIn() + scaleIn(initialScale = 0.85f),
                exit = fadeOut(),
                modifier = Modifier
                    .align(Alignment.End)
                    .padding(end = 16.dp),
            ) {
                if (unreadBelowCount > 0) {
                    Row(
                        modifier = Modifier
                            .height(36.dp)
                            .grokLiquidInteractive(freeDrag = true, pressScale = 1.09f, maxStretch = 0.30f, maxShiftDp = 11f) {
                                jumpToBottom(animated = true)
                            }
                            .grokFloatingGlass(CircleShape, elevation = 8.dp, variant = GlisseGlassVariant.CLEAR)
                            .padding(horizontal = 13.dp),
                        verticalAlignment = Alignment.CenterVertically,
                        horizontalArrangement = Arrangement.spacedBy(4.dp),
                    ) {
                        Icon(
                            imageVector = Icons.Rounded.KeyboardArrowDown,
                            contentDescription = "回到底部",
                            tint = c.accent,
                            modifier = Modifier.size(18.dp),
                        )
                        Text(
                            text = "${if (unreadBelowCount > 99) "99+" else "$unreadBelowCount"} 条新消息",
                            fontSize = 12.5.sp,
                            fontWeight = FontWeight.SemiBold,
                            color = c.primaryInk,
                        )
                    }
                } else {
                    Box(
                        modifier = Modifier
                            .size(38.dp)
                            .grokLiquidInteractive(freeDrag = true, pressScale = 1.09f, maxStretch = 0.30f, maxShiftDp = 11f) {
                                jumpToBottom(animated = true)
                            }
                            .grokFloatingGlass(CircleShape, elevation = 8.dp, variant = GlisseGlassVariant.CLEAR),
                        contentAlignment = Alignment.Center,
                    ) {
                        Icon(
                            imageVector = Icons.Rounded.KeyboardArrowDown,
                            contentDescription = "回到底部",
                            tint = c.primaryInk,
                            modifier = Modifier.size(21.dp),
                        )
                    }
                }
            }

            Column(
                modifier = Modifier
                    .fillMaxWidth()
                    .background(
                        Brush.verticalGradient(
                            colors = listOf(
                                Color.Transparent,
                                c.appBackground.copy(alpha = 0.88f),
                                c.appBackground,
                            )
                        )
                    )
                    .padding(top = 8.dp, bottom = 10.dp),
                verticalArrangement = Arrangement.spacedBy(8.dp),
            ) {
                if (pendingQueued.isNotEmpty()) {
                    PendingQueuedStrip(
                        items = pendingQueued,
                        isWorking = isWorking,
                        onSteer = { qid ->
                            haptic.performHapticFeedback(HapticFeedbackType.TextHandleMove)
                            scope.launch { store.steerPendingQueued(target, qid, quiet = false) }
                        },
                        onInterruptAndSend = {
                            haptic.performHapticFeedback(HapticFeedbackType.LongPress)
                            scope.launch { store.interruptAndSendPendingQueued(target) }
                        },
                        onCancel = { qid ->
                            scope.launch {
                                val restored = store.cancelPendingQueued(target, qid)
                                if (!restored.isNullOrEmpty()) {
                                    val clean = AttachmentMarkup.split(restored).displayText
                                    if (clean.isNotEmpty()) {
                                        draftText = if (draftText.isEmpty()) clean else "$clean\n$draftText"
                                    }
                                }
                            }
                        },
                    )
                }

                if (mentionSuggestions.isNotEmpty()) {
                Row(
                    modifier = Modifier
                        .fillMaxWidth()
                        .horizontalScroll(rememberScrollState())
                        .padding(horizontal = 16.dp),
                    horizontalArrangement = Arrangement.spacedBy(8.dp),
                ) {
                    for (member in mentionSuggestions) {
                        Row(
                            modifier = Modifier
                                .grokLiquidInteractive(freeDrag = false) {
                                    draftText = AttachmentMarkup.replaceActiveMention(draftText, member.name)
                                }
                                .grokFloatingGlass(CircleShape, elevation = 4.dp)
                                .padding(horizontal = 11.dp, vertical = 6.dp),
                            verticalAlignment = Alignment.CenterVertically,
                            horizontalArrangement = Arrangement.spacedBy(6.dp),
                        ) {
                            BotMascotAvatar(bot = member, store = store, size = 18.dp)
                            Text(
                                text = member.name,
                                fontSize = 13.5.sp,
                                fontWeight = FontWeight.Medium,
                                color = c.primaryInk,
                            )
                        }
                    }
                }
            }

            if (dictation.isRecording) {
                Row(
                    modifier = Modifier
                        .fillMaxWidth()
                        .padding(horizontal = 20.dp),
                    verticalAlignment = Alignment.CenterVertically,
                    horizontalArrangement = Arrangement.spacedBy(7.dp),
                ) {
                    Box(
                        modifier = Modifier
                            .size(8.dp)
                            .clip(CircleShape)
                            .background(c.danger),
                    )
                    Text(
                        text = "正在聆听语音，说完轻点右侧停止…",
                        fontSize = 12.5.sp,
                        fontWeight = FontWeight.Medium,
                        color = c.secondaryInk,
                    )
                }
            } else if (!dictation.errorMessage.isNullOrEmpty()) {
                Row(
                    modifier = Modifier
                        .fillMaxWidth()
                        .padding(horizontal = 20.dp),
                    verticalAlignment = Alignment.CenterVertically,
                    horizontalArrangement = Arrangement.spacedBy(8.dp),
                ) {
                    Icon(
                        imageVector = Icons.Rounded.MicOff,
                        contentDescription = null,
                        tint = c.warning,
                        modifier = Modifier.size(15.dp),
                    )
                    Text(
                        text = dictation.errorMessage!!,
                        fontSize = 12.5.sp,
                        color = c.secondaryInk,
                        modifier = Modifier.weight(1f),
                    )
                    Icon(
                        imageVector = Icons.Rounded.Close,
                        contentDescription = "关闭",
                        tint = c.tertiaryInk,
                        modifier = Modifier
                            .size(20.dp)
                            .grokLiquidInteractive(freeDrag = false, pressScale = 1.10f, maxStretch = 0.24f) {
                                dictation.errorMessage = null
                            }
                            .padding(2.dp),
                    )
                }
            }

            replyToMessage?.let { quoted ->
                Row(
                    modifier = Modifier
                        .fillMaxWidth()
                        .padding(horizontal = 18.dp),
                    verticalAlignment = Alignment.CenterVertically,
                    horizontalArrangement = Arrangement.spacedBy(8.dp),
                ) {
                    Icon(
                        imageVector = Icons.AutoMirrored.Rounded.Reply,
                        contentDescription = null,
                        tint = c.accent,
                        modifier = Modifier.size(15.dp),
                    )
                    val sender = if (quoted.isUser) "自己" else (quoted.from?.name ?: bot?.name ?: "")
                    val snippet = AttachmentMarkup.split(quoted.text.orEmpty()).displayText
                    Text(
                        text = "回复 $sender：$snippet",
                        fontSize = 12.5.sp,
                        color = c.secondaryInk,
                        maxLines = 1,
                        overflow = TextOverflow.Ellipsis,
                        modifier = Modifier.weight(1f),
                    )
                    Icon(
                        imageVector = Icons.Rounded.Close,
                        contentDescription = "取消回复",
                        tint = c.tertiaryInk,
                        modifier = Modifier
                            .size(20.dp)
                            .grokLiquidInteractive(freeDrag = false, pressScale = 1.10f, maxStretch = 0.24f) {
                                replyToMessage = null
                            }
                            .padding(2.dp),
                    )
                }
            }

            if (pendingAttachments.isNotEmpty()) {
                Row(
                    modifier = Modifier
                        .fillMaxWidth()
                        .horizontalScroll(rememberScrollState())
                        .padding(horizontal = 16.dp),
                    horizontalArrangement = Arrangement.spacedBy(8.dp),
                ) {
                    for (att in pendingAttachments) {
                        Row(
                            modifier = Modifier
                                .clip(CircleShape)
                                .background(c.raisedSurface)
                                .padding(horizontal = 10.dp, vertical = 5.dp),
                            verticalAlignment = Alignment.CenterVertically,
                            horizontalArrangement = Arrangement.spacedBy(5.dp),
                        ) {
                            Icon(
                                imageVector = if (att.kind == "image") Icons.Rounded.Image else Icons.Rounded.Description,
                                contentDescription = null,
                                tint = c.secondaryInk,
                                modifier = Modifier.size(14.dp),
                            )
                            Text(
                                text = att.name,
                                fontSize = 12.sp,
                                color = c.primaryInk,
                                maxLines = 1,
                            )
                            Icon(
                                imageVector = Icons.Rounded.Close,
                                contentDescription = "移除附件",
                                tint = c.tertiaryInk,
                                modifier = Modifier
                                    .size(16.dp)
                                    .grokLiquidInteractive(freeDrag = false, pressScale = 1.10f, maxStretch = 0.24f) {
                                        pendingAttachments = pendingAttachments.filterNot { it.id == att.id }
                                    },
                            )
                        }
                    }
                }
            }

            // 一体化大圆角悬浮胶囊输入栏
            val canSend = draftText.trim().isNotEmpty() || pendingAttachments.isNotEmpty()
            val placeholder = group?.let { "给 ${it.name} 发消息" }
                ?: bot?.let { "给 ${it.name} 发消息" }
                ?: "输入消息"

            Row(
                modifier = Modifier
                    .fillMaxWidth()
                    .padding(horizontal = 16.dp)
                    .heightIn(min = 50.dp)
                    .grokFloatingGlass(RoundedCornerShape(25.dp), elevation = 12.dp, variant = GlisseGlassVariant.REGULAR)
                    .padding(horizontal = 8.dp, vertical = 8.dp),
                verticalAlignment = Alignment.Bottom,
                horizontalArrangement = Arrangement.spacedBy(10.dp),
            ) {
                // 内嵌左侧：34×34 圆形浅灰 `+` 选图（液态玻璃随指拉成椭圆）
                Box(
                    modifier = Modifier
                        .size(34.dp)
                        .grokLiquidInteractive(enabled = !uploadingImage, freeDrag = true, pressScale = 1.10f, maxStretch = 0.32f, maxShiftDp = 11f) {
                            photoPickerLauncher.launch(
                                PickVisualMediaRequest(ActivityResultContracts.PickVisualMedia.ImageOnly)
                            )
                        }
                        .clip(CircleShape)
                        .background(c.raisedSurface),
                    contentAlignment = Alignment.Center,
                ) {
                    if (uploadingImage) {
                        CircularProgressIndicator(strokeWidth = 2.dp, color = c.secondaryInk, modifier = Modifier.size(16.dp))
                    } else {
                        Icon(
                            imageVector = Icons.Rounded.Add,
                            contentDescription = "添加图片",
                            tint = c.secondaryInk,
                            modifier = Modifier.size(20.dp),
                        )
                    }
                }

                // 中间：通透无框多行输入框
                Box(
                    modifier = Modifier
                        .weight(1f)
                        .padding(vertical = 6.dp),
                    contentAlignment = Alignment.CenterStart,
                ) {
                    if (draftText.isEmpty()) {
                        Text(
                            text = placeholder,
                            fontSize = 16.sp,
                            color = c.tertiaryInk,
                            maxLines = 1,
                            overflow = TextOverflow.Ellipsis,
                        )
                    }
                    BasicTextField(
                        value = draftText,
                        onValueChange = { draftText = it },
                        maxLines = 5,
                        textStyle = TextStyle(
                            color = c.primaryInk,
                            fontSize = 16.sp,
                            lineHeight = 22.sp,
                        ),
                        cursorBrush = SolidColor(c.accent),
                        modifier = Modifier.fillMaxWidth(),
                    )
                }

                // 内嵌右侧：34×34 智能三态液态圆钮（录音停止 / 发送 / 停止生成 / 语音麦克风）
                when {
                    dictation.isRecording -> {
                        Box(
                            modifier = Modifier
                                .size(34.dp)
                                .grokLiquidInteractive(freeDrag = true, pressScale = 1.10f, maxStretch = 0.32f, maxShiftDp = 11f) {
                                    dictation.stop()
                                }
                                .clip(CircleShape)
                                .background(c.danger),
                            contentAlignment = Alignment.Center,
                        ) {
                            Box(
                                modifier = Modifier
                                    .size(11.dp)
                                    .clip(RoundedCornerShape(3.dp))
                                    .background(Color.White),
                            )
                        }
                    }

                    canSend -> {
                        Box(
                            modifier = Modifier
                                .size(34.dp)
                                .grokLiquidInteractive(enabled = !uploadingImage, freeDrag = true, pressScale = 1.10f, maxStretch = 0.32f, maxShiftDp = 11f) {
                                    sendCurrentDraft()
                                }
                                .clip(CircleShape)
                                .background(if (c.isDark) Color.White else Color(0xFF111318)),
                            contentAlignment = Alignment.Center,
                        ) {
                            Icon(
                                imageVector = Icons.Rounded.ArrowUpward,
                                contentDescription = "发送",
                                tint = if (c.isDark) Color(0xFF111318) else Color.White,
                                modifier = Modifier.size(18.dp),
                            )
                        }
                    }

                    isWorking -> {
                        Box(
                            modifier = Modifier
                                .size(34.dp)
                                .grokLiquidInteractive(freeDrag = true, pressScale = 1.10f, maxStretch = 0.32f, maxShiftDp = 11f) {
                                    scope.launch { store.stopWorking(target) }
                                }
                                .clip(CircleShape)
                                .background(c.danger.copy(alpha = 0.14f)),
                            contentAlignment = Alignment.Center,
                        ) {
                            Box(
                                modifier = Modifier
                                    .size(11.dp)
                                    .clip(RoundedCornerShape(3.dp))
                                    .background(c.danger),
                            )
                        }
                    }

                    else -> {
                        Box(
                            modifier = Modifier
                                .size(34.dp)
                                .grokLiquidInteractive(freeDrag = true, pressScale = 1.10f, maxStretch = 0.32f, maxShiftDp = 11f) {
                                    val granted = ContextCompat.checkSelfPermission(
                                        context,
                                        Manifest.permission.RECORD_AUDIO,
                                    ) == PackageManager.PERMISSION_GRANTED
                                    if (granted) {
                                        dictation.start(draftText) { spoken -> draftText = spoken }
                                    } else {
                                        audioPermLauncher.launch(Manifest.permission.RECORD_AUDIO)
                                    }
                                }
                                .clip(CircleShape)
                                .background(c.raisedSurface),
                            contentAlignment = Alignment.Center,
                        ) {
                            Icon(
                                imageVector = Icons.Rounded.Mic,
                                contentDescription = "语音输入",
                                tint = c.secondaryInk,
                                modifier = Modifier.size(18.dp),
                            )
                        }
                    }
                }
            }
            }
        }

        // 全屏图片查看器
        previewImagePath?.let { path ->
            FullscreenImageOverlay(
                store = store,
                path = path,
                onDismiss = { previewImagePath = null },
            )
        }
        previewInlineBitmap?.let { bmp ->
            FullscreenBitmapDialog(
                bitmap = bmp,
                title = "屏幕快照",
                onDismiss = { previewInlineBitmap = null },
            )
        }
    }
}

@Composable
private fun TopFloatingChatHeader(
    store: AppStore,
    group: WireGroup?,
    bot: WireBot?,
    groupMembers: List<WireBot>,
    otherUnreadCount: Int,
    onBack: () -> Unit,
    onCenterTap: () -> Unit,
    onComputerTap: () -> Unit,
    onTrailingTap: () -> Unit,
    modifier: Modifier = Modifier,
) {
    val c = LocalGrokColors.current

    Box(
        modifier = modifier
            .fillMaxWidth()
            .background(
                Brush.verticalGradient(
                    colors = listOf(
                        c.appBackground.copy(alpha = 0.94f),
                        c.appBackground.copy(alpha = 0.62f),
                        Color.Transparent,
                    )
                )
            )
            .statusBarsPadding()
            .padding(horizontal = 16.dp, vertical = 8.dp),
    ) {
        // 左侧返回胶囊（带其他会话未读黑圆数字角标 + 液态拉伸）
        Box(modifier = Modifier.align(Alignment.CenterStart)) {
            if (otherUnreadCount > 0) {
                Row(
                    modifier = Modifier
                        .height(44.dp)
                        .grokLiquidInteractive(freeDrag = true, pressScale = 1.08f, maxStretch = 0.30f, maxShiftDp = 11f, onClick = onBack)
                        .grokFloatingGlass(CircleShape, variant = GlisseGlassVariant.CLEAR)
                        .padding(start = 13.dp, end = 10.dp),
                    verticalAlignment = Alignment.CenterVertically,
                    horizontalArrangement = Arrangement.spacedBy(4.dp),
                ) {
                    Icon(
                        imageVector = Icons.AutoMirrored.Rounded.ArrowBackIos,
                        contentDescription = "返回",
                        tint = c.primaryInk,
                        modifier = Modifier.size(17.dp),
                    )
                    Box(
                        modifier = Modifier
                            .height(22.dp)
                            .widthIn(min = 22.dp)
                            .clip(CircleShape)
                            .background(if (c.isDark) Color.White else Color(0xFF111318))
                            .padding(horizontal = if (otherUnreadCount >= 10) 6.dp else 0.dp),
                        contentAlignment = Alignment.Center,
                    ) {
                        Text(
                            text = if (otherUnreadCount > 99) "99+" else "$otherUnreadCount",
                            fontSize = 12.sp,
                            fontWeight = FontWeight.Bold,
                            color = if (c.isDark) Color(0xFF111318) else Color.White,
                        )
                    }
                }
            } else {
                Box(
                    modifier = Modifier
                        .size(44.dp)
                        .grokLiquidInteractive(freeDrag = true, pressScale = 1.09f, maxStretch = 0.30f, maxShiftDp = 11f, onClick = onBack)
                        .grokFloatingGlass(CircleShape, variant = GlisseGlassVariant.CLEAR),
                    contentAlignment = Alignment.Center,
                ) {
                    Icon(
                        imageVector = Icons.AutoMirrored.Rounded.ArrowBackIos,
                        contentDescription = "返回",
                        tint = c.primaryInk,
                        modifier = Modifier
                            .size(18.dp)
                            .padding(start = 4.dp),
                    )
                }
            }
        }

        // 中间悬浮标题胶囊（为右侧双毛玻璃圆钮留足空间 + 液态拉伸）
        Row(
            modifier = Modifier
                .align(Alignment.Center)
                .padding(
                    start = if (otherUnreadCount > 0) 90.dp else 56.dp,
                    end = 104.dp,
                )
                .height(44.dp)
                .grokLiquidInteractive(freeDrag = true, pressScale = 1.06f, maxStretch = 0.24f, maxShiftDp = 9f, onClick = onCenterTap)
                .grokFloatingGlass(CircleShape)
                .padding(horizontal = 14.dp),
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.spacedBy(7.dp),
        ) {
            if (group != null) {
                val activeSet = remember(group) { group.activeThreadSpeakerIds.toSet() }
                if (!group.avatarUrl.isNullOrEmpty()) {
                    RoomAvatar(group, groupMembers, store, size = 26.dp, working = group.isCurrentlyWorking)
                } else {
                    Row(horizontalArrangement = Arrangement.spacedBy((-6).dp)) {
                        for (m in groupMembers.take(3)) {
                            BotMascotAvatar(
                                bot = m,
                                store = store,
                                size = 24.dp,
                                working = activeSet.contains(m.id),
                            )
                        }
                    }
                    if (groupMembers.size > 3) {
                        Text(
                            text = "+${groupMembers.size - 3}",
                            fontSize = 14.sp,
                            fontWeight = FontWeight.SemiBold,
                            color = c.tertiaryInk,
                        )
                    }
                }
                Text(
                    text = group.name,
                    fontSize = 15.5.sp,
                    fontWeight = FontWeight.SemiBold,
                    color = c.primaryInk,
                    maxLines = 1,
                    overflow = TextOverflow.Ellipsis,
                )
            } else if (bot != null) {
                BotMascotAvatar(bot = bot, store = store, size = 25.dp, working = bot.isWorking)
                Column(verticalArrangement = Arrangement.spacedBy(0.dp)) {
                    Text(
                        text = bot.name,
                        fontSize = 14.5.sp,
                        fontWeight = FontWeight.SemiBold,
                        color = c.primaryInk,
                        maxLines = 1,
                        overflow = TextOverflow.Ellipsis,
                    )
                    Row(
                        verticalAlignment = Alignment.CenterVertically,
                        horizontalArrangement = Arrangement.spacedBy(2.dp),
                    ) {
                        Text(
                            text = store.displayModelBadge(bot),
                            fontSize = 10.5.sp,
                            fontWeight = FontWeight.Medium,
                            color = c.secondaryInk,
                            maxLines = 1,
                            overflow = TextOverflow.Ellipsis,
                        )
                        Icon(
                            imageVector = Icons.Rounded.KeyboardArrowDown,
                            contentDescription = null,
                            tint = c.tertiaryInk,
                            modifier = Modifier.size(12.dp),
                        )
                    }
                }
            }
        }

        // 右上：Bot 屏幕与云电脑管理按钮 + `···` 按钮（液态玻璃随指拉成椭圆）
        Row(
            modifier = Modifier.align(Alignment.CenterEnd),
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.spacedBy(8.dp),
        ) {
            Box(
                modifier = Modifier
                    .size(44.dp)
                    .grokLiquidInteractive(freeDrag = true, pressScale = 1.09f, maxStretch = 0.30f, maxShiftDp = 11f, onClick = onComputerTap)
                    .grokFloatingGlass(CircleShape, variant = GlisseGlassVariant.CLEAR),
                contentAlignment = Alignment.Center,
            ) {
                Icon(
                    imageVector = Icons.Rounded.DesktopWindows,
                    contentDescription = if (group != null) "云电脑与工作位置" else "屏幕与云电脑",
                    tint = c.primaryInk,
                    modifier = Modifier.size(19.dp),
                )
            }
            Box(
                modifier = Modifier
                    .size(44.dp)
                    .grokLiquidInteractive(freeDrag = true, pressScale = 1.09f, maxStretch = 0.30f, maxShiftDp = 11f, onClick = onTrailingTap)
                    .grokFloatingGlass(CircleShape, variant = GlisseGlassVariant.CLEAR),
                contentAlignment = Alignment.Center,
            ) {
                Icon(
                    imageVector = Icons.Rounded.MoreHoriz,
                    contentDescription = if (group != null) "群聊设置" else "切换模型与速度",
                    tint = c.primaryInk,
                    modifier = Modifier.size(21.dp),
                )
            }
        }
    }
}

@OptIn(ExperimentalFoundationApi::class)
@Composable
private fun ChatMessageRow(
    store: AppStore,
    threadId: String,
    item: ChatRenderEntry.Message,
    isGroup: Boolean,
    fallbackBotName: String,
    showRaw: Boolean,
    isSpeaking: Boolean,
    maxBubbleWidth: Dp,
    onReply: (WireMessage) -> Unit,
    onPreviewImage: (String) -> Unit,
    onPreviewBitmap: (Bitmap) -> Unit,
    onToggleRaw: (String) -> Unit,
) {
    val c = LocalGrokColors.current
    val clipboard = LocalClipboardManager.current
    val haptic = LocalHapticFeedback.current
    val scope = rememberCoroutineScope()
    val message = item.message

    if (message.kind == "options" && message.card != null) {
        ApprovalCard(
            store = store,
            threadId = threadId,
            card = message.card,
            modifier = Modifier.widthIn(max = maxBubbleWidth),
        )
        return
    }
    if (message.kind == "screen" && (message.hasImage == true || !message.png.isNullOrEmpty())) {
        val rawPng = message.png
        var inlineBmp by remember(message.id, rawPng) {
            mutableStateOf(if (!rawPng.isNullOrEmpty()) store.cachedBase64Bitmap(message.id) else null)
        }
        LaunchedEffect(message.id, rawPng) {
            if (inlineBmp == null && !rawPng.isNullOrEmpty()) {
                inlineBmp = store.loadOrDecodeBase64Bitmap(message.id, rawPng)
            }
        }
        val remotePath = remember(threadId, message.id) {
            store.screenMessageImagePath(threadId, message.id)
        }
        val leadingPad = if (isGroup) 28.dp else 0.dp
        val cardWidth = minOf(maxBubbleWidth, 260.dp)

        Column(
            modifier = Modifier
                .fillMaxWidth()
                .padding(start = leadingPad),
            horizontalAlignment = Alignment.Start,
            verticalArrangement = Arrangement.spacedBy(4.dp),
        ) {
            Box(
                modifier = Modifier
                    .width(cardWidth)
                    .height(162.dp)
                    .grokLiquidInteractive(freeDrag = false, pressScale = 1.035f, maxStretch = 0.16f, maxShiftDp = 5f) {
                        val bmp = inlineBmp
                        if (bmp != null) {
                            onPreviewBitmap(bmp)
                        } else {
                            onPreviewImage(remotePath)
                        }
                    }
                    .clip(RoundedCornerShape(16.dp))
                    .background(c.cardSurface)
                    .border(0.75.dp, c.hairline, RoundedCornerShape(16.dp)),
            ) {
                val bmp = inlineBmp
                if (bmp != null) {
                    Image(
                        bitmap = bmp.asImageBitmap(),
                        contentDescription = "屏幕快照",
                        contentScale = ContentScale.Crop,
                        modifier = Modifier.fillMaxSize(),
                    )
                } else if (rawPng.isNullOrEmpty()) {
                    AuthenticatedImage(
                        store = store,
                        path = remotePath,
                        contentScale = ContentScale.Crop,
                        modifier = Modifier.fillMaxSize(),
                        placeholder = {
                            Box(
                                modifier = Modifier
                                    .fillMaxSize()
                                    .background(c.raisedSurface),
                                contentAlignment = Alignment.Center,
                            ) {
                                CircularProgressIndicator(strokeWidth = 2.dp, modifier = Modifier.size(22.dp))
                            }
                        },
                    )
                } else {
                    Box(
                        modifier = Modifier
                            .fillMaxSize()
                            .background(c.raisedSurface),
                        contentAlignment = Alignment.Center,
                    ) {
                        CircularProgressIndicator(strokeWidth = 2.dp, modifier = Modifier.size(22.dp))
                    }
                }

                Row(
                    modifier = Modifier
                        .align(Alignment.TopStart)
                        .padding(8.dp)
                        .clip(CircleShape)
                        .background(Color.Black.copy(alpha = 0.56f))
                        .padding(horizontal = 8.dp, vertical = 4.dp),
                    verticalAlignment = Alignment.CenterVertically,
                    horizontalArrangement = Arrangement.spacedBy(4.dp),
                ) {
                    Icon(
                        imageVector = Icons.Rounded.DesktopWindows,
                        contentDescription = null,
                        tint = Color.White,
                        modifier = Modifier.size(12.dp),
                    )
                    Text(
                        text = "屏幕快照",
                        fontSize = 11.sp,
                        fontWeight = FontWeight.SemiBold,
                        color = Color.White,
                    )
                }
            }
        }
        return
    }
    val activityTool = message.tool
    if (message.kind == "activity" && activityTool != null) {
        val handoff = item.handoff
        if (handoff != null) {
            HandoffActivityRow(store = store, tool = activityTool, handoff = handoff)
        }
        return
    }

    val displayText = item.displayText
    val quoted = item.quotedMessage
    val speakerBot = item.speakerBot
    val imagePaths = item.imagePaths
    val audioList = item.audioList
    val fileNames = item.fileNames
    val isShortUserPill = item.isShortUserPill

    var showMenu by remember { mutableStateOf(false) }

    Column(
        modifier = Modifier.fillMaxWidth(),
        horizontalAlignment = if (message.isUser) Alignment.End else Alignment.Start,
        verticalArrangement = Arrangement.spacedBy(4.dp),
    ) {
        if (item.showSpeakerName && !message.from?.name.isNullOrEmpty()) {
            Text(
                text = message.from!!.name,
                fontSize = 12.5.sp,
                color = c.tertiaryInk,
                modifier = Modifier.padding(start = 30.dp, top = 2.dp),
            )
        }

        Row(
            modifier = Modifier.fillMaxWidth(),
            horizontalArrangement = if (message.isUser) Arrangement.End else Arrangement.Start,
            verticalAlignment = Alignment.Bottom,
        ) {
            if (!message.isUser && isGroup) {
                if (item.showSpeakerAvatar) {
                    Box(modifier = Modifier.padding(bottom = 2.dp)) {
                        if (speakerBot != null) {
                            BotMascotAvatar(bot = speakerBot, store = store, size = 20.dp)
                        } else if (message.from != null) {
                            BotMascotAvatar(name = message.from.name, colorName = message.from.color, size = 20.dp)
                        } else {
                            Spacer(modifier = Modifier.width(20.dp))
                        }
                    }
                } else {
                    Spacer(modifier = Modifier.width(20.dp))
                }
                Spacer(modifier = Modifier.width(8.dp))
            }

            Box {
                val bubbleShape = RoundedCornerShape(if (isShortUserPill) 22.dp else 20.dp)
                Column(
                    modifier = Modifier
                        .widthIn(max = maxBubbleWidth)
                        .clip(bubbleShape)
                        .background(if (message.isUser) c.userBubble else c.cardSurface)
                        .combinedClickable(
                            onClick = {},
                            onLongClick = {
                                if (!message.isLivePlaceholder && !message.isOptimistic) {
                                    haptic.performHapticFeedback(HapticFeedbackType.LongPress)
                                    showMenu = true
                                }
                            },
                        )
                        .padding(
                            horizontal = if (isShortUserPill) 16.dp else 15.dp,
                            vertical = if (isShortUserPill) 10.dp else 11.dp,
                        ),
                    verticalArrangement = Arrangement.spacedBy(8.dp),
                ) {
                    if (quoted != null) {
                        QuoteBanner(quoted, insideUserBubble = message.isUser, fallbackBotName = fallbackBotName)
                    }

                    if (imagePaths.isNotEmpty()) {
                        val imgW = minOf(maxBubbleWidth - 30.dp, 220.dp)
                        Column(verticalArrangement = Arrangement.spacedBy(6.dp)) {
                            for (imgPath in imagePaths) {
                                AuthenticatedImage(
                                    store = store,
                                    path = imgPath,
                                    contentScale = ContentScale.Crop,
                                    modifier = Modifier
                                        .width(imgW)
                                        .height(165.dp)
                                        .grokLiquidInteractive(freeDrag = false, pressScale = 1.035f, maxStretch = 0.14f, maxShiftDp = 5f) {
                                            onPreviewImage(imgPath)
                                        }
                                        .clip(RoundedCornerShape(12.dp)),
                                    placeholder = {
                                        Box(
                                            modifier = Modifier
                                                .fillMaxSize()
                                                .background(c.raisedSurface),
                                            contentAlignment = Alignment.Center,
                                        ) {
                                            CircularProgressIndicator(strokeWidth = 2.dp, modifier = Modifier.size(22.dp))
                                        }
                                    },
                                )
                            }
                        }
                    }

                    if (audioList.isNotEmpty()) {
                        for (note in audioList) {
                            Row(
                                modifier = Modifier
                                    .grokLiquidInteractive(freeDrag = false) {
                                        scope.launch { store.playAttachmentAudio(note.path, message.id) }
                                    }
                                    .clip(CircleShape)
                                    .background(c.accent.copy(alpha = 0.14f))
                                    .padding(horizontal = 12.dp, vertical = 8.dp),
                                verticalAlignment = Alignment.CenterVertically,
                                horizontalArrangement = Arrangement.spacedBy(8.dp),
                            ) {
                                Icon(
                                    imageVector = if (isSpeaking) Icons.Rounded.StopCircle else Icons.Rounded.PlayCircle,
                                    contentDescription = null,
                                    tint = c.accent,
                                    modifier = Modifier.size(20.dp),
                                )
                                Text(
                                    text = if (isSpeaking) "正在播放语音…" else "播放语音条",
                                    fontSize = 14.sp,
                                    fontWeight = FontWeight.Medium,
                                    color = c.accent,
                                )
                                note.durationMs?.let { ms ->
                                    Text(
                                        text = "${(ms / 1000.0).toInt().coerceAtLeast(1)}s",
                                        fontSize = 12.sp,
                                        color = c.accent.copy(alpha = 0.72f),
                                    )
                                }
                            }
                        }
                    }

                    if (fileNames.isNotEmpty()) {
                        for (fname in fileNames) {
                            Row(
                                modifier = Modifier
                                    .clip(RoundedCornerShape(9.dp))
                                    .background(if (message.isUser) Color.White.copy(alpha = 0.15f) else c.raisedSurface)
                                    .padding(horizontal = 10.dp, vertical = 6.dp),
                                verticalAlignment = Alignment.CenterVertically,
                                horizontalArrangement = Arrangement.spacedBy(6.dp),
                            ) {
                                Icon(
                                    imageVector = Icons.Rounded.Description,
                                    contentDescription = null,
                                    tint = if (message.isUser) Color.White else c.secondaryInk,
                                    modifier = Modifier.size(14.dp),
                                )
                                Text(
                                    text = fname,
                                    fontSize = 13.sp,
                                    fontWeight = FontWeight.Medium,
                                    color = if (message.isUser) Color.White else c.primaryInk,
                                    maxLines = 1,
                                    overflow = TextOverflow.Ellipsis,
                                )
                            }
                        }
                    }

                    if (displayText.isNotEmpty()) {
                        if (showRaw) {
                            Text(
                                text = displayText,
                                fontSize = 13.5.sp,
                                fontFamily = FontFamily.Monospace,
                                color = if (message.isUser) Color.White else c.primaryInk,
                            )
                        } else {
                            MarkdownContent(text = displayText, isUser = message.isUser)
                        }
                    }
                }

                // 长按消息快捷菜单（回复 / 复制全文 / 朗读回复 / 查看原文 / 快捷表态）
                DropdownMenu(expanded = showMenu, onDismissRequest = { showMenu = false }) {
                    DropdownMenuItem(
                        text = { Text("回复") },
                        onClick = {
                            showMenu = false
                            onReply(message)
                        },
                    )
                    if (displayText.isNotEmpty()) {
                        DropdownMenuItem(
                            text = { Text("复制全文") },
                            onClick = {
                                showMenu = false
                                clipboard.setText(AnnotatedString(displayText))
                            },
                        )
                    }
                    if (!message.isUser && displayText.isNotEmpty()) {
                        DropdownMenuItem(
                            text = { Text(if (isSpeaking) "停止朗读" else "朗读回复") },
                            onClick = {
                                showMenu = false
                                scope.launch {
                                    store.toggleSpeak(message.id, displayText, speakerBot?.id, speakerBot?.voice)
                                }
                            },
                        )
                        DropdownMenuItem(
                            text = { Text(if (showRaw) "恢复排版" else "查看原文") },
                            onClick = {
                                showMenu = false
                                onToggleRaw(message.id)
                            },
                        )
                    }
                    DropdownMenuItem(
                        text = {
                            Row(horizontalArrangement = Arrangement.spacedBy(10.dp)) {
                                for (emoji in listOf("👍", "❤️", "😂", "🎉", "👀")) {
                                    Text(
                                        text = emoji,
                                        fontSize = 18.sp,
                                        modifier = Modifier.clickable {
                                            showMenu = false
                                            scope.launch { store.toggleReaction(threadId, message.id, emoji) }
                                        },
                                    )
                                }
                            }
                        },
                        onClick = {},
                    )
                }
            }
        }

        if (message.isUser && message.steered == true) {
            Text(
                text = "已中途插入",
                fontSize = 11.sp,
                color = c.tertiaryInk,
                modifier = Modifier.padding(end = 6.dp),
            )
        }

        // 表情回应胶囊
        val reactions = message.reactions
        if (!reactions.isNullOrEmpty()) {
            val grouped = remember(reactions) { reactions.groupBy { it.emoji } }
            Row(
                modifier = Modifier.padding(start = if (!message.isUser && isGroup) 28.dp else 4.dp),
                horizontalArrangement = Arrangement.spacedBy(6.dp),
            ) {
                for (emoji in grouped.keys.sorted()) {
                    val count = grouped[emoji]?.size ?: 1
                    Row(
                        modifier = Modifier
                            .grokLiquidInteractive(freeDrag = false, pressScale = 1.09f, maxStretch = 0.24f) {
                                scope.launch { store.toggleReaction(threadId, message.id, emoji) }
                            }
                            .clip(CircleShape)
                            .background(c.raisedSurface)
                            .padding(horizontal = 8.dp, vertical = 3.dp),
                        verticalAlignment = Alignment.CenterVertically,
                        horizontalArrangement = Arrangement.spacedBy(3.dp),
                    ) {
                        Text(text = emoji, fontSize = 13.sp)
                        if (count > 1) {
                            Text(text = "$count", fontSize = 11.5.sp, fontWeight = FontWeight.Medium, color = c.secondaryInk)
                        }
                    }
                }
            }
        }
    }
}

@Composable
private fun PendingQueuedStrip(
    items: List<PendingQueuedMessage>,
    isWorking: Boolean,
    onSteer: (String) -> Unit,
    onInterruptAndSend: () -> Unit,
    onCancel: (String) -> Unit,
) {
    val c = LocalGrokColors.current
    Column(
        modifier = Modifier
            .fillMaxWidth()
            .padding(horizontal = 16.dp),
        verticalArrangement = Arrangement.spacedBy(6.dp),
    ) {
        items.forEachIndexed { index, item ->
            val isHead = index == 0
            val preview = AttachmentMarkup.split(item.text).displayText.ifEmpty { "（附件消息）" }
            Column(
                modifier = Modifier
                    .fillMaxWidth()
                    .grokFloatingGlass(RoundedCornerShape(16.dp), elevation = 6.dp)
                    .padding(horizontal = 12.dp, vertical = 9.dp),
                verticalArrangement = Arrangement.spacedBy(5.dp),
            ) {
                Row(
                    verticalAlignment = Alignment.CenterVertically,
                    horizontalArrangement = Arrangement.spacedBy(8.dp),
                ) {
                    if (item.steering) {
                        CircularProgressIndicator(
                            strokeWidth = 1.8.dp,
                            color = c.accent,
                            modifier = Modifier.size(14.dp),
                        )
                    } else {
                        Icon(
                            imageVector = Icons.Rounded.Schedule,
                            contentDescription = null,
                            tint = c.accent,
                            modifier = Modifier.size(15.dp),
                        )
                    }

                    Column(
                        modifier = Modifier.weight(1f),
                        verticalArrangement = Arrangement.spacedBy(2.dp),
                    ) {
                        Text(
                            text = when {
                                item.steering -> "正在插入当前对话…"
                                isHead -> "已收到补充 · 待发送"
                                else -> "排队第 ${index + 1} 条"
                            },
                            fontSize = 11.sp,
                            fontWeight = FontWeight.SemiBold,
                            color = c.secondaryInk,
                        )
                        Text(
                            text = preview,
                            fontSize = 13.sp,
                            color = c.primaryInk,
                            maxLines = 2,
                            overflow = TextOverflow.Ellipsis,
                        )
                    }

                    if (isHead && !item.steering) {
                        Box(
                            modifier = Modifier
                                .grokLiquidInteractive(freeDrag = false) { onSteer(item.queueId) }
                                .clip(CircleShape)
                                .background(c.accent)
                                .padding(horizontal = 10.dp, vertical = 5.dp),
                        ) {
                            Text(
                                text = "插话",
                                fontSize = 12.sp,
                                fontWeight = FontWeight.SemiBold,
                                color = Color.White,
                            )
                        }
                        if (isWorking) {
                            Box(
                                modifier = Modifier
                                    .grokLiquidInteractive(freeDrag = false, onClick = onInterruptAndSend)
                                    .clip(CircleShape)
                                    .background(c.raisedSurface)
                                    .padding(horizontal = 9.dp, vertical = 5.dp),
                            ) {
                                Text(
                                    text = "打断发送",
                                    fontSize = 12.sp,
                                    fontWeight = FontWeight.Medium,
                                    color = c.primaryInk,
                                )
                            }
                        }
                    }

                    Icon(
                        imageVector = Icons.Rounded.Close,
                        contentDescription = "撤回并编辑",
                        tint = c.tertiaryInk,
                        modifier = Modifier
                            .size(20.dp)
                            .grokLiquidInteractive(freeDrag = false, pressScale = 1.10f, maxStretch = 0.24f) {
                                onCancel(item.queueId)
                            }
                            .padding(1.dp),
                    )
                }

                val hint = item.hint
                if (!hint.isNullOrEmpty()) {
                    Text(
                        text = hint,
                        fontSize = 11.sp,
                        color = c.tertiaryInk,
                        modifier = Modifier.padding(start = 22.dp),
                    )
                }
            }
        }
    }
}

@Composable
private fun QuoteBanner(
    quoted: WireMessage,
    insideUserBubble: Boolean,
    fallbackBotName: String,
) {
    val c = LocalGrokColors.current
    val sender = if (quoted.isUser) "你" else (quoted.from?.name ?: fallbackBotName)
    val snippet = AttachmentMarkup.split(quoted.text.orEmpty()).displayText.ifEmpty { "（附件消息）" }

    Row(
        modifier = Modifier
            .height(IntrinsicSize.Min)
            .clip(RoundedCornerShape(8.dp))
            .background(if (insideUserBubble) Color.White.copy(alpha = 0.12f) else c.raisedSurface.copy(alpha = 0.85f))
            .padding(horizontal = 8.dp, vertical = 5.dp),
        horizontalArrangement = Arrangement.spacedBy(6.dp),
    ) {
        Box(
            modifier = Modifier
                .width(2.5.dp)
                .fillMaxHeight()
                .clip(CircleShape)
                .background(if (insideUserBubble) Color.White.copy(alpha = 0.6f) else c.accent),
        )
        Column(verticalArrangement = Arrangement.spacedBy(2.dp)) {
            Text(
                text = sender,
                fontSize = 11.5.sp,
                fontWeight = FontWeight.SemiBold,
                color = if (insideUserBubble) Color.White.copy(alpha = 0.85f) else c.accent,
            )
            Text(
                text = snippet,
                fontSize = 12.sp,
                color = if (insideUserBubble) Color.White.copy(alpha = 0.75f) else c.secondaryInk,
                maxLines = 2,
                overflow = TextOverflow.Ellipsis,
            )
        }
    }
}

@Composable
private fun FailedSendBubbleRow(
    item: FailedSendItem,
    maxBubbleWidth: Dp,
    onRetry: () -> Unit,
    onEdit: () -> Unit,
    onDelete: () -> Unit,
) {
    val c = LocalGrokColors.current
    val displayText = item.text.trim().ifEmpty {
        if (item.attachments.isNotEmpty()) "[图片附件 ×${item.attachments.size}]" else "(空消息)"
    }

    Column(
        modifier = Modifier
            .fillMaxWidth()
            .padding(top = 4.dp),
        horizontalAlignment = Alignment.End,
        verticalArrangement = Arrangement.spacedBy(5.dp),
    ) {
        Row(
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.spacedBy(8.dp),
        ) {
            Icon(
                imageVector = Icons.Rounded.Error,
                contentDescription = "发送失败，点击重发",
                tint = c.danger,
                modifier = Modifier
                    .size(24.dp)
                    .grokLiquidInteractive(freeDrag = false, pressScale = 1.10f, maxStretch = 0.26f, onClick = onRetry)
                    .padding(1.dp),
            )
            Box(
                modifier = Modifier
                    .widthIn(max = maxBubbleWidth)
                    .clip(RoundedCornerShape(18.dp))
                    .background(c.userBubble.copy(alpha = 0.74f))
                    .border(1.dp, c.danger.copy(alpha = 0.5f), RoundedCornerShape(18.dp))
                    .padding(horizontal = 14.dp, vertical = 10.dp),
            ) {
                Text(
                    text = displayText,
                    fontSize = 15.5.sp,
                    lineHeight = 22.sp,
                    color = c.userBubbleText,
                )
            }
        }

        Row(
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.spacedBy(10.dp),
            modifier = Modifier.padding(end = 2.dp),
        ) {
            Text(
                text = "未发出：${item.errorMessage}",
                fontSize = 11.5.sp,
                color = c.danger,
                maxLines = 1,
                overflow = TextOverflow.Ellipsis,
                modifier = Modifier.widthIn(max = 180.dp),
            )
            Row(
                modifier = Modifier
                    .grokLiquidInteractive(freeDrag = false, onClick = onRetry)
                    .clip(CircleShape)
                    .background(c.accent.copy(alpha = 0.14f))
                    .padding(horizontal = 9.dp, vertical = 3.dp),
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(3.dp),
            ) {
                Icon(
                    imageVector = Icons.Rounded.Refresh,
                    contentDescription = null,
                    tint = c.accent,
                    modifier = Modifier.size(12.dp),
                )
                Text(
                    text = "重发",
                    fontSize = 12.sp,
                    fontWeight = FontWeight.SemiBold,
                    color = c.accent,
                )
            }
            Text(
                text = "编辑",
                fontSize = 12.sp,
                color = c.secondaryInk,
                modifier = Modifier
                    .grokLiquidInteractive(freeDrag = false, onClick = onEdit)
                    .padding(horizontal = 4.dp, vertical = 2.dp),
            )
            Text(
                text = "删除",
                fontSize = 12.sp,
                color = c.tertiaryInk,
                modifier = Modifier
                    .grokLiquidInteractive(freeDrag = false, onClick = onDelete)
                    .padding(horizontal = 4.dp, vertical = 2.dp),
            )
        }
    }
}

@Composable
private fun EmptyChatPlaceholder(
    group: WireGroup?,
    bot: WireBot?,
    groupMembers: List<WireBot>,
    store: AppStore,
) {
    val c = LocalGrokColors.current
    Column(
        modifier = Modifier
            .fillMaxWidth()
            .padding(vertical = 56.dp, horizontal = 28.dp),
        horizontalAlignment = Alignment.CenterHorizontally,
        verticalArrangement = Arrangement.spacedBy(12.dp),
    ) {
        if (group != null) {
            RoomAvatar(group, groupMembers, store, size = 72.dp)
            Text(text = group.name, fontSize = 18.sp, fontWeight = FontWeight.SemiBold, color = c.primaryInk)
            val hint = when (group.defaultResponder.kind) {
                "everyone" -> "所有成员都会并行看到每条消息，并自主决定是否回复；@ 某人可明确点名回复。"
                "mentions" -> "仅回复被 @ 提及的成员；可一次 @ 多位成员并发工作。"
                "member" -> {
                    val lead = groupMembers.firstOrNull { it.id == group.defaultResponder.botId }?.name ?: "默认成员"
                    "默认由 $lead 回复，@ 其他人可切换或并发协作。"
                }
                else -> "发送消息即可开始协作。"
            }
            Text(text = hint, fontSize = 14.sp, color = c.secondaryInk, textAlign = TextAlign.Center)
        } else if (bot != null) {
            BotMascotAvatar(bot = bot, store = store, size = 70.dp)
            Text(text = bot.name, fontSize = 18.sp, fontWeight = FontWeight.SemiBold, color = c.primaryInk)
            if (!bot.description.isNullOrEmpty()) {
                Text(text = bot.description, fontSize = 14.sp, color = c.secondaryInk, textAlign = TextAlign.Center)
            }
        }
    }
}

private val CHAT_TIME_FMT = ThreadLocal.withInitial { SimpleDateFormat("ah:mm", Locale.CHINA) }
private val CHAT_MONTH_DAY_FMT = ThreadLocal.withInitial { SimpleDateFormat("M月d日 ah:mm", Locale.CHINA) }
private val CHAT_FULL_YEAR_FMT = ThreadLocal.withInitial { SimpleDateFormat("yyyy年M月d日 ah:mm", Locale.CHINA) }
private val CHAT_CALENDAR_A = ThreadLocal.withInitial { Calendar.getInstance() }
private val CHAT_CALENDAR_B = ThreadLocal.withInitial { Calendar.getInstance() }

private fun shouldShowTimestampDivider(prevAt: Double?, current: WireMessage): Boolean {
    if (current.at <= 0.0) return false
    if (current.kind != "text" && current.kind != "options" && current.kind != "screen") return false
    if (prevAt == null || prevAt <= 0.0) return true
    val prevSec = if (prevAt > 10_000_000_000.0) prevAt / 1000.0 else prevAt
    val currSec = if (current.at > 10_000_000_000.0) current.at / 1000.0 else current.at
    if (currSec - prevSec >= 300.0) return true
    val c1 = CHAT_CALENDAR_A.get()!!.apply { timeInMillis = (prevSec * 1000.0).toLong() }
    val c2 = CHAT_CALENDAR_B.get()!!.apply { timeInMillis = (currSec * 1000.0).toLong() }
    return c1.get(Calendar.YEAR) != c2.get(Calendar.YEAR) || c1.get(Calendar.DAY_OF_YEAR) != c2.get(Calendar.DAY_OF_YEAR)
}

private fun formatChatTimestampDivider(epochMs: Double): String {
    val millis = if (epochMs > 10_000_000_000.0) epochMs.toLong() else (epochMs * 1000.0).toLong()
    val date = Date(millis)
    val now = CHAT_CALENDAR_A.get()!!.apply { timeInMillis = System.currentTimeMillis() }
    val target = CHAT_CALENDAR_B.get()!!.apply { timeInMillis = millis }
    val sameYear = now.get(Calendar.YEAR) == target.get(Calendar.YEAR)
    val dayDiff = now.get(Calendar.DAY_OF_YEAR) - target.get(Calendar.DAY_OF_YEAR)
    val timeStr = CHAT_TIME_FMT.get()!!.format(date)
    return when {
        sameYear && dayDiff == 0 -> "今天 $timeStr"
        sameYear && dayDiff == 1 -> "昨天 $timeStr"
        sameYear -> CHAT_MONTH_DAY_FMT.get()!!.format(date)
        else -> CHAT_FULL_YEAR_FMT.get()!!.format(date)
    }
}
