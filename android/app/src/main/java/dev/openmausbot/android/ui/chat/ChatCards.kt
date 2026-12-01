package dev.openmausbot.android.ui.chat

import android.graphics.Bitmap
import androidx.compose.animation.AnimatedVisibility
import androidx.compose.foundation.Image
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.gestures.detectTransformGestures
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.statusBarsPadding
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.BasicTextField
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.rounded.ArrowOutward
import androidx.compose.material.icons.rounded.CheckCircle
import androidx.compose.material.icons.rounded.Close
import androidx.compose.material.icons.rounded.Error
import androidx.compose.material.icons.rounded.Help
import androidx.compose.material.icons.rounded.KeyboardArrowDown
import androidx.compose.material.icons.rounded.KeyboardArrowUp
import androidx.compose.material.icons.rounded.VerifiedUser
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableFloatStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.SolidColor
import androidx.compose.ui.graphics.asImageBitmap
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import dev.openmausbot.android.core.models.OptionCardData
import dev.openmausbot.android.core.models.WireBot
import dev.openmausbot.android.core.models.WireMessage
import dev.openmausbot.android.core.models.WireTool
import dev.openmausbot.android.state.AppStore
import dev.openmausbot.android.ui.components.BotMascotAvatar
import dev.openmausbot.android.ui.theme.LocalGrokColors
import kotlinx.coroutines.launch

/** 原生审批 / 提问交互卡片。 */
@Composable
fun ApprovalCard(
    store: AppStore,
    threadId: String,
    card: OptionCardData,
    modifier: Modifier = Modifier,
) {
    val c = LocalGrokColors.current
    val scope = rememberCoroutineScope()
    var answerInput by remember { mutableStateOf("") }
    var busy by remember { mutableStateOf(false) }

    fun submit(requestId: String, behavior: String, message: String? = null, always: Boolean = false) {
        if (busy) return
        busy = true
        scope.launch {
            store.respondToCard(threadId, requestId, behavior, message, always)
            busy = false
        }
    }

    Column(
        modifier = modifier
            .clip(RoundedCornerShape(18.dp))
            .background(c.cardSurface)
            .border(
                width = if (card.isPending) 1.2.dp else 0.75.dp,
                color = if (card.isPending) c.accent.copy(alpha = 0.45f) else c.hairline,
                shape = RoundedCornerShape(18.dp),
            )
            .padding(14.dp),
        verticalArrangement = Arrangement.spacedBy(10.dp),
    ) {
        Row(
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.spacedBy(8.dp),
        ) {
            Icon(
                imageVector = if (card.isPermission) Icons.Rounded.VerifiedUser else Icons.Rounded.Help,
                contentDescription = null,
                tint = if (card.isPending) c.accent else c.secondaryInk,
                modifier = Modifier.size(18.dp),
            )
            Text(
                text = card.title,
                fontSize = 14.5.sp,
                fontWeight = FontWeight.SemiBold,
                color = c.primaryInk,
                modifier = Modifier.weight(1f),
            )
            if (!card.isPending) {
                val (label, tint) = when {
                    card.answered in setOf("allow", "allowed-once", "answered") -> "已处理" to c.success
                    card.answered == "deny" -> "已拒绝" to c.danger
                    card.stopped == true -> "已停止" to c.secondaryInk
                    else -> "已失效" to c.secondaryInk
                }
                Text(
                    text = label,
                    fontSize = 11.5.sp,
                    fontWeight = FontWeight.Medium,
                    color = tint,
                    modifier = Modifier
                        .clip(CircleShape)
                        .background(tint.copy(alpha = 0.14f))
                        .padding(horizontal = 8.dp, vertical = 3.dp),
                )
            }
        }

        if (card.subtitle.isNotEmpty()) {
            Text(
                text = card.subtitle,
                fontSize = 13.5.sp,
                color = c.secondaryInk,
                lineHeight = 19.sp,
            )
        }

        if (!card.tool.isNullOrEmpty()) {
            Text(
                text = card.tool,
                fontSize = 12.sp,
                fontFamily = FontFamily.Monospace,
                color = c.secondaryInk,
                modifier = Modifier
                    .clip(RoundedCornerShape(7.dp))
                    .background(c.raisedSurface)
                    .padding(horizontal = 8.dp, vertical = 4.dp),
            )
        }

        val reqId = card.requestId
        if (card.isPending && !reqId.isNullOrEmpty()) {
            if (card.isPermission) {
                Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                    Box(
                        modifier = Modifier
                            .weight(1f)
                            .clip(RoundedCornerShape(11.dp))
                            .background(c.accent)
                            .clickable(enabled = !busy) { submit(reqId, "allow", always = false) }
                            .padding(vertical = 9.dp),
                        contentAlignment = Alignment.Center,
                    ) {
                        Text("允许", fontSize = 14.sp, fontWeight = FontWeight.SemiBold, color = Color.White)
                    }
                    if (card.allowSession == true) {
                        Box(
                            modifier = Modifier
                                .clip(RoundedCornerShape(11.dp))
                                .background(c.raisedSurface)
                                .clickable(enabled = !busy) { submit(reqId, "allow", always = true) }
                                .padding(horizontal = 12.dp, vertical = 9.dp),
                            contentAlignment = Alignment.Center,
                        ) {
                            Text("本次会话允许", fontSize = 13.5.sp, fontWeight = FontWeight.Medium, color = c.primaryInk)
                        }
                    }
                    Box(
                        modifier = Modifier
                            .clip(RoundedCornerShape(11.dp))
                            .background(c.danger.copy(alpha = 0.12f))
                            .clickable(enabled = !busy) { submit(reqId, "deny", always = false) }
                            .padding(horizontal = 14.dp, vertical = 9.dp),
                        contentAlignment = Alignment.Center,
                    ) {
                        Text("拒绝", fontSize = 14.sp, fontWeight = FontWeight.Medium, color = c.danger)
                    }
                }
            } else {
                Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
                    for (opt in card.options) {
                        Row(
                            modifier = Modifier
                                .fillMaxWidth()
                                .clip(RoundedCornerShape(11.dp))
                                .background(c.raisedSurface)
                                .clickable(enabled = !busy) { submit(reqId, "answer", message = opt) }
                                .padding(horizontal = 12.dp, vertical = 9.dp),
                            verticalAlignment = Alignment.CenterVertically,
                        ) {
                            Text(
                                text = opt,
                                fontSize = 14.sp,
                                fontWeight = FontWeight.Medium,
                                color = c.primaryInk,
                                modifier = Modifier.weight(1f),
                            )
                            Icon(
                                imageVector = Icons.Rounded.ArrowOutward,
                                contentDescription = null,
                                tint = c.tertiaryInk,
                                modifier = Modifier.size(14.dp),
                            )
                        }
                    }
                    if (card.fixedOptions != true) {
                        Row(
                            horizontalArrangement = Arrangement.spacedBy(8.dp),
                            verticalAlignment = Alignment.CenterVertically,
                        ) {
                            Box(
                                modifier = Modifier
                                    .weight(1f)
                                    .clip(RoundedCornerShape(10.dp))
                                    .background(c.raisedSurface)
                                    .padding(horizontal = 10.dp, vertical = 9.dp),
                            ) {
                                if (answerInput.isEmpty()) {
                                    Text("输入自定义回复…", fontSize = 14.sp, color = c.tertiaryInk)
                                }
                                BasicTextField(
                                    value = answerInput,
                                    onValueChange = { answerInput = it },
                                    singleLine = true,
                                    textStyle = TextStyle(color = c.primaryInk, fontSize = 14.sp),
                                    cursorBrush = SolidColor(c.accent),
                                    modifier = Modifier.fillMaxWidth(),
                                )
                            }
                            val canReply = answerInput.trim().isNotEmpty() && !busy
                            Box(
                                modifier = Modifier
                                    .clip(RoundedCornerShape(10.dp))
                                    .background(c.accent.copy(alpha = if (canReply) 1f else 0.45f))
                                    .clickable(enabled = canReply) {
                                        submit(reqId, "answer", message = answerInput.trim())
                                    }
                                    .padding(horizontal = 12.dp, vertical = 9.dp),
                            ) {
                                Text("发送", fontSize = 13.5.sp, fontWeight = FontWeight.SemiBold, color = Color.White)
                            }
                        }
                    }
                }
            }
        } else if (!card.answeredText.isNullOrEmpty()) {
            Text(
                text = "已回复：${card.answeredText}",
                fontSize = 13.sp,
                color = c.secondaryInk,
            )
        }
    }
}

private data class HandoffTarget(
    val verb: String,
    val bot: WireBot?,
    val name: String,
    val colorName: String?,
)

private val zhHandoffPrefixes = listOf(
    "发消息给", "已发送给", "发送给", "已转交给", "转交给",
    "已交给", "交给", "已通知", "通知", "已告知", "告知",
    "已联系", "联系", "询问", "问了",
)

private fun extractZhVerb(text: String): String? {
    val trimmed = text.trim()
    for (p in zhHandoffPrefixes) {
        if (trimmed.startsWith(p)) {
            return if (p == "已发送给" || p == "发送给") "发消息给" else p
        }
    }
    return null
}

private fun resolveHandoffTarget(message: WireMessage, tool: WireTool, bots: List<WireBot>): HandoffTarget? {
    if (tool.ok == false) return null

    // 1. 服务端结构化 comm
    message.comm?.let { comm ->
        val matched = comm.withBotId?.let { id -> bots.firstOrNull { it.id == id } }
            ?: comm.withName?.let { name -> bots.firstOrNull { it.name == name } }
        val resolvedName = matched?.name ?: comm.withName.orEmpty()
        if (resolvedName.isNotEmpty()) {
            val verb = extractZhVerb(tool.name) ?: extractZhVerb(tool.displayTitle) ?: "发消息给"
            return HandoffTarget(verb, matched, resolvedName, comm.withColor)
        }
    }

    // 2. threadRef
    message.threadRef?.botId?.let { refId ->
        bots.firstOrNull { it.id == refId }?.let { matched ->
            val verb = extractZhVerb(tool.name) ?: extractZhVerb(tool.displayTitle) ?: "发消息给"
            return HandoffTarget(verb, matched, matched.name, null)
        }
    }

    // 3. 中文前缀
    for (candidate in listOf(tool.name, tool.displayTitle)) {
        val trimmed = candidate.trim()
        for (prefix in zhHandoffPrefixes) {
            if (trimmed.startsWith(prefix)) {
                val rawTarget = trimmed.removePrefix(prefix).trim().trimStart('@').trim()
                if (rawTarget.isEmpty()) continue
                val matched = bots.firstOrNull { it.name == rawTarget }
                    ?: bots.firstOrNull { rawTarget.contains(it.name) || it.name.contains(rawTarget) }
                val verb = if (prefix == "已发送给" || prefix == "发送给") "发消息给" else prefix
                return HandoffTarget(verb, matched, matched?.name ?: rawTarget, null)
            }
        }
    }

    // 4. 英文 Messaged @Name / coordinate_bots
    val title = tool.displayTitle.trim()
    for (enPrefix in listOf("Messaged ", "Asked ", "Contacted ", "Notified ")) {
        if (title.startsWith(enPrefix)) {
            val rawTarget = title.removePrefix(enPrefix).trim().trimStart('@').trim()
            if (rawTarget.isEmpty()) continue
            val matched = bots.firstOrNull { it.name.equals(rawTarget, ignoreCase = true) }
            return HandoffTarget("发消息给", matched, matched?.name ?: rawTarget, null)
        }
    }

    val lowerName = tool.name.lowercase()
    if (lowerName.contains("coordinate_bots") || lowerName.contains("ask_bot") ||
        lowerName.contains("message_bot") || lowerName.contains("talk_to")
    ) {
        val haystack = listOfNotNull(tool.input, tool.summary, tool.displayTitle).joinToString(" ")
        bots.firstOrNull { it.id != message.from?.botId && (haystack.contains(it.name) || haystack.contains(it.id)) }
            ?.let { matched ->
                return HandoffTarget("发消息给", matched, matched.name, null)
            }
    }

    return null
}

/**
 * 1:1 对标原版 Grok Bot：跨 Bot 联络活动居中清雅一行 `发消息给 [18dp 吉祥物] 队友名`，
 * 常规工具调用呈轻量胶囊，点击均可平滑展开入参/输出详情。
 */
@Composable
fun ToolActivityRow(
    store: AppStore,
    message: WireMessage,
    tool: WireTool,
    modifier: Modifier = Modifier,
) {
    val c = LocalGrokColors.current
    var expanded by remember { mutableStateOf(false) }
    val handoff = remember(message, tool, store.bots) { resolveHandoffTarget(message, tool, store.bots) }
    val hasDetails = !tool.summary.isNullOrEmpty() || !tool.input.isNullOrEmpty() || !tool.output.isNullOrEmpty()

    Column(
        modifier = modifier.fillMaxWidth(),
        horizontalAlignment = if (handoff != null) Alignment.CenterHorizontally else Alignment.Start,
        verticalArrangement = Arrangement.spacedBy(6.dp),
    ) {
        if (handoff != null) {
            Row(
                modifier = Modifier
                    .clip(CircleShape)
                    .clickable(enabled = hasDetails) { expanded = !expanded }
                    .padding(horizontal = 12.dp, vertical = 5.dp),
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(6.dp),
            ) {
                Text(
                    text = handoff.verb,
                    fontSize = 13.5.sp,
                    color = c.tertiaryInk,
                )
                if (handoff.bot != null) {
                    BotMascotAvatar(
                        bot = handoff.bot,
                        store = store,
                        size = 18.dp,
                        working = tool.ok == null,
                    )
                } else {
                    BotMascotAvatar(
                        name = handoff.name,
                        colorName = handoff.colorName,
                        size = 18.dp,
                        working = tool.ok == null,
                    )
                }
                Text(
                    text = handoff.name,
                    fontSize = 13.5.sp,
                    color = c.tertiaryInk,
                    maxLines = 1,
                    overflow = TextOverflow.Ellipsis,
                )
            }
        } else {
            Row(
                modifier = Modifier
                    .clip(CircleShape)
                    .background(c.cardSurface.copy(alpha = 0.78f))
                    .clickable(enabled = hasDetails) { expanded = !expanded }
                    .padding(horizontal = 11.dp, vertical = 5.dp),
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(6.dp),
            ) {
                when (tool.ok) {
                    null -> CircularProgressIndicator(
                        strokeWidth = 1.8.dp,
                        color = c.secondaryInk,
                        modifier = Modifier.size(12.dp),
                    )
                    true -> Icon(
                        imageVector = Icons.Rounded.CheckCircle,
                        contentDescription = null,
                        tint = c.success.copy(alpha = 0.85f),
                        modifier = Modifier.size(14.dp),
                    )
                    false -> Icon(
                        imageVector = Icons.Rounded.Error,
                        contentDescription = null,
                        tint = c.warning,
                        modifier = Modifier.size(14.dp),
                    )
                }
                message.from?.name?.let { speaker ->
                    Text(
                        text = speaker,
                        fontSize = 12.sp,
                        fontWeight = FontWeight.Medium,
                        color = c.secondaryInk,
                    )
                }
                Text(
                    text = tool.displayTitle,
                    fontSize = 12.5.sp,
                    color = c.tertiaryInk,
                    maxLines = 1,
                    overflow = TextOverflow.Ellipsis,
                    modifier = Modifier.weight(1f, fill = false),
                )
                if (hasDetails) {
                    Icon(
                        imageVector = if (expanded) Icons.Rounded.KeyboardArrowUp else Icons.Rounded.KeyboardArrowDown,
                        contentDescription = null,
                        tint = c.tertiaryInk,
                        modifier = Modifier.size(14.dp),
                    )
                }
            }
        }

        AnimatedVisibility(visible = expanded && hasDetails) {
            Column(
                modifier = Modifier
                    .fillMaxWidth()
                    .clip(RoundedCornerShape(14.dp))
                    .background(c.cardSurface)
                    .padding(10.dp),
                verticalArrangement = Arrangement.spacedBy(6.dp),
            ) {
                if (!tool.summary.isNullOrEmpty()) {
                    Text(
                        text = tool.summary,
                        fontSize = 12.sp,
                        fontFamily = FontFamily.Monospace,
                        color = c.primaryInk,
                    )
                }
                if (!tool.input.isNullOrEmpty()) {
                    Text(
                        text = "入参：${tool.input}",
                        fontSize = 11.5.sp,
                        fontFamily = FontFamily.Monospace,
                        color = c.secondaryInk,
                    )
                }
                if (!tool.output.isNullOrEmpty()) {
                    Text(
                        text = "输出：${tool.output.take(600)}",
                        fontSize = 11.5.sp,
                        fontFamily = FontFamily.Monospace,
                        color = c.secondaryInk,
                    )
                }
            }
        }
    }
}

/** 全屏双指缩放图片查看器。 */
@Composable
fun FullscreenImageOverlay(
    store: AppStore,
    path: String,
    onDismiss: () -> Unit,
) {
    var bitmap by remember(path) { mutableStateOf<Bitmap?>(null) }
    var scale by remember { mutableFloatStateOf(1f) }
    var offsetX by remember { mutableFloatStateOf(0f) }
    var offsetY by remember { mutableFloatStateOf(0f) }

    LaunchedEffect(path) {
        bitmap = store.loadBitmap(path)
    }

    Box(
        modifier = Modifier
            .fillMaxSize()
            .background(Color.Black)
            .pointerInput(Unit) {
                detectTransformGestures { _, pan, zoom, _ ->
                    val next = (scale * zoom).coerceIn(1f, 4f)
                    scale = next
                    if (next > 1f) {
                        offsetX += pan.x
                        offsetY += pan.y
                    } else {
                        offsetX = 0f
                        offsetY = 0f
                    }
                }
            },
        contentAlignment = Alignment.Center,
    ) {
        val bmp = bitmap
        if (bmp != null) {
            Image(
                bitmap = bmp.asImageBitmap(),
                contentDescription = null,
                contentScale = ContentScale.Fit,
                modifier = Modifier
                    .fillMaxSize()
                    .graphicsLayer(
                        scaleX = scale,
                        scaleY = scale,
                        translationX = offsetX,
                        translationY = offsetY,
                    ),
            )
        } else {
            CircularProgressIndicator(color = Color.White)
        }

        Box(
            modifier = Modifier
                .align(Alignment.TopStart)
                .statusBarsPadding()
                .padding(16.dp)
                .size(44.dp)
                .clip(CircleShape)
                .background(Color.White.copy(alpha = 0.18f))
                .clickable(onClick = onDismiss),
            contentAlignment = Alignment.Center,
        ) {
            Icon(
                imageVector = Icons.Rounded.Close,
                contentDescription = "关闭预览",
                tint = Color.White,
                modifier = Modifier.size(22.dp),
            )
        }
    }
}
