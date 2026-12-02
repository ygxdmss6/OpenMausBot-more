package dev.openmausbot.android.ui.sheets

import android.graphics.Bitmap
import android.graphics.BitmapFactory
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.PickVisualMediaRequest
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.imePadding
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.BasicTextField
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.rounded.Bolt
import androidx.compose.material.icons.rounded.Check
import androidx.compose.material.icons.rounded.ChevronRight
import androidx.compose.material.icons.rounded.Close
import androidx.compose.material.icons.rounded.Delete
import androidx.compose.material.icons.rounded.DesktopWindows
import androidx.compose.material.icons.rounded.Tune
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.Icon
import androidx.compose.material3.ModalBottomSheet
import androidx.compose.material3.Text
import androidx.compose.material3.rememberModalBottomSheetState
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.SolidColor
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import dev.openmausbot.android.core.models.GroupDefaultResponder
import dev.openmausbot.android.core.network.GroupPatchPayload
import dev.openmausbot.android.state.AppAppearance
import dev.openmausbot.android.state.AppStore
import dev.openmausbot.android.state.ConnectionState
import dev.openmausbot.android.ui.components.BotMascotAvatar
import dev.openmausbot.android.ui.components.RoomAvatar
import dev.openmausbot.android.ui.theme.LocalGrokColors
import dev.openmausbot.android.ui.theme.grokFloatingGlass
import dev.openmausbot.android.ui.theme.grokLiquidInteractive
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import java.io.ByteArrayOutputStream

/** 群聊设置页：编辑群名/简介/公告、上传或清除自定义群头像、切默认回复策略、点成员换模型或静音暂停、切换群话题。 */
@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun RoomSettingsSheet(
    store: AppStore,
    groupId: String,
    onDismiss: () -> Unit,
    onOpenBotModel: (String) -> Unit,
    onOpenBotComputer: (String) -> Unit,
) {
    val c = LocalGrokColors.current
    val context = LocalContext.current
    val scope = rememberCoroutineScope()
    val sheetState = rememberModalBottomSheetState(skipPartiallyExpanded = true)
    val group = store.groups.firstOrNull { it.id == groupId } ?: return
    val botMap = remember(store.bots) { store.bots.associateBy { it.id } }
    val members = remember(group.memberIds, botMap) { group.memberIds.mapNotNull { botMap[it] } }

    var name by remember(group.id) { mutableStateOf(group.name) }
    var description by remember(group.id) { mutableStateOf(group.description.orEmpty()) }
    var bulletin by remember(group.id) { mutableStateOf(group.bulletin.orEmpty()) }
    var responderKind by remember(group.id) { mutableStateOf(group.defaultResponder.kind) }
    var saving by remember { mutableStateOf(false) }
    var uploadingAvatar by remember { mutableStateOf(false) }
    var errorMsg by remember { mutableStateOf<String?>(null) }

    val avatarPicker = rememberLauncherForActivityResult(ActivityResultContracts.PickVisualMedia()) { uri ->
        if (uri == null) return@rememberLauncherForActivityResult
        scope.launch {
            uploadingAvatar = true
            errorMsg = null
            try {
                val bytes = withContext(Dispatchers.IO) {
                    context.contentResolver.openInputStream(uri)?.use { input ->
                        val raw = input.readBytes()
                        val bmp = BitmapFactory.decodeByteArray(raw, 0, raw.size)
                        if (bmp != null) {
                            val baos = ByteArrayOutputStream()
                            bmp.compress(Bitmap.CompressFormat.JPEG, 82, baos)
                            baos.toByteArray()
                        } else raw
                    }
                } ?: throw IllegalStateException("读取图片失败")
                val uploaded = store.uploadImageBytes(bytes, "image/jpeg")
                store.updateGroup(group.id, GroupPatchPayload(avatarUrl = uploaded.attachmentUrlPath))
            } catch (e: Throwable) {
                errorMsg = e.localizedMessage ?: "头像上传失败"
            } finally {
                uploadingAvatar = false
            }
        }
    }

    ModalBottomSheet(
        onDismissRequest = onDismiss,
        sheetState = sheetState,
        containerColor = c.appBackground,
        dragHandle = null,
    ) {
        Column(
            modifier = Modifier
                .fillMaxWidth()
                .navigationBarsPadding()
                .imePadding()
                .verticalScroll(rememberScrollState())
                .padding(horizontal = 20.dp, vertical = 14.dp),
            verticalArrangement = Arrangement.spacedBy(14.dp),
        ) {
            Row(modifier = Modifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically) {
                Box(
                    modifier = Modifier
                        .size(36.dp)
                        .grokLiquidInteractive(freeDrag = true, pressScale = 1.09f, maxStretch = 0.30f, maxShiftDp = 11f, onClick = onDismiss)
                        .grokFloatingGlass(CircleShape, elevation = 5.dp),
                    contentAlignment = Alignment.Center,
                ) {
                    Icon(Icons.Rounded.Close, contentDescription = "关闭", tint = c.primaryInk, modifier = Modifier.size(18.dp))
                }
                Spacer(modifier = Modifier.weight(1f))
                Text("群聊设置", fontSize = 17.sp, fontWeight = FontWeight.SemiBold, color = c.primaryInk)
                Spacer(modifier = Modifier.weight(1f))
                Text(
                    text = if (saving) "保存中" else "保存",
                    fontSize = 14.sp,
                    fontWeight = FontWeight.SemiBold,
                    color = c.accent,
                    modifier = Modifier
                        .grokLiquidInteractive(enabled = !saving && name.trim().isNotEmpty(), freeDrag = true, pressScale = 1.08f, maxStretch = 0.28f) {
                            saving = true
                            errorMsg = null
                            scope.launch {
                                try {
                                    val resp = when (responderKind) {
                                        "mentions" -> GroupDefaultResponder.MENTIONS
                                        else -> GroupDefaultResponder.EVERYONE
                                    }
                                    store.updateGroup(
                                        group.id,
                                        GroupPatchPayload(
                                            name = name.trim(),
                                            description = description,
                                            bulletin = bulletin,
                                            defaultResponder = resp,
                                        ),
                                    )
                                    onDismiss()
                                } catch (e: Throwable) {
                                    errorMsg = e.localizedMessage
                                } finally {
                                    saving = false
                                }
                            }
                        }
                        .clip(CircleShape)
                        .background(c.accent.copy(alpha = 0.12f))
                        .padding(horizontal = 13.dp, vertical = 6.dp),
                )
            }

            // 群头像与自定义上传/恢复默认
            Row(
                modifier = Modifier
                    .fillMaxWidth()
                    .clip(RoundedCornerShape(16.dp))
                    .background(c.cardSurface)
                    .padding(14.dp),
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(14.dp),
            ) {
                RoomAvatar(group, members, store, size = 56.dp)
                Column(modifier = Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(4.dp)) {
                    Text("群聊头像", fontSize = 15.sp, fontWeight = FontWeight.SemiBold, color = c.primaryInk)
                    Text("未上传时自动聚拢展示前 6 位成员", fontSize = 12.sp, color = c.secondaryInk)
                    Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                        Text(
                            text = if (uploadingAvatar) "上传中…" else "上传自定义头像",
                            fontSize = 12.5.sp,
                            fontWeight = FontWeight.SemiBold,
                            color = Color.White,
                            modifier = Modifier
                                .grokLiquidInteractive(enabled = !uploadingAvatar, freeDrag = false) {
                                    avatarPicker.launch(PickVisualMediaRequest(ActivityResultContracts.PickVisualMedia.ImageOnly))
                                }
                                .clip(CircleShape)
                                .background(c.accent)
                                .padding(horizontal = 10.dp, vertical = 5.dp),
                        )
                        if (!group.avatarUrl.isNullOrEmpty()) {
                            Text(
                                text = "恢复成员集合",
                                fontSize = 12.5.sp,
                                color = c.secondaryInk,
                                modifier = Modifier
                                    .grokLiquidInteractive(freeDrag = false) {
                                        scope.launch {
                                            runCatching { store.updateGroup(group.id, GroupPatchPayload(clearAvatarUrl = true)) }
                                        }
                                    }
                                    .clip(CircleShape)
                                    .background(c.raisedSurface)
                                    .padding(horizontal = 10.dp, vertical = 5.dp),
                            )
                        }
                    }
                }
            }

            SettingsInputBox(label = "群名称", value = name, onValueChange = { name = it }, singleLine = true)
            SettingsInputBox(label = "简介", value = description, onValueChange = { description = it }, singleLine = false)
            SettingsInputBox(label = "群公告（Bulletin）", value = bulletin, onValueChange = { bulletin = it }, singleLine = false)

            Text("默认回复策略", fontSize = 13.sp, fontWeight = FontWeight.SemiBold, color = c.secondaryInk)
            Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                listOf("everyone" to "所有成员并行回复", "mentions" to "仅被 @ 成员回复").forEach { (k, label) ->
                    val sel = responderKind == k
                    Text(
                        text = label,
                        fontSize = 13.sp,
                        fontWeight = if (sel) FontWeight.SemiBold else FontWeight.Medium,
                        color = if (sel) Color.White else c.primaryInk,
                        modifier = Modifier
                            .grokLiquidInteractive(freeDrag = false) { responderKind = k }
                            .clip(CircleShape)
                            .background(if (sel) c.accent else c.cardSurface)
                            .padding(horizontal = 13.dp, vertical = 8.dp),
                    )
                }
            }

            // 成员列表（点成员直接切换模型，右侧支持云电脑位置管理与 Hold 暂停）
            Text("群成员（${members.size} 位，点成员可换模型）", fontSize = 13.sp, fontWeight = FontWeight.SemiBold, color = c.secondaryInk)
            Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
                for (m in members) {
                    val held = group.holds?.containsKey(m.id) == true
                    Row(
                        modifier = Modifier
                            .fillMaxWidth()
                            .grokLiquidInteractive(freeDrag = false, pressScale = 1.025f, maxStretch = 0.12f, maxShiftDp = 4f) {
                                onOpenBotModel(m.id)
                            }
                            .clip(RoundedCornerShape(14.dp))
                            .background(c.cardSurface)
                            .padding(horizontal = 12.dp, vertical = 10.dp),
                        verticalAlignment = Alignment.CenterVertically,
                        horizontalArrangement = Arrangement.spacedBy(8.dp),
                    ) {
                        BotMascotAvatar(bot = m, store = store, size = 34.dp, working = m.isWorking)
                        Column(modifier = Modifier.weight(1f)) {
                            Text(m.name, fontSize = 15.sp, fontWeight = FontWeight.SemiBold, color = c.primaryInk, maxLines = 1, overflow = TextOverflow.Ellipsis)
                            Text(store.displayModelBadge(m), fontSize = 12.sp, color = c.secondaryInk, maxLines = 1, overflow = TextOverflow.Ellipsis)
                        }
                        Row(
                            modifier = Modifier
                                .grokLiquidInteractive(freeDrag = false, pressScale = 1.07f, maxStretch = 0.24f) {
                                    onOpenBotComputer(m.id)
                                }
                                .clip(CircleShape)
                                .background(c.raisedSurface)
                                .padding(horizontal = 8.dp, vertical = 5.dp),
                            verticalAlignment = Alignment.CenterVertically,
                            horizontalArrangement = Arrangement.spacedBy(4.dp),
                        ) {
                            Icon(
                                imageVector = Icons.Rounded.DesktopWindows,
                                contentDescription = "屏幕与云电脑",
                                tint = c.secondaryInk,
                                modifier = Modifier.size(13.dp),
                            )
                            Text(
                                text = store.computerPlaceShortLabel(m),
                                fontSize = 11.5.sp,
                                fontWeight = FontWeight.Medium,
                                color = c.secondaryInk,
                                maxLines = 1,
                            )
                        }
                        Icon(Icons.Rounded.Tune, contentDescription = "切换模型", tint = c.tertiaryInk, modifier = Modifier.size(17.dp))
                        Text(
                            text = if (held) "恢复" else "暂停",
                            fontSize = 12.sp,
                            fontWeight = FontWeight.Medium,
                            color = if (held) c.accent else c.secondaryInk,
                            modifier = Modifier
                                .grokLiquidInteractive(freeDrag = false, pressScale = 1.07f, maxStretch = 0.24f) {
                                    scope.launch { store.setGroupHold(group.id, m.id, !held) }
                                }
                                .clip(CircleShape)
                                .background(if (held) c.accent.copy(alpha = 0.14f) else c.raisedSurface)
                                .padding(horizontal = 9.dp, vertical = 5.dp),
                        )
                    }
                }
            }

            // 群话题切换
            val tasks = group.tasks.orEmpty().filter { it.archivedAt == null }
            if (tasks.size > 1) {
                Text("切换群话题", fontSize = 13.sp, fontWeight = FontWeight.SemiBold, color = c.secondaryInk)
                Column(verticalArrangement = Arrangement.spacedBy(6.dp)) {
                    for (t in tasks) {
                        val active = t.threadId == group.threadId
                        Row(
                            modifier = Modifier
                                .fillMaxWidth()
                                .grokLiquidInteractive(freeDrag = false, pressScale = 1.03f, maxStretch = 0.14f) {
                                    scope.launch {
                                        store.switchGroupTask(group.id, t.threadId)
                                        onDismiss()
                                    }
                                }
                                .clip(RoundedCornerShape(12.dp))
                                .background(if (active) c.accent.copy(alpha = 0.12f) else c.cardSurface)
                                .padding(horizontal = 12.dp, vertical = 10.dp),
                            verticalAlignment = Alignment.CenterVertically,
                        ) {
                            Text(
                                text = t.title.ifBlank { "主话题" },
                                fontSize = 14.sp,
                                fontWeight = if (active) FontWeight.SemiBold else FontWeight.Normal,
                                color = c.primaryInk,
                                modifier = Modifier.weight(1f),
                            )
                            if (active) Icon(Icons.Rounded.Check, contentDescription = null, tint = c.accent, modifier = Modifier.size(18.dp))
                        }
                    }
                }
            }

            if (!errorMsg.isNullOrEmpty()) Text(errorMsg!!, fontSize = 13.sp, color = c.danger)
        }
    }
}

/** 全局设置页：外观主题、云电脑与工作位置总览、局域网高速直连线路管理、实时 RTT、一键全员提速、缓存与退出登录。 */
@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun AppSettingsSheet(
    store: AppStore,
    onDismiss: () -> Unit,
    onOpenBotComputer: (String?, ComputerSheetTab) -> Unit,
) {
    val c = LocalGrokColors.current
    val scope = rememberCoroutineScope()
    val sheetState = rememberModalBottomSheetState(skipPartiallyExpanded = true)

    var lanInput by remember { mutableStateOf("") }
    var statusTip by remember { mutableStateOf<String?>(null) }
    var speedingUp by remember { mutableStateOf(false) }

    ModalBottomSheet(
        onDismissRequest = onDismiss,
        sheetState = sheetState,
        containerColor = c.appBackground,
        dragHandle = null,
    ) {
        Column(
            modifier = Modifier
                .fillMaxWidth()
                .navigationBarsPadding()
                .imePadding()
                .verticalScroll(rememberScrollState())
                .padding(horizontal = 20.dp, vertical = 14.dp),
            verticalArrangement = Arrangement.spacedBy(16.dp),
        ) {
            Row(modifier = Modifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically) {
                Box(
                    modifier = Modifier
                        .size(36.dp)
                        .grokLiquidInteractive(freeDrag = true, pressScale = 1.09f, maxStretch = 0.30f, maxShiftDp = 11f, onClick = onDismiss)
                        .grokFloatingGlass(CircleShape, elevation = 5.dp),
                    contentAlignment = Alignment.Center,
                ) {
                    Icon(Icons.Rounded.Close, contentDescription = "关闭", tint = c.primaryInk, modifier = Modifier.size(18.dp))
                }
                Spacer(modifier = Modifier.weight(1f))
                Text("设置与连接", fontSize = 17.sp, fontWeight = FontWeight.SemiBold, color = c.primaryInk)
                Spacer(modifier = Modifier.weight(1f))
                Spacer(modifier = Modifier.size(36.dp))
            }

            // 当前连接状态 + 实时 RTT
            Column(
                modifier = Modifier
                    .fillMaxWidth()
                    .clip(RoundedCornerShape(16.dp))
                    .background(c.cardSurface)
                    .padding(14.dp),
                verticalArrangement = Arrangement.spacedBy(6.dp),
            ) {
                Row(verticalAlignment = Alignment.CenterVertically) {
                    val connLabel = when (val st = store.connectionState) {
                        is ConnectionState.Connected -> "已连接"
                        is ConnectionState.Connecting -> "连接中…"
                        is ConnectionState.Reconnecting -> st.reason ?: "重连中…"
                        is ConnectionState.Disconnected -> "未连接"
                    }
                    Text(
                        text = store.activeProfile?.name ?: "OpenMausBot",
                        fontSize = 16.sp,
                        fontWeight = FontWeight.SemiBold,
                        color = c.primaryInk,
                        modifier = Modifier.weight(1f),
                    )
                    val rttText = store.activeEndpointRttMs?.let { " · ${it}ms" }.orEmpty()
                    Text(
                        text = "$connLabel$rttText",
                        fontSize = 12.5.sp,
                        fontWeight = FontWeight.Medium,
                        color = if (store.connectionState is ConnectionState.Connected) c.success else c.warning,
                    )
                }
                store.activeEndpointUrl?.let { url ->
                    Text("当前线路：$url", fontSize = 12.5.sp, color = c.secondaryInk)
                }
            }

            // 云电脑与 Bot 工作位置总览入口
            Row(
                modifier = Modifier
                    .fillMaxWidth()
                    .grokLiquidInteractive(freeDrag = false, pressScale = 1.035f, maxStretch = 0.14f, maxShiftDp = 5f) {
                        onOpenBotComputer(store.heroBot?.id, ComputerSheetTab.FLEET)
                    }
                    .clip(RoundedCornerShape(16.dp))
                    .background(c.cardSurface)
                    .padding(14.dp),
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(12.dp),
            ) {
                Box(
                    modifier = Modifier
                        .size(36.dp)
                        .clip(RoundedCornerShape(10.dp))
                        .background(c.accent.copy(alpha = 0.14f)),
                    contentAlignment = Alignment.Center,
                ) {
                    Icon(
                        imageVector = Icons.Rounded.DesktopWindows,
                        contentDescription = null,
                        tint = c.accent,
                        modifier = Modifier.size(20.dp),
                    )
                }
                Column(modifier = Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(2.dp)) {
                    Text("云电脑与 Bot 工作位置", fontSize = 15.sp, fontWeight = FontWeight.SemiBold, color = c.primaryInk)
                    Text(
                        text = "实时查看屏幕、切换这台 Mac / 云端桌面 / 私有桌面与休眠省费（共 ${store.bots.size} 位 Bot）",
                        fontSize = 12.sp,
                        color = c.secondaryInk,
                    )
                }
                Icon(
                    imageVector = Icons.Rounded.ChevronRight,
                    contentDescription = null,
                    tint = c.tertiaryInk,
                    modifier = Modifier.size(20.dp),
                )
            }

            // 局域网高速直连线路管理
            Column(
                modifier = Modifier
                    .fillMaxWidth()
                    .clip(RoundedCornerShape(16.dp))
                    .background(c.cardSurface)
                    .padding(14.dp),
                verticalArrangement = Arrangement.spacedBy(10.dp),
            ) {
                Text("局域网高速直连（毫秒级回话）", fontSize = 14.5.sp, fontWeight = FontWeight.SemiBold, color = c.primaryInk)
                Text("填入电脑局域网地址（如 192.168.x.x:8799），在家/寝室自动毫秒直连，出门自动切回公网。", fontSize = 12.5.sp, color = c.secondaryInk)
                Row(
                    horizontalArrangement = Arrangement.spacedBy(8.dp),
                    verticalAlignment = Alignment.CenterVertically,
                ) {
                    Box(
                        modifier = Modifier
                            .weight(1f)
                            .clip(RoundedCornerShape(10.dp))
                            .background(c.raisedSurface)
                            .padding(horizontal = 10.dp, vertical = 10.dp),
                    ) {
                        if (lanInput.isEmpty()) Text("例如：192.168.1.20:8799", fontSize = 14.sp, color = c.tertiaryInk)
                        BasicTextField(
                            value = lanInput,
                            onValueChange = { lanInput = it },
                            singleLine = true,
                            textStyle = TextStyle(color = c.primaryInk, fontSize = 14.sp),
                            cursorBrush = SolidColor(c.accent),
                            modifier = Modifier.fillMaxWidth(),
                        )
                    }
                    Text(
                        text = "添加测速",
                        fontSize = 13.sp,
                        fontWeight = FontWeight.SemiBold,
                        color = Color.White,
                        modifier = Modifier
                            .grokLiquidInteractive(enabled = lanInput.isNotBlank(), freeDrag = false) {
                                val target = lanInput.trim()
                                scope.launch {
                                    try {
                                        store.addFallbackEndpoint(target)
                                        lanInput = ""
                                        statusTip = "已添加并完成并发竞速选路"
                                    } catch (e: Throwable) {
                                        statusTip = e.localizedMessage
                                    }
                                }
                            }
                            .clip(RoundedCornerShape(10.dp))
                            .background(c.accent)
                            .padding(horizontal = 12.dp, vertical = 10.dp),
                    )
                }

                store.activeProfile?.fallbackURLs.orEmpty().forEach { fb ->
                    Row(verticalAlignment = Alignment.CenterVertically) {
                        Text(fb, fontSize = 12.5.sp, color = c.secondaryInk, modifier = Modifier.weight(1f))
                        Icon(
                            imageVector = Icons.Rounded.Delete,
                            contentDescription = "删除备用线路",
                            tint = c.tertiaryInk,
                            modifier = Modifier
                                .size(22.dp)
                                .grokLiquidInteractive(freeDrag = false, pressScale = 1.10f, maxStretch = 0.24f) {
                                    store.removeFallbackEndpoint(fb)
                                }
                                .padding(2.dp),
                        )
                    }
                }

                Text(
                    text = "重新并发竞速选最快线路",
                    fontSize = 13.sp,
                    fontWeight = FontWeight.SemiBold,
                    color = c.accent,
                    modifier = Modifier
                        .grokLiquidInteractive(freeDrag = false) {
                            scope.launch {
                                store.reselectFastestEndpoint()
                                statusTip = "已完成全线路测速切换"
                            }
                        }
                        .padding(vertical = 2.dp),
                )
            }

            // 一键全员提速
            Column(
                modifier = Modifier
                    .fillMaxWidth()
                    .clip(RoundedCornerShape(16.dp))
                    .background(c.accent.copy(alpha = 0.09f))
                    .padding(14.dp),
                verticalArrangement = Arrangement.spacedBy(10.dp),
            ) {
                Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                    Icon(Icons.Rounded.Bolt, contentDescription = null, tint = c.accent, modifier = Modifier.size(20.dp))
                    Text("一键全员提速", fontSize = 15.sp, fontWeight = FontWeight.SemiBold, color = c.primaryInk)
                }
                Text("将全部 Bot 批量切至高速通道并降低思考深度，大幅缩短首字等待时间。", fontSize = 12.5.sp, color = c.secondaryInk)
                Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                    listOf("medium" to "全员均衡提速", "low" to "全员极速秒回").forEach { (lvl, label) ->
                        Box(
                            modifier = Modifier
                                .weight(1f)
                                .grokLiquidInteractive(enabled = !speedingUp, freeDrag = false) {
                                    speedingUp = true
                                    scope.launch {
                                        val changed = store.applyFastSpeedToAllBots(lvl)
                                        speedingUp = false
                                        statusTip = if (changed > 0) "已为 $changed 个 Bot 切换加速配置" else "所有 Bot 已处于最佳加速档"
                                    }
                                }
                                .clip(CircleShape)
                                .background(c.accent)
                                .padding(vertical = 9.dp),
                            contentAlignment = Alignment.Center,
                        ) {
                            Text(label, fontSize = 13.5.sp, fontWeight = FontWeight.SemiBold, color = Color.White)
                        }
                    }
                }
            }

            // 外观切换
            Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
                Text("外观主题", fontSize = 13.sp, fontWeight = FontWeight.SemiBold, color = c.secondaryInk)
                Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                    for (mode in AppAppearance.entries) {
                        val sel = store.appearance == mode
                        Text(
                            text = mode.label,
                            fontSize = 13.sp,
                            fontWeight = if (sel) FontWeight.SemiBold else FontWeight.Medium,
                            color = if (sel) Color.White else c.primaryInk,
                            modifier = Modifier
                                .grokLiquidInteractive(freeDrag = false) { store.updateAppearance(mode) }
                                .clip(CircleShape)
                                .background(if (sel) c.accent else c.cardSurface)
                                .padding(horizontal = 12.dp, vertical = 8.dp),
                        )
                    }
                }
            }

            if (!statusTip.isNullOrEmpty()) {
                Text(statusTip!!, fontSize = 13.sp, color = c.accent)
            }

            // 缓存与退出
            Row(horizontalArrangement = Arrangement.spacedBy(10.dp)) {
                Box(
                    modifier = Modifier
                        .weight(1f)
                        .grokLiquidInteractive(freeDrag = false) {
                            store.clearImageCache()
                            statusTip = "已清空图片内存缓存"
                        }
                        .clip(RoundedCornerShape(14.dp))
                        .background(c.cardSurface)
                        .padding(vertical = 12.dp),
                    contentAlignment = Alignment.Center,
                ) {
                    Text("清空图片缓存", fontSize = 14.sp, fontWeight = FontWeight.Medium, color = c.primaryInk)
                }
                Box(
                    modifier = Modifier
                        .weight(1f)
                        .grokLiquidInteractive(freeDrag = false) {
                            store.signOutCurrentServer()
                            onDismiss()
                        }
                        .clip(RoundedCornerShape(14.dp))
                        .background(c.danger.copy(alpha = 0.12f))
                        .padding(vertical = 12.dp),
                    contentAlignment = Alignment.Center,
                ) {
                    Text("断开当前服务器", fontSize = 14.sp, fontWeight = FontWeight.SemiBold, color = c.danger)
                }
            }
        }
    }
}

@Composable
private fun SettingsInputBox(
    label: String,
    value: String,
    onValueChange: (String) -> Unit,
    singleLine: Boolean,
) {
    val c = LocalGrokColors.current
    Column(verticalArrangement = Arrangement.spacedBy(6.dp)) {
        Text(label, fontSize = 13.sp, fontWeight = FontWeight.SemiBold, color = c.secondaryInk)
        Box(
            modifier = Modifier
                .fillMaxWidth()
                .clip(RoundedCornerShape(12.dp))
                .background(c.cardSurface)
                .padding(horizontal = 12.dp, vertical = 11.dp),
        ) {
            BasicTextField(
                value = value,
                onValueChange = onValueChange,
                singleLine = singleLine,
                maxLines = if (singleLine) 1 else 4,
                textStyle = TextStyle(color = c.primaryInk, fontSize = 15.sp),
                cursorBrush = SolidColor(c.accent),
                modifier = Modifier.fillMaxWidth(),
            )
        }
    }
}
