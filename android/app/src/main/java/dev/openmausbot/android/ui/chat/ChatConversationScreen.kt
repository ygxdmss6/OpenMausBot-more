package dev.openmausbot.android.ui.chat

import android.Manifest
import android.content.pm.PackageManager
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.PickVisualMediaRequest
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.animation.AnimatedContent
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.animation.scaleIn
import androidx.compose.animation.togetherWith
import androidx.compose.foundation.ExperimentalFoundationApi
import androidx.compose.foundation.background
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
import androidx.compose.foundation.lazy.itemsIndexed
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
import androidx.compose.material.icons.rounded.Image
import androidx.compose.material.icons.rounded.KeyboardArrowDown
import androidx.compose.material.icons.rounded.Mic
import androidx.compose.material.icons.rounded.MicOff
import androidx.compose.material.icons.rounded.MoreHoriz
import androidx.compose.material.icons.rounded.PlayCircle
import androidx.compose.material.icons.rounded.StopCircle
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.DropdownMenu
import androidx.compose.material3.DropdownMenuItem
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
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
import androidx.compose.ui.hapticfeedback.HapticFeedbackType
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.platform.LocalClipboardManager
import androidx.compose.ui.platform.LocalConfiguration
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalHapticFeedback
import androidx.compose.ui.text.AnnotatedString
import androidx.compose.ui.text.SpanStyle
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.buildAnnotatedString
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.text.withStyle
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.core.content.ContextCompat
import dev.openmausbot.android.core.models.WireBot
import dev.openmausbot.android.core.models.WireGroup
import dev.openmausbot.android.core.models.WireMessage
import dev.openmausbot.android.core.text.AttachmentMarkup
import dev.openmausbot.android.core.text.ParsedInlineAttachment
import dev.openmausbot.android.state.AppStore
import dev.openmausbot.android.state.ChatTarget
import dev.openmausbot.android.state.SpeechDictationController
import dev.openmausbot.android.ui.components.AuthenticatedImage
import dev.openmausbot.android.ui.components.BotMascotAvatar
import dev.openmausbot.android.ui.components.MarkdownContent
import dev.openmausbot.android.ui.components.RoomAvatar
import dev.openmausbot.android.ui.theme.LocalGrokColors
import dev.openmausbot.android.ui.theme.grokFloatingGlass
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import java.io.ByteArrayOutputStream
import java.text.SimpleDateFormat
import java.util.Calendar
import java.util.Date
import java.util.Locale

/**
 * 1:1 像素级复刻原版 Grok Bot / iOS 聊天页：
 * - 液态毛玻璃三件套悬浮顶栏（左返回+其他会话未读黑圆角标 / 中群头像或单聊模型副标胶囊 / 右 `···` 按钮）；
 * - 居中时间分隔行（`今天 上午11:24`）；
 * - 无描边 `#F2F2F4` Bot 气泡 + 纯黑胶囊用户短消息 + 群聊连发收尾左下角 20dp 有机小头像；
 * - 居中 `发消息给 [小吉祥物] 队友名` 协作行；
 * - 底部无底色 1.8s 弹性轮播 26dp 吉祥物并发工作状态条；
 * - 底部一体化悬浮大圆角胶囊输入栏（内嵌 `+` 选图 + 无框输入 + 语音麦克风/发送/停止三态圆钮）。
 */
@Composable
fun ChatConversationScreen(
    store: AppStore,
    target: ChatTarget,
    onBack: () -> Unit,
    onOpenRoomSettings: (String) -> Unit,
    onOpenBotModel: (String) -> Unit,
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
                    hasText || hasAtt || msg.isLivePlaceholder
                }
                "thinking" -> true
                "options" -> msg.card != null
                "activity" -> msg.tool != null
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

    LaunchedEffect(threadId) {
        if (threadId.isEmpty()) return@LaunchedEffect
        store.ensureThreadLoaded(threadId)
        store.markRead(target)
    }

    LaunchedEffect(messages.size, store.liveRevision) {
        val total = listState.layoutInfo.totalItemsCount
        if (total > 0) {
            listState.scrollToItem(total - 1)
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

            if (store.hasMoreByThread[threadId] == true) {
                item(key = "load-more") {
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
                                    .clip(CircleShape)
                                    .clickable { scope.launch { store.loadOlderMessages(threadId) } }
                                    .padding(horizontal = 12.dp, vertical = 4.dp),
                            )
                        }
                    }
                }
            }

            if (messages.isEmpty()) {
                item(key = "empty-chat") {
                    EmptyChatPlaceholder(group = group, bot = bot, groupMembers = groupMembers, store = store)
                }
            }

            itemsIndexed(messages, key = { _, m -> m.id }) { index, message ->
                val prev = if (index > 0) messages[index - 1] else null
                val next = if (index + 1 < messages.size) messages[index + 1] else null
                val showTimeDivider = shouldShowTimestampDivider(prev, message)

                val isSamePrevSpeaker = !showTimeDivider &&
                    prev != null && !prev.isUser && prev.kind == "text" &&
                    prev.from?.botId == message.from?.botId

                val nextShowsTime = next != null && shouldShowTimestampDivider(message, next)
                val isSameNextSpeaker = !nextShowsTime &&
                    next != null && !next.isUser && next.kind == "text" &&
                    next.from?.botId == message.from?.botId

                val showSpeakerName = group != null && !message.isUser && message.kind == "text" && !isSamePrevSpeaker
                val showSpeakerAvatar = group != null && !message.isUser && message.kind == "text" && !isSameNextSpeaker

                Column(modifier = Modifier.fillMaxWidth()) {
                    if (showTimeDivider) {
                        Text(
                            text = formatChatTimestampDivider(message.at),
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
                        message = message,
                        allMessages = messages,
                        group = group,
                        bot = bot,
                        botMap = botMap,
                        showSpeakerName = showSpeakerName,
                        showSpeakerAvatar = showSpeakerAvatar,
                        showRaw = rawMessageIds.contains(message.id),
                        maxBubbleWidth = maxBubbleWidth,
                        onReply = { replyToMessage = it },
                        onPreviewImage = { previewImagePath = it },
                        onToggleRaw = { id ->
                            rawMessageIds = if (rawMessageIds.contains(id)) rawMessageIds - id else rawMessageIds + id
                        },
                    )
                }
            }

            if (store.pendingThinkingThreads.contains(threadId) && messages.none { it.isLivePlaceholder }) {
                item(key = "pending-thinking") {
                    ThinkingBubble(
                        speakerName = if (group != null) null else bot?.name,
                        text = "正在建立响应…",
                        isGroup = group != null,
                        maxBubbleWidth = maxBubbleWidth,
                    )
                }
            }

            item(key = "bottom-anchor") {
                Spacer(
                    modifier = Modifier
                        .navigationBarsPadding()
                        .height(if (shouldShowWorkingRow) 124.dp else 94.dp),
                )
            }
        }

        // 顶部悬浮液态毛玻璃三件套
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
            onTrailingTap = {
                haptic.performHapticFeedback(HapticFeedbackType.TextHandleMove)
                if (group != null) onOpenRoomSettings(group.id)
                else if (bot != null) onOpenBotModel(bot.id)
            },
            modifier = Modifier.align(Alignment.TopCenter),
        )

        // 底部无分割线渐隐托底 + 单行轮播工作条 + 一体化悬浮胶囊输入栏
        Column(
            modifier = Modifier
                .fillMaxWidth()
                .align(Alignment.BottomCenter)
                .background(
                    Brush.verticalGradient(
                        colors = listOf(
                            Color.Transparent,
                            c.appBackground.copy(alpha = 0.88f),
                            c.appBackground,
                        )
                    )
                )
                .navigationBarsPadding()
                .imePadding()
                .padding(top = 8.dp, bottom = 10.dp),
            verticalArrangement = Arrangement.spacedBy(8.dp),
        ) {
            if (shouldShowWorkingRow) {
                GrokWorkingStatusStrip(
                    store = store,
                    group = group,
                    bot = bot,
                    groupMembers = groupMembers,
                    workers = concurrentWorkers,
                    hasLiveStreamingText = hasLiveStreamingText,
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
                                .grokFloatingGlass(CircleShape, elevation = 4.dp)
                                .clickable {
                                    draftText = AttachmentMarkup.replaceActiveMention(draftText, member.name)
                                }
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
                            .size(16.dp)
                            .clickable { dictation.errorMessage = null },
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
                            .size(16.dp)
                            .clickable { replyToMessage = null },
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
                                    .size(14.dp)
                                    .clickable { pendingAttachments = pendingAttachments.filterNot { it.id == att.id } },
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
                    .grokFloatingGlass(RoundedCornerShape(25.dp), elevation = 10.dp)
                    .padding(horizontal = 8.dp, vertical = 8.dp),
                verticalAlignment = Alignment.Bottom,
                horizontalArrangement = Arrangement.spacedBy(10.dp),
            ) {
                // 内嵌左侧：34×34 圆形浅灰 `+` 选图
                Box(
                    modifier = Modifier
                        .size(34.dp)
                        .clip(CircleShape)
                        .background(c.raisedSurface)
                        .clickable(enabled = !uploadingImage) {
                            photoPickerLauncher.launch(
                                PickVisualMediaRequest(ActivityResultContracts.PickVisualMedia.ImageOnly)
                            )
                        },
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

                // 内嵌右侧：34×34 智能三态圆钮（录音停止 / 发送 / 停止生成 / 语音麦克风）
                when {
                    dictation.isRecording -> {
                        Box(
                            modifier = Modifier
                                .size(34.dp)
                                .clip(CircleShape)
                                .background(c.danger)
                                .clickable {
                                    dictation.stop()
                                    haptic.performHapticFeedback(HapticFeedbackType.TextHandleMove)
                                },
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
                                .clip(CircleShape)
                                .background(if (c.isDark) Color.White else Color(0xFF111318))
                                .clickable(enabled = !uploadingImage) { sendCurrentDraft() },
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
                                .clip(CircleShape)
                                .background(c.danger.copy(alpha = 0.14f))
                                .clickable {
                                    haptic.performHapticFeedback(HapticFeedbackType.LongPress)
                                    scope.launch { store.stopWorking(target) }
                                },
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
                                .clip(CircleShape)
                                .background(c.raisedSurface)
                                .clickable {
                                    val granted = ContextCompat.checkSelfPermission(
                                        context,
                                        Manifest.permission.RECORD_AUDIO,
                                    ) == PackageManager.PERMISSION_GRANTED
                                    if (granted) {
                                        dictation.start(draftText) { spoken -> draftText = spoken }
                                    } else {
                                        audioPermLauncher.launch(Manifest.permission.RECORD_AUDIO)
                                    }
                                },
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

        // 全屏图片查看器
        previewImagePath?.let { path ->
            FullscreenImageOverlay(
                store = store,
                path = path,
                onDismiss = { previewImagePath = null },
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
        // 左侧返回胶囊（带其他会话未读黑圆数字角标）
        Box(modifier = Modifier.align(Alignment.CenterStart)) {
            if (otherUnreadCount > 0) {
                Row(
                    modifier = Modifier
                        .height(44.dp)
                        .grokFloatingGlass(CircleShape)
                        .clickable(onClick = onBack)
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
                        .grokFloatingGlass(CircleShape)
                        .clickable(onClick = onBack),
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

        // 中间悬浮标题胶囊
        Row(
            modifier = Modifier
                .align(Alignment.Center)
                .padding(horizontal = if (otherUnreadCount > 0) 92.dp else 64.dp)
                .height(44.dp)
                .grokFloatingGlass(CircleShape)
                .clickable(onClick = onCenterTap)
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

        // 右上 `···` 独立圆形毛玻璃按钮
        Box(
            modifier = Modifier
                .align(Alignment.CenterEnd)
                .size(44.dp)
                .grokFloatingGlass(CircleShape)
                .clickable(onClick = onTrailingTap),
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

@Composable
private fun GrokWorkingStatusStrip(
    store: AppStore,
    group: WireGroup?,
    bot: WireBot?,
    groupMembers: List<WireBot>,
    workers: List<WireBot>,
    hasLiveStreamingText: Boolean,
) {
    val c = LocalGrokColors.current
    var tick by remember { mutableIntStateOf(0) }

    LaunchedEffect(workers.size) {
        if (workers.size > 1) {
            while (true) {
                delay(1800L)
                tick++
            }
        }
    }

    val activeBot = if (workers.isNotEmpty()) {
        workers[tick % workers.size]
    } else {
        bot ?: groupMembers.firstOrNull()
    }

    val nameInk = c.primaryInk.copy(alpha = 0.84f)
    val mutedInk = c.tertiaryInk
    val statusText = remember(group, workers, hasLiveStreamingText, nameInk, mutedInk) {
        buildAnnotatedString {
            if (group == null) {
                withStyle(SpanStyle(color = mutedInk)) {
                    append(if (hasLiveStreamingText) "正在完成..." else "正在思考...")
                }
            } else {
                when (workers.size) {
                    0 -> withStyle(SpanStyle(color = mutedInk)) {
                        append(if (hasLiveStreamingText) "正在完成..." else "正在工作...")
                    }
                    1 -> {
                        if (hasLiveStreamingText) {
                            withStyle(SpanStyle(color = mutedInk)) { append("正在完成...") }
                        } else {
                            withStyle(SpanStyle(color = nameInk)) { append(workers[0].name) }
                            withStyle(SpanStyle(color = mutedInk)) { append(" 正在工作...") }
                        }
                    }
                    2 -> {
                        withStyle(SpanStyle(color = nameInk)) { append("${workers[0].name}, ${workers[1].name}") }
                        withStyle(SpanStyle(color = mutedInk)) { append(" 正在工作...") }
                    }
                    else -> {
                        val rest = workers.size - 2
                        withStyle(SpanStyle(color = nameInk)) { append("${workers[0].name}, ${workers[1].name} 和 ") }
                        withStyle(SpanStyle(color = mutedInk)) { append("另外 $rest 个 正在工作...") }
                    }
                }
            }
        }
    }

    Row(
        modifier = Modifier
            .fillMaxWidth()
            .padding(horizontal = 18.dp, vertical = 2.dp),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(10.dp),
    ) {
        if (activeBot != null) {
            AnimatedContent(
                targetState = activeBot,
                transitionSpec = { (fadeIn() + scaleIn(initialScale = 0.82f)) togetherWith fadeOut() },
                label = "rotatingWorkerMascot",
            ) { current ->
                BotMascotAvatar(
                    bot = current,
                    store = store,
                    size = 26.dp,
                    working = true,
                )
            }
        } else {
            CircularProgressIndicator(strokeWidth = 2.dp, color = c.secondaryInk, modifier = Modifier.size(18.dp))
        }

        Text(
            text = statusText,
            fontSize = 14.5.sp,
            maxLines = 1,
            overflow = TextOverflow.Ellipsis,
        )
    }
}

@OptIn(ExperimentalFoundationApi::class)
@Composable
private fun ChatMessageRow(
    store: AppStore,
    threadId: String,
    message: WireMessage,
    allMessages: List<WireMessage>,
    group: WireGroup?,
    bot: WireBot?,
    botMap: Map<String, WireBot>,
    showSpeakerName: Boolean,
    showSpeakerAvatar: Boolean,
    showRaw: Boolean,
    maxBubbleWidth: Dp,
    onReply: (WireMessage) -> Unit,
    onPreviewImage: (String) -> Unit,
    onToggleRaw: (String) -> Unit,
) {
    val c = LocalGrokColors.current
    val clipboard = LocalClipboardManager.current
    val haptic = LocalHapticFeedback.current
    val scope = rememberCoroutineScope()

    if (message.kind == "thinking") {
        ThinkingBubble(
            speakerName = message.from?.name,
            text = message.text ?: "正在思考…",
            isGroup = group != null,
            maxBubbleWidth = maxBubbleWidth,
        )
        return
    }
    if (message.kind == "options" && message.card != null) {
        ApprovalCard(
            store = store,
            threadId = threadId,
            card = message.card,
            modifier = Modifier.widthIn(max = maxBubbleWidth),
        )
        return
    }
    if (message.kind == "activity" && message.tool != null) {
        ToolActivityRow(store = store, message = message, tool = message.tool)
        return
    }

    val parsed = remember(message.text) { AttachmentMarkup.split(message.text.orEmpty()) }
    val quoted = remember(message.replyToId, allMessages) {
        message.replyToId?.let { rid -> allMessages.firstOrNull { it.id == rid } }
    }
    val speakerBot = remember(message.from?.botId, botMap) {
        message.from?.botId?.let { botMap[it] }
    }
    val imagePaths = remember(parsed.images, message.attachments) {
        parsed.images.map { it.path } + message.attachments.orEmpty().filter { it.kind == "image" }.map { it.path }
    }
    val audioList = remember(message.attachments) {
        message.attachments.orEmpty().filter { it.kind == "audio" }
    }
    val fileNames = remember(parsed.files, message.attachments) {
        parsed.files.map { it.name } + message.attachments.orEmpty().filter { it.kind == "file" }.mapNotNull { it.name }
    }

    val isShortUserPill = message.isUser &&
        quoted == null &&
        imagePaths.isEmpty() &&
        audioList.isEmpty() &&
        fileNames.isEmpty() &&
        !parsed.displayText.contains('\n') &&
        parsed.displayText.length <= 18

    var showMenu by remember { mutableStateOf(false) }

    Column(
        modifier = Modifier.fillMaxWidth(),
        horizontalAlignment = if (message.isUser) Alignment.End else Alignment.Start,
        verticalArrangement = Arrangement.spacedBy(4.dp),
    ) {
        if (showSpeakerName && !message.from?.name.isNullOrEmpty()) {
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
            if (!message.isUser && group != null) {
                if (showSpeakerAvatar) {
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
                        QuoteBanner(quoted, insideUserBubble = message.isUser, fallbackBotName = bot?.name ?: "Bot")
                    }

                    if (imagePaths.isNotEmpty()) {
                        Column(verticalArrangement = Arrangement.spacedBy(6.dp)) {
                            for (imgPath in imagePaths) {
                                AuthenticatedImage(
                                    store = store,
                                    path = imgPath,
                                    contentScale = ContentScale.Crop,
                                    modifier = Modifier
                                        .widthIn(max = 240.dp)
                                        .heightIn(min = 120.dp, max = 220.dp)
                                        .clip(RoundedCornerShape(12.dp))
                                        .clickable { onPreviewImage(imgPath) },
                                    placeholder = {
                                        Box(
                                            modifier = Modifier
                                                .size(200.dp, 140.dp)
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
                            val playing = store.speakingMessageId == message.id
                            Row(
                                modifier = Modifier
                                    .clip(CircleShape)
                                    .background(c.accent.copy(alpha = 0.14f))
                                    .clickable { scope.launch { store.playAttachmentAudio(note.path, message.id) } }
                                    .padding(horizontal = 12.dp, vertical = 8.dp),
                                verticalAlignment = Alignment.CenterVertically,
                                horizontalArrangement = Arrangement.spacedBy(8.dp),
                            ) {
                                Icon(
                                    imageVector = if (playing) Icons.Rounded.StopCircle else Icons.Rounded.PlayCircle,
                                    contentDescription = null,
                                    tint = c.accent,
                                    modifier = Modifier.size(20.dp),
                                )
                                Text(
                                    text = if (playing) "正在播放语音…" else "播放语音条",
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

                    if (parsed.displayText.isNotEmpty()) {
                        if (showRaw) {
                            Text(
                                text = parsed.displayText,
                                fontSize = 13.5.sp,
                                fontFamily = FontFamily.Monospace,
                                color = if (message.isUser) Color.White else c.primaryInk,
                            )
                        } else {
                            MarkdownContent(text = parsed.displayText, isUser = message.isUser)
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
                    if (parsed.displayText.isNotEmpty()) {
                        DropdownMenuItem(
                            text = { Text("复制全文") },
                            onClick = {
                                showMenu = false
                                clipboard.setText(AnnotatedString(parsed.displayText))
                            },
                        )
                    }
                    if (!message.isUser && parsed.displayText.isNotEmpty()) {
                        val isSpeaking = store.speakingMessageId == message.id
                        DropdownMenuItem(
                            text = { Text(if (isSpeaking) "停止朗读" else "朗读回复") },
                            onClick = {
                                showMenu = false
                                scope.launch {
                                    store.toggleSpeak(message.id, parsed.displayText, speakerBot?.id, speakerBot?.voice)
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

        // 表情回应胶囊
        val reactions = message.reactions
        if (!reactions.isNullOrEmpty()) {
            val grouped = remember(reactions) { reactions.groupBy { it.emoji } }
            Row(
                modifier = Modifier.padding(start = if (!message.isUser && group != null) 28.dp else 4.dp),
                horizontalArrangement = Arrangement.spacedBy(6.dp),
            ) {
                for (emoji in grouped.keys.sorted()) {
                    val count = grouped[emoji]?.size ?: 1
                    Row(
                        modifier = Modifier
                            .clip(CircleShape)
                            .background(c.raisedSurface)
                            .clickable { scope.launch { store.toggleReaction(threadId, message.id, emoji) } }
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
private fun ThinkingBubble(
    speakerName: String?,
    text: String,
    isGroup: Boolean,
    maxBubbleWidth: Dp,
) {
    val c = LocalGrokColors.current
    Column(verticalArrangement = Arrangement.spacedBy(4.dp)) {
        if (isGroup && !speakerName.isNullOrEmpty()) {
            Text(
                text = speakerName,
                fontSize = 12.5.sp,
                color = c.tertiaryInk,
                modifier = Modifier.padding(start = 30.dp),
            )
        }
        Row(
            modifier = Modifier
                .padding(start = if (isGroup) 28.dp else 0.dp)
                .widthIn(max = maxBubbleWidth)
                .clip(RoundedCornerShape(18.dp))
                .background(c.cardSurface.copy(alpha = 0.85f))
                .padding(horizontal = 14.dp, vertical = 10.dp),
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.spacedBy(8.dp),
        ) {
            CircularProgressIndicator(strokeWidth = 2.dp, color = c.secondaryInk, modifier = Modifier.size(14.dp))
            Text(
                text = text,
                fontSize = 14.sp,
                color = c.secondaryInk,
                maxLines = 2,
                overflow = TextOverflow.Ellipsis,
            )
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

private fun shouldShowTimestampDivider(prev: WireMessage?, current: WireMessage): Boolean {
    if (current.at <= 0.0) return false
    if (current.kind != "text" && current.kind != "options") return false
    if (prev == null) return true
    val prevSec = if (prev.at > 10_000_000_000.0) prev.at / 1000.0 else prev.at
    val currSec = if (current.at > 10_000_000_000.0) current.at / 1000.0 else current.at
    if (currSec - prevSec >= 300.0) return true
    val c1 = Calendar.getInstance().apply { timeInMillis = (prevSec * 1000).toLong() }
    val c2 = Calendar.getInstance().apply { timeInMillis = (currSec * 1000).toLong() }
    return c1.get(Calendar.YEAR) != c2.get(Calendar.YEAR) || c1.get(Calendar.DAY_OF_YEAR) != c2.get(Calendar.DAY_OF_YEAR)
}

private fun formatChatTimestampDivider(epochMs: Double): String {
    val millis = if (epochMs > 10_000_000_000.0) epochMs.toLong() else (epochMs * 1000.0).toLong()
    val date = Date(millis)
    val now = Calendar.getInstance()
    val target = Calendar.getInstance().apply { time = date }
    val sameYear = now.get(Calendar.YEAR) == target.get(Calendar.YEAR)
    val dayDiff = now.get(Calendar.DAY_OF_YEAR) - target.get(Calendar.DAY_OF_YEAR)
    val timeStr = SimpleDateFormat("ah:mm", Locale.CHINA).format(date)
    return when {
        sameYear && dayDiff == 0 -> "今天 $timeStr"
        sameYear && dayDiff == 1 -> "昨天 $timeStr"
        sameYear -> SimpleDateFormat("M月d日 ah:mm", Locale.CHINA).format(date)
        else -> SimpleDateFormat("yyyy年M月d日 ah:mm", Locale.CHINA).format(date)
    }
}
