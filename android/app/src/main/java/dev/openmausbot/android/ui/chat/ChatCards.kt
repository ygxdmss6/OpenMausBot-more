package dev.openmausbot.android.ui.chat

import android.graphics.Bitmap
import androidx.compose.animation.AnimatedContent
import androidx.compose.animation.AnimatedVisibility
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.animation.scaleIn
import androidx.compose.animation.togetherWith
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
import androidx.compose.material.icons.rounded.Check
import androidx.compose.material.icons.rounded.Close
import androidx.compose.material.icons.rounded.ErrorOutline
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
import androidx.compose.runtime.mutableIntStateOf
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
import androidx.compose.ui.hapticfeedback.HapticFeedbackType
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.platform.LocalHapticFeedback
import androidx.compose.ui.text.SpanStyle
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.buildAnnotatedString
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.text.withStyle
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import dev.openmausbot.android.core.models.OptionCardData
import dev.openmausbot.android.core.models.WireBot
import dev.openmausbot.android.core.models.WireGroup
import dev.openmausbot.android.core.models.WireMessage
import dev.openmausbot.android.core.models.WireTool
import dev.openmausbot.android.state.AppStore
import dev.openmausbot.android.ui.components.BotMascotAvatar
import dev.openmausbot.android.ui.theme.LocalGrokColors
import dev.openmausbot.android.ui.theme.grokLiquidInteractive
import kotlinx.coroutines.delay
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
                            .grokLiquidInteractive(enabled = !busy, freeDrag = false) { submit(reqId, "allow", always = false) }
                            .clip(RoundedCornerShape(11.dp))
                            .background(c.accent)
                            .padding(vertical = 9.dp),
                        contentAlignment = Alignment.Center,
                    ) {
                        Text("允许", fontSize = 14.sp, fontWeight = FontWeight.SemiBold, color = Color.White)
                    }
                    if (card.allowSession == true) {
                        Box(
                            modifier = Modifier
                                .grokLiquidInteractive(enabled = !busy, freeDrag = false) { submit(reqId, "allow", always = true) }
                                .clip(RoundedCornerShape(11.dp))
                                .background(c.raisedSurface)
                                .padding(horizontal = 12.dp, vertical = 9.dp),
                            contentAlignment = Alignment.Center,
                        ) {
                            Text("本次会话允许", fontSize = 13.5.sp, fontWeight = FontWeight.Medium, color = c.primaryInk)
                        }
                    }
                    Box(
                        modifier = Modifier
                            .grokLiquidInteractive(enabled = !busy, freeDrag = false) { submit(reqId, "deny", always = false) }
                            .clip(RoundedCornerShape(11.dp))
                            .background(c.danger.copy(alpha = 0.12f))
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
                                .grokLiquidInteractive(enabled = !busy, freeDrag = false, pressScale = 1.04f, maxStretch = 0.16f) {
                                    submit(reqId, "answer", message = opt)
                                }
                                .clip(RoundedCornerShape(11.dp))
                                .background(c.raisedSurface)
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
                                    .grokLiquidInteractive(enabled = canReply, freeDrag = false) {
                                        submit(reqId, "answer", message = answerInput.trim())
                                    }
                                    .clip(RoundedCornerShape(10.dp))
                                    .background(c.accent.copy(alpha = if (canReply) 1f else 0.45f))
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

internal data class HandoffTarget(
    val verb: String,
    val bot: WireBot?,
    val name: String,
    val colorName: String?,
)

/** 跨 Bot 协作识别、系统噪音过滤与电脑版原味中文状态词（与 iOS & 电脑端 1:1 对齐）。 */
internal object ActivityHelpers {
    private val zhHandoffPrefixes = listOf(
        "发消息给", "已发送给", "发送给", "已转交给", "转交给",
        "已交给", "交给", "已通知", "通知", "已告知", "告知",
        "已联系", "联系", "询问", "问了",
    )

    private val noisePrefixes = listOf(
        "notice:", "recovery:", "approved ", "auto-approved", "permission:", "allowlist:",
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

    fun resolveHandoff(message: WireMessage, tool: WireTool, bots: List<WireBot>): HandoffTarget? {
        if (tool.ok == false) return null

        val comm = message.comm
        if (comm != null) {
            val matched = comm.withBotId?.let { id -> bots.firstOrNull { it.id == id } }
                ?: comm.withName?.let { name -> bots.firstOrNull { it.name == name } }
            val resolvedName = matched?.name ?: comm.withName.orEmpty()
            if (resolvedName.isNotEmpty()) {
                val verb = extractZhVerb(tool.name) ?: extractZhVerb(tool.displayTitle) ?: "发消息给"
                return HandoffTarget(verb, matched, resolvedName, comm.withColor)
            }
        }

        val refId = message.threadRef?.botId
        if (refId != null) {
            val matched = bots.firstOrNull { it.id == refId }
            if (matched != null) {
                val verb = extractZhVerb(tool.name) ?: extractZhVerb(tool.displayTitle) ?: "发消息给"
                return HandoffTarget(verb, matched, matched.name, null)
            }
        }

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
            val matched = bots.firstOrNull {
                it.id != message.from?.botId && (haystack.contains(it.name) || haystack.contains(it.id))
            }
            if (matched != null) {
                return HandoffTarget("发消息给", matched, matched.name, null)
            }
        }

        return null
    }

    /** 过滤系统通知、慢启动提醒与自动审批回执噪音（不在聊天流与命令小框内刷屏）。 */
    fun isSystemNoise(tool: WireTool): Boolean {
        val lower = tool.name.trim().lowercase()
        val titleLower = tool.displayTitle.trim().lowercase()
        for (p in noisePrefixes) {
            if (lower.startsWith(p) || titleLower.startsWith(p)) return true
        }
        return false
    }

    /** 清理步骤标题使其像电脑版 NowCard 一样简洁可读。 */
    fun cleanStepLabel(tool: WireTool): String {
        val raw = tool.displayTitle.trim()
        return if (raw.lowercase().startsWith("running ")) {
            "Running " + raw.substring(8)
        } else {
            raw
        }
    }

    /** 1:1 复刻电脑版趣味中文工作状态词，按当前执行阶段智能轮换。 */
    fun friendlyWorkingPhrases(steps: List<WireMessage>, hasLiveText: Boolean): List<String> {
        if (hasLiveText) {
            return listOf("正在撰写回复", "正在整理内容", "马上就好")
        }
        val latest = (steps.lastOrNull()?.tool?.displayTitle ?: steps.lastOrNull()?.tool?.name ?: "").lowercase()
        return when {
            latest.contains("computer") || latest.contains("window") || latest.contains("screen") ||
                latest.contains("click") || latest.contains("browser") ->
                listOf("正在一点点推进", "正在操作屏幕", "正在到处点击", "正在琢磨")
            latest.contains("bash") || latest.contains("shell") || latest.contains("exec") ||
                latest.contains("cmd") || latest.contains("terminal") ->
                listOf("正在运行几条命令", "正在一点点推进", "正在处理", "正在琢磨")
            latest.contains("search") || latest.contains("read") || latest.contains("grep") ||
                latest.contains("find") || latest.contains("fetch") ->
                listOf("正在四处查找", "正在拼凑线索", "正在琢磨", "正在一点点推进")
            latest.contains("edit") || latest.contains("write") || latest.contains("patch") ->
                listOf("正在编写代码", "正在一点点推进", "正在处理", "正在琢磨")
            else ->
                listOf("正在琢磨", "正在仔细思考", "正在一点点推进", "正在处理", "正在拼凑线索")
        }
    }
}

/** 跨 Bot 协作居中清雅一行：`发消息给 [18dp 有机吉祥物] 队友名`（点击展开明细）。 */
@Composable
internal fun HandoffActivityRow(
    store: AppStore,
    tool: WireTool,
    handoff: HandoffTarget,
    modifier: Modifier = Modifier,
) {
    val c = LocalGrokColors.current
    var expanded by remember { mutableStateOf(false) }
    val hasDetails = !tool.summary.isNullOrEmpty() || !tool.input.isNullOrEmpty() || !tool.output.isNullOrEmpty()

    Column(
        modifier = modifier.fillMaxWidth(),
        horizontalAlignment = Alignment.CenterHorizontally,
        verticalArrangement = Arrangement.spacedBy(6.dp),
    ) {
        Row(
            modifier = Modifier
                .grokLiquidInteractive(enabled = hasDetails, freeDrag = false) { expanded = !expanded }
                .clip(CircleShape)
                .padding(horizontal = 12.dp, vertical = 5.dp),
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.spacedBy(6.dp),
        ) {
            Text(text = handoff.verb, fontSize = 13.5.sp, color = c.tertiaryInk)
            if (handoff.bot != null) {
                BotMascotAvatar(bot = handoff.bot, store = store, size = 18.dp, working = tool.ok == null)
            } else {
                BotMascotAvatar(name = handoff.name, colorName = handoff.colorName, size = 18.dp, working = tool.ok == null)
            }
            Text(
                text = handoff.name,
                fontSize = 13.5.sp,
                color = c.tertiaryInk,
                maxLines = 1,
                overflow = TextOverflow.Ellipsis,
            )
        }

        AnimatedVisibility(visible = expanded && hasDetails) {
            ActivityStepDetailBox(tool = tool)
        }
    }
}

/** 历史已完成命令步骤的折叠小框：默认只占清爽一行（`✓ 已执行 N 步操作 ⌄`），点开才展示命令清单。 */
@Composable
internal fun CollapsedActivityRunCard(
    steps: List<WireMessage>,
    thinkingNotes: List<String>,
    leadingPadding: Dp,
    modifier: Modifier = Modifier,
) {
    val c = LocalGrokColors.current
    val haptic = LocalHapticFeedback.current
    var expanded by remember { mutableStateOf(false) }
    var expandedStepId by remember { mutableStateOf<String?>(null) }

    val visibleSteps = remember(steps) {
        steps.filter { msg ->
            val tool = msg.tool
            tool != null && !ActivityHelpers.isSystemNoise(tool)
        }
    }
    if (visibleSteps.isEmpty() && thinkingNotes.isEmpty()) return

    val hasFailure = remember(visibleSteps) { visibleSteps.any { it.tool?.ok == false } }
    val title = when {
        visibleSteps.isNotEmpty() -> if (visibleSteps.size == 1) "已执行 1 步操作" else "已执行 ${visibleSteps.size} 步操作"
        else -> "查看思考过程"
    }

    Column(
        modifier = modifier
            .fillMaxWidth()
            .padding(start = leadingPadding),
        verticalArrangement = Arrangement.spacedBy(6.dp),
    ) {
        Row(
            modifier = Modifier
                .grokLiquidInteractive(freeDrag = false) {
                    haptic.performHapticFeedback(HapticFeedbackType.TextHandleMove)
                    expanded = !expanded
                }
                .clip(CircleShape)
                .background(if (expanded) c.cardSurface else c.cardSurface.copy(alpha = 0.65f))
                .padding(horizontal = 11.dp, vertical = 5.dp),
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.spacedBy(6.dp),
        ) {
            Icon(
                imageVector = if (hasFailure) Icons.Rounded.ErrorOutline else Icons.Rounded.Check,
                contentDescription = null,
                tint = if (hasFailure) c.warning else c.tertiaryInk,
                modifier = Modifier.size(13.dp),
            )
            Text(
                text = title,
                fontSize = 13.sp,
                color = c.tertiaryInk,
                maxLines = 1,
            )
            Icon(
                imageVector = if (expanded) Icons.Rounded.KeyboardArrowUp else Icons.Rounded.KeyboardArrowDown,
                contentDescription = null,
                tint = c.tertiaryInk,
                modifier = Modifier.size(14.dp),
            )
        }

        AnimatedVisibility(visible = expanded) {
            ActivityStepsCard(
                steps = visibleSteps,
                thinkingNotes = thinkingNotes,
                expandedStepId = expandedStepId,
                onToggleStep = { id -> expandedStepId = if (expandedStepId == id) null else id },
            )
        }
    }
}

/** 1:1 复刻电脑版工作中状态小框：旋转打转的小 Bot 吉祥物 + 趣味中文状态词（`正在琢磨 ⌄` / `正在一点点推进 ⌄`），点击小框展开实时命令清单。 */
@Composable
internal fun LiveWorkingActivityBox(
    store: AppStore,
    group: WireGroup?,
    bot: WireBot?,
    groupMembers: List<WireBot>,
    workers: List<WireBot>,
    liveSteps: List<WireMessage>,
    liveThinking: List<String>,
    hasLiveStreamingText: Boolean,
    leadingPadding: Dp,
    modifier: Modifier = Modifier,
) {
    val c = LocalGrokColors.current
    val haptic = LocalHapticFeedback.current
    var expanded by remember { mutableStateOf(false) }
    var expandedStepId by remember { mutableStateOf<String?>(null) }
    var tick by remember { mutableIntStateOf(0) }

    LaunchedEffect(Unit) {
        while (true) {
            delay(2200L)
            tick++
        }
    }

    val visibleSteps = remember(liveSteps) {
        liveSteps.filter { msg ->
            val tool = msg.tool
            tool != null && !ActivityHelpers.isSystemNoise(tool)
        }
    }
    val canExpand = visibleSteps.isNotEmpty() || liveThinking.isNotEmpty()
    val phrases = remember(visibleSteps, hasLiveStreamingText) {
        ActivityHelpers.friendlyWorkingPhrases(visibleSteps, hasLiveStreamingText)
    }
    val currentPhrase = phrases[(tick / 2) % phrases.size]
    val activeBot = if (workers.isNotEmpty()) {
        workers[tick % workers.size]
    } else {
        bot ?: groupMembers.firstOrNull()
    }

    val nameInk = c.primaryInk.copy(alpha = 0.84f)
    val mutedInk = c.tertiaryInk
    val statusText = remember(group, workers, currentPhrase, nameInk, mutedInk) {
        buildAnnotatedString {
            if (group == null || workers.size <= 1) {
                if (group != null && workers.size == 1) {
                    withStyle(SpanStyle(color = nameInk)) { append(workers[0].name) }
                    withStyle(SpanStyle(color = mutedInk)) { append(" · $currentPhrase") }
                } else {
                    withStyle(SpanStyle(color = mutedInk)) { append(currentPhrase) }
                }
            } else if (workers.size == 2) {
                withStyle(SpanStyle(color = nameInk)) { append("${workers[0].name}, ${workers[1].name}") }
                withStyle(SpanStyle(color = mutedInk)) { append(" · $currentPhrase") }
            } else {
                val rest = workers.size - 2
                withStyle(SpanStyle(color = nameInk)) { append("${workers[0].name}, ${workers[1].name} 和 ") }
                withStyle(SpanStyle(color = mutedInk)) { append("另外 $rest 个 · $currentPhrase") }
            }
        }
    }

    Column(
        modifier = modifier
            .fillMaxWidth()
            .padding(start = leadingPadding),
        verticalArrangement = Arrangement.spacedBy(8.dp),
    ) {
        Row(
            modifier = Modifier
                .grokLiquidInteractive(enabled = canExpand, freeDrag = false) {
                    haptic.performHapticFeedback(HapticFeedbackType.TextHandleMove)
                    expanded = !expanded
                }
                .clip(CircleShape)
                .background(if (expanded) c.cardSurface else Color.Transparent)
                .padding(horizontal = if (expanded) 12.dp else 6.dp, vertical = 6.dp),
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.spacedBy(8.dp),
        ) {
            if (activeBot != null) {
                AnimatedContent(
                    targetState = activeBot,
                    contentKey = { it.id },
                    transitionSpec = { (fadeIn() + scaleIn(initialScale = 0.82f)) togetherWith fadeOut() },
                    label = "liveWorkingMascot",
                ) { current ->
                    BotMascotAvatar(
                        bot = current,
                        store = store,
                        size = 22.dp,
                        working = true,
                    )
                }
            } else {
                CircularProgressIndicator(strokeWidth = 2.dp, color = c.secondaryInk, modifier = Modifier.size(16.dp))
            }

            Text(
                text = statusText,
                fontSize = 14.sp,
                maxLines = 1,
                overflow = TextOverflow.Ellipsis,
                modifier = Modifier.weight(1f, fill = false),
            )

            if (canExpand) {
                Icon(
                    imageVector = if (expanded) Icons.Rounded.KeyboardArrowUp else Icons.Rounded.KeyboardArrowDown,
                    contentDescription = if (expanded) "收起命令" else "展开命令",
                    tint = c.tertiaryInk,
                    modifier = Modifier.size(15.dp),
                )
            }
        }

        AnimatedVisibility(visible = expanded && canExpand) {
            ActivityStepsCard(
                steps = visibleSteps,
                thinkingNotes = liveThinking,
                expandedStepId = expandedStepId,
                onToggleStep = { id -> expandedStepId = if (expandedStepId == id) null else id },
            )
        }
    }
}

/** 展开后的极简命令与思考清单卡片（1:1 对齐电脑版图 2 `NowCard`）。 */
@Composable
private fun ActivityStepsCard(
    steps: List<WireMessage>,
    thinkingNotes: List<String>,
    expandedStepId: String?,
    onToggleStep: (String) -> Unit,
) {
    val c = LocalGrokColors.current
    var showAllSteps by remember { mutableStateOf(false) }
    val displayedSteps = remember(steps, showAllSteps) {
        if (showAllSteps || steps.size <= 8) steps else steps.takeLast(6)
    }

    Column(
        modifier = Modifier
            .fillMaxWidth()
            .clip(RoundedCornerShape(14.dp))
            .background(c.cardSurface.copy(alpha = 0.76f))
            .border(0.6.dp, c.hairline, RoundedCornerShape(14.dp))
            .padding(horizontal = 13.dp, vertical = 11.dp),
        verticalArrangement = Arrangement.spacedBy(7.dp),
    ) {
        if (!showAllSteps && steps.size > 8) {
            Text(
                text = "展开更早的 ${steps.size - displayedSteps.size} 步操作",
                fontSize = 12.sp,
                fontWeight = FontWeight.Medium,
                color = c.tertiaryInk,
                modifier = Modifier
                    .grokLiquidInteractive(freeDrag = false) { showAllSteps = true }
                    .padding(bottom = 2.dp),
            )
        }

        for (msg in displayedSteps) {
            val tool = msg.tool ?: continue
            val hasDetail = !tool.summary.isNullOrEmpty() || !tool.input.isNullOrEmpty() || !tool.output.isNullOrEmpty()
            val isOpen = expandedStepId == msg.id

            Column(verticalArrangement = Arrangement.spacedBy(4.dp)) {
                Row(
                    modifier = Modifier
                        .fillMaxWidth()
                        .grokLiquidInteractive(enabled = hasDetail, freeDrag = false, pressScale = 1.03f, maxStretch = 0.14f) {
                            onToggleStep(msg.id)
                        }
                        .padding(vertical = 1.dp),
                    verticalAlignment = Alignment.CenterVertically,
                    horizontalArrangement = Arrangement.spacedBy(8.dp),
                ) {
                    val mark = when (tool.ok) {
                        null -> "●"
                        true -> "✓"
                        false -> "✕"
                    }
                    val markTint = when (tool.ok) {
                        null -> c.accent
                        true -> c.tertiaryInk
                        false -> c.warning
                    }
                    Text(
                        text = mark,
                        fontSize = 11.sp,
                        fontWeight = FontWeight.SemiBold,
                        color = markTint,
                        modifier = Modifier.width(12.dp),
                    )
                    Text(
                        text = ActivityHelpers.cleanStepLabel(tool),
                        fontSize = 13.sp,
                        color = if (tool.ok == null) c.primaryInk else c.secondaryInk,
                        maxLines = 1,
                        overflow = TextOverflow.Ellipsis,
                        modifier = Modifier.weight(1f),
                    )
                    if (hasDetail) {
                        Icon(
                            imageVector = if (isOpen) Icons.Rounded.KeyboardArrowUp else Icons.Rounded.KeyboardArrowDown,
                            contentDescription = null,
                            tint = c.tertiaryInk,
                            modifier = Modifier.size(13.dp),
                        )
                    }
                }

                AnimatedVisibility(visible = isOpen && hasDetail) {
                    Box(modifier = Modifier.padding(start = 20.dp)) {
                        ActivityStepDetailBox(tool = tool)
                    }
                }
            }
        }

        val lastThought = thinkingNotes.lastOrNull()
        if (!lastThought.isNullOrEmpty()) {
            Text(
                text = lastThought,
                fontSize = 12.sp,
                fontFamily = FontFamily.Monospace,
                color = c.secondaryInk,
                maxLines = 4,
                overflow = TextOverflow.Ellipsis,
                modifier = Modifier
                    .fillMaxWidth()
                    .clip(RoundedCornerShape(8.dp))
                    .background(c.raisedSurface.copy(alpha = 0.65f))
                    .padding(horizontal = 9.dp, vertical = 6.dp),
            )
        }
    }
}

@Composable
private fun ActivityStepDetailBox(tool: WireTool) {
    val c = LocalGrokColors.current
    val summary = tool.summary
    val input = tool.input
    val output = tool.output
    Column(
        modifier = Modifier
            .fillMaxWidth()
            .clip(RoundedCornerShape(10.dp))
            .background(c.raisedSurface.copy(alpha = 0.78f))
            .padding(9.dp),
        verticalArrangement = Arrangement.spacedBy(5.dp),
    ) {
        if (!summary.isNullOrEmpty()) {
            Text(
                text = summary,
                fontSize = 11.5.sp,
                fontFamily = FontFamily.Monospace,
                color = c.primaryInk,
            )
        }
        if (!input.isNullOrEmpty()) {
            Text(
                text = "入参：$input",
                fontSize = 11.sp,
                fontFamily = FontFamily.Monospace,
                color = c.secondaryInk,
            )
        }
        if (!output.isNullOrEmpty()) {
            Text(
                text = "输出：${output.take(600)}",
                fontSize = 11.sp,
                fontFamily = FontFamily.Monospace,
                color = c.secondaryInk,
            )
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
                .grokLiquidInteractive(freeDrag = true, pressScale = 1.10f, maxStretch = 0.30f, maxShiftDp = 11f, onClick = onDismiss)
                .clip(CircleShape)
                .background(Color.White.copy(alpha = 0.18f)),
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
