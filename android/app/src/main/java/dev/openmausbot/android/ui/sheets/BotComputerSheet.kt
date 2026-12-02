package dev.openmausbot.android.ui.sheets

import android.content.Intent
import android.graphics.Bitmap
import android.net.Uri
import androidx.compose.foundation.Image
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.gestures.rememberTransformableState
import androidx.compose.foundation.gestures.transformable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.aspectRatio
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.statusBarsPadding
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.rounded.AutoAwesome
import androidx.compose.material.icons.rounded.Bedtime
import androidx.compose.material.icons.rounded.CheckCircle
import androidx.compose.material.icons.rounded.ChevronRight
import androidx.compose.material.icons.rounded.Close
import androidx.compose.material.icons.rounded.Cloud
import androidx.compose.material.icons.rounded.DesktopWindows
import androidx.compose.material.icons.rounded.Dns
import androidx.compose.material.icons.rounded.Inventory2
import androidx.compose.material.icons.rounded.Language
import androidx.compose.material.icons.rounded.OpenInFull
import androidx.compose.material.icons.rounded.OpenInNew
import androidx.compose.material.icons.rounded.PanTool
import androidx.compose.material.icons.rounded.PlayArrow
import androidx.compose.material.icons.rounded.PowerSettingsNew
import androidx.compose.material.icons.rounded.Refresh
import androidx.compose.material.icons.rounded.Stop
import androidx.compose.material.icons.rounded.Warning
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.Icon
import androidx.compose.material3.ModalBottomSheet
import androidx.compose.material3.Switch
import androidx.compose.material3.SwitchDefaults
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.material3.rememberModalBottomSheetState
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
import androidx.compose.ui.draw.shadow
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.asImageBitmap
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.hapticfeedback.HapticFeedbackType
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalHapticFeedback
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.compose.ui.window.Dialog
import androidx.compose.ui.window.DialogProperties
import dev.openmausbot.android.core.models.BotComputerControlSnapshot
import dev.openmausbot.android.core.models.BotComputerRow
import dev.openmausbot.android.core.models.BotComputerStatus
import dev.openmausbot.android.core.models.LocalVmInventoryPayload
import dev.openmausbot.android.core.models.LocalVmStatus
import dev.openmausbot.android.core.models.ManagedBoatsPayload
import dev.openmausbot.android.core.models.ManagedVpsPayload
import dev.openmausbot.android.core.models.WireBot
import dev.openmausbot.android.state.AppStore
import dev.openmausbot.android.ui.components.BotMascotAvatar
import dev.openmausbot.android.ui.theme.LocalGrokColors
import kotlinx.coroutines.async
import kotlinx.coroutines.coroutineScope
import kotlinx.coroutines.delay
import kotlinx.coroutines.isActive
import kotlinx.coroutines.launch
import java.util.UUID

enum class ComputerSheetTab(val title: String) {
    SCREEN("屏幕"),
    FLEET("全部云机"),
}

private data class ComputerPlaceOption(
    val id: String,
    val mode: String?,
    val title: String,
    val subtitle: String?,
    val icon: ImageVector,
)

/**
 * 1:1 复刻电脑版「Bot 屏幕与工作位置管理窗口」+「全部云机总览」（同步对齐 iOS `BotComputerSheet.swift`）：
 * - 顶部居中圆角分段胶囊切换（屏幕 / 全部云机）；
 * - 实时查看云端桌面 / VPS / 私有桌面画面（定时刷新 + 点击全屏双指缩放）；
 * - 3×2 六宫格一键切换工作位置（自动 / 云端桌面 / 私有桌面 / 这台 Mac / 浏览器 / 关闭）及 Boat/VPS 后端；
 * - 一键启动/唤醒/休眠云电脑、接管控制/交还控制、打开远程桌面；
 * - 全部云机总览页统一展示所有云端桌面、VPS、私有桌面与全部 Bot 工作位置。
 */
@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun BotComputerSheet(
    store: AppStore,
    initialBotId: String? = null,
    initialTab: ComputerSheetTab = ComputerSheetTab.SCREEN,
    onDismiss: () -> Unit,
) {
    val c = LocalGrokColors.current
    val context = LocalContext.current
    val haptic = LocalHapticFeedback.current
    val scope = rememberCoroutineScope()
    val sheetState = rememberModalBottomSheetState(skipPartiallyExpanded = true)

    var selectedBotId by remember(initialBotId) { mutableStateOf(initialBotId.orEmpty()) }
    var activeTab by remember(initialTab) { mutableStateOf(initialTab) }

    // 当前 Bot 屏幕与状态
    var loadingStatus by remember { mutableStateOf(false) }
    var computerStatus by remember { mutableStateOf<BotComputerStatus?>(null) }
    var localVmStatus by remember { mutableStateOf<LocalVmStatus?>(null) }
    var controlSnapshot by remember { mutableStateOf<BotComputerControlSnapshot?>(null) }
    var previewBitmap by remember { mutableStateOf<Bitmap?>(null) }
    var capturingFrame by remember { mutableStateOf(false) }
    var actionBusyLabel by remember { mutableStateOf<String?>(null) }
    var errorMessage by remember { mutableStateOf<String?>(null) }
    var infoMessage by remember { mutableStateOf<String?>(null) }
    var showFullscreenPreview by remember { mutableStateOf(false) }
    var pendingLocalAutoConfirm by remember { mutableStateOf(false) }
    val controlLeaseId = remember { UUID.randomUUID().toString() }

    // 全部云机总览状态
    var loadingFleet by remember { mutableStateOf(false) }
    var overviewRows by remember { mutableStateOf<List<BotComputerRow>>(emptyList()) }
    var boatsPayload by remember { mutableStateOf<ManagedBoatsPayload?>(null) }
    var vpsPayload by remember { mutableStateOf<ManagedVpsPayload?>(null) }
    var localVmInventory by remember { mutableStateOf<LocalVmInventoryPayload?>(null) }

    val bot: WireBot? = remember(selectedBotId, store.bots, store.heroBot) {
        if (selectedBotId.isNotEmpty()) {
            store.bots.firstOrNull { it.id == selectedBotId }
        } else {
            null
        } ?: store.heroBot ?: store.bots.firstOrNull()
    }

    val resolvedSurface = remember(bot?.computer, computerStatus?.surface) {
        val explicit = bot?.computer
        if (!explicit.isNullOrEmpty()) explicit else (computerStatus?.surface ?: "auto")
    }
    val currentCloudBackend = bot?.cloudBackend ?: computerStatus?.backend ?: "box"
    val isCloudReady = remember(resolvedSurface, currentCloudBackend, computerStatus) {
        if (resolvedSurface != "cloud") false
        else if (currentCloudBackend == "vps") computerStatus?.ready == true
        else {
            val st = (computerStatus?.box?.state ?: computerStatus?.state).orEmpty().lowercase()
            st in setOf("running", "ready", "started", "active")
        }
    }
    val isVmReady = resolvedSurface == "vm" && localVmStatus?.ready == true
    val canCaptureLiveScreen = isCloudReady || isVmReady
    val isControlHeld = controlSnapshot?.held == true
    val cloudConfigured = (store.serverComputerConfig?.box?.configured == true) ||
        (store.serverComputerConfig?.box?.included == true) ||
        (store.serverComputerConfig?.vps?.configured == true) ||
        (computerStatus?.configured == true)

    suspend fun captureFrame(targetBot: WireBot, vmMode: Boolean, silent: Boolean) {
        capturingFrame = true
        try {
            val bmp = if (vmMode) {
                store.captureBotLocalVmScreenshot(targetBot.id, targetBot.threadId)
            } else {
                store.captureBotComputerScreenshot(targetBot.id, targetBot.threadId)
            }
            if (bmp != null) {
                previewBitmap = bmp
                if (!silent) errorMessage = null
            }
        } catch (e: Throwable) {
            if (!silent) {
                errorMessage = "获取实时画面失败：${e.localizedMessage ?: "请稍后重试"}"
            }
        } finally {
            capturingFrame = false
        }
    }

    suspend fun reloadBotComputerState(alsoCapture: Boolean) {
        val targetBot = bot ?: return
        loadingStatus = true
        errorMessage = null
        try {
            val pair = coroutineScope {
                val compDef = async { runCatching { store.fetchBotComputerStatus(targetBot.id, targetBot.threadId) }.getOrNull() }
                val ctrlDef = async { runCatching { store.fetchBotComputerControl(targetBot.id, targetBot.threadId) }.getOrNull() }
                compDef.await() to ctrlDef.await()
            }
            val comp = pair.first
            computerStatus = comp
            controlSnapshot = pair.second

            val effective = targetBot.computer?.takeIf { it.isNotEmpty() } ?: comp?.surface ?: "auto"
            val vm = if (effective == "vm") {
                runCatching { store.fetchBotLocalVmStatus(targetBot.id, targetBot.threadId) }.getOrNull()
            } else null
            localVmStatus = vm

            val backend = targetBot.cloudBackend ?: comp?.backend ?: "box"
            val cloudReadyNow = if (effective != "cloud") false
            else if (backend == "vps") comp?.ready == true
            else (comp?.box?.state ?: comp?.state).orEmpty().lowercase() in setOf("running", "ready", "started", "active")
            val vmReadyNow = effective == "vm" && vm?.ready == true

            if (alsoCapture && (cloudReadyNow || vmReadyNow)) {
                captureFrame(targetBot, vmMode = vmReadyNow, silent = true)
            } else if (!cloudReadyNow && !vmReadyNow) {
                previewBitmap = null
            }
        } finally {
            loadingStatus = false
        }
    }

    suspend fun reloadFleetInventory() {
        loadingFleet = true
        try {
            coroutineScope {
                val rDef = async { runCatching { store.fetchBotComputersOverview() }.getOrNull() }
                val bDef = async { runCatching { store.fetchManagedBoats() }.getOrNull() }
                val vDef = async { runCatching { store.fetchManagedVps() }.getOrNull() }
                val lDef = async { runCatching { store.fetchLocalVmInventory() }.getOrNull() }
                overviewRows = rDef.await()?.rows.orEmpty()
                boatsPayload = bDef.await()
                vpsPayload = vDef.await()
                localVmInventory = lDef.await()
            }
        } finally {
            loadingFleet = false
        }
    }

    suspend fun applyPlaceSelection(mode: String?, acknowledgeLocalAuto: Boolean) {
        val targetBot = bot ?: return
        actionBusyLabel = "正在切换工作位置…"
        errorMessage = null
        infoMessage = null
        try {
            store.updateBotComputer(
                botId = targetBot.id,
                computer = mode,
                clearComputer = mode == null,
                browser = if (mode == "browser") true else null,
                acknowledgeLocalAuto = if (acknowledgeLocalAuto) true else null,
            )
            previewBitmap = null
            reloadBotComputerState(alsoCapture = true)
        } catch (e: Throwable) {
            errorMessage = e.localizedMessage ?: "切换失败"
        } finally {
            actionBusyLabel = null
        }
    }

    suspend fun switchCloudBackend(backend: String) {
        val targetBot = bot ?: return
        actionBusyLabel = "正在切换云电脑后端…"
        errorMessage = null
        try {
            store.updateBotComputer(botId = targetBot.id, cloudBackend = backend)
            previewBitmap = null
            reloadBotComputerState(alsoCapture = true)
        } catch (e: Throwable) {
            errorMessage = e.localizedMessage ?: "切换失败"
        } finally {
            actionBusyLabel = null
        }
    }

    suspend fun toggleBrowser(enabled: Boolean) {
        val targetBot = bot ?: return
        actionBusyLabel = "正在更新浏览器设置…"
        errorMessage = null
        try {
            store.updateBotComputer(botId = targetBot.id, browser = enabled)
        } catch (e: Throwable) {
            errorMessage = e.localizedMessage ?: "更新失败"
        } finally {
            actionBusyLabel = null
        }
    }

    suspend fun runCloudAction(action: String, busyText: String, doneText: String, captureAfter: Boolean) {
        val targetBot = bot ?: return
        actionBusyLabel = busyText
        errorMessage = null
        infoMessage = null
        try {
            val st = store.runBotComputerAction(targetBot.id, action)
            computerStatus = st
            if (!captureAfter) previewBitmap = null
            infoMessage = doneText
            reloadBotComputerState(alsoCapture = captureAfter)
        } catch (e: Throwable) {
            errorMessage = e.localizedMessage ?: "操作失败"
        } finally {
            actionBusyLabel = null
        }
    }

    suspend fun runLocalVmLifecycle(action: String, sharedMode: Boolean) {
        val targetBot = bot ?: return
        actionBusyLabel = if (action == "stop") "正在停止私有桌面…" else "正在启动私有桌面…"
        errorMessage = null
        infoMessage = null
        try {
            val st = store.runBotLocalVmAction(targetBot.id, action, sharedMode)
            localVmStatus = st
            if (action == "stop") previewBitmap = null
            reloadBotComputerState(alsoCapture = action != "stop")
        } catch (e: Throwable) {
            errorMessage = e.localizedMessage ?: "操作失败"
        } finally {
            actionBusyLabel = null
        }
    }

    suspend fun toggleTakeControl(take: Boolean) {
        val targetBot = bot ?: return
        actionBusyLabel = if (take) "正在接管控制权…" else "正在交还控制权…"
        errorMessage = null
        try {
            controlSnapshot = store.setBotComputerControl(
                botId = targetBot.id,
                threadId = targetBot.threadId,
                action = if (take) "take" else "release",
                controlLeaseId = controlLeaseId,
            )
        } catch (e: Throwable) {
            errorMessage = e.localizedMessage ?: "控制切换失败"
        } finally {
            actionBusyLabel = null
        }
    }

    suspend fun openRemoteDesktop() {
        val targetBot = bot ?: return
        actionBusyLabel = "正在打开远程桌面…"
        errorMessage = null
        try {
            if (!isControlHeld) {
                controlSnapshot = store.setBotComputerControl(
                    botId = targetBot.id,
                    threadId = targetBot.threadId,
                    action = "take",
                    controlLeaseId = controlLeaseId,
                )
            }
            val url = store.joinBotComputerUrl(targetBot.id, targetBot.threadId)
            if (!url.isNullOrEmpty()) {
                val intent = Intent(Intent.ACTION_VIEW, Uri.parse(url)).apply {
                    addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                }
                context.startActivity(intent)
            } else {
                errorMessage = "服务端未返回远程桌面地址"
            }
        } catch (e: Throwable) {
            errorMessage = e.localizedMessage ?: "打开远程桌面失败"
        } finally {
            actionBusyLabel = null
        }
    }

    LaunchedEffect(selectedBotId, activeTab) {
        if (selectedBotId.isEmpty()) {
            val first = store.heroBot ?: store.bots.firstOrNull()
            if (first != null) selectedBotId = first.id
        }
        store.loadServerComputerConfig()
        if (activeTab == ComputerSheetTab.SCREEN) {
            reloadBotComputerState(alsoCapture = true)
        } else {
            reloadFleetInventory()
        }
    }

    LaunchedEffect(selectedBotId, activeTab, canCaptureLiveScreen, isVmReady, bot?.isWorking) {
        val targetBot = bot ?: return@LaunchedEffect
        if (activeTab != ComputerSheetTab.SCREEN || !canCaptureLiveScreen) return@LaunchedEffect
        while (isActive) {
            val intervalMs = if (targetBot.isWorking) 4_000L else 18_000L
            delay(intervalMs)
            captureFrame(targetBot, vmMode = isVmReady, silent = true)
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
                .padding(bottom = 12.dp),
        ) {
            // 顶部居中圆角分段胶囊（对齐电脑版截图）
            Row(
                modifier = Modifier
                    .fillMaxWidth()
                    .padding(horizontal = 16.dp, vertical = 12.dp),
                verticalAlignment = Alignment.CenterVertically,
            ) {
                Box(
                    modifier = Modifier
                        .size(34.dp)
                        .clip(CircleShape)
                        .background(c.cardSurface)
                        .clickable {
                            haptic.performHapticFeedback(HapticFeedbackType.TextHandleMove)
                            scope.launch {
                                if (activeTab == ComputerSheetTab.SCREEN) {
                                    reloadBotComputerState(alsoCapture = true)
                                } else {
                                    reloadFleetInventory()
                                }
                            }
                        },
                    contentAlignment = Alignment.Center,
                ) {
                    Icon(
                        imageVector = Icons.Rounded.Refresh,
                        contentDescription = "刷新",
                        tint = c.secondaryInk,
                        modifier = Modifier.size(18.dp),
                    )
                }

                Spacer(modifier = Modifier.weight(1f))

                Row(
                    modifier = Modifier
                        .clip(CircleShape)
                        .background(c.cardSurface)
                        .padding(3.dp),
                    horizontalArrangement = Arrangement.spacedBy(4.dp),
                ) {
                    for (tab in ComputerSheetTab.entries) {
                        val active = activeTab == tab
                        Row(
                            modifier = Modifier
                                .then(
                                    if (active) {
                                        Modifier.shadow(2.dp, CircleShape, ambientColor = Color.Black.copy(alpha = 0.08f))
                                    } else Modifier
                                )
                                .clip(CircleShape)
                                .background(if (active) c.appBackground else Color.Transparent)
                                .clickable {
                                    haptic.performHapticFeedback(HapticFeedbackType.TextHandleMove)
                                    activeTab = tab
                                }
                                .padding(horizontal = 14.dp, vertical = 6.dp),
                            verticalAlignment = Alignment.CenterVertically,
                            horizontalArrangement = Arrangement.spacedBy(5.dp),
                        ) {
                            Text(
                                text = tab.title,
                                fontSize = 13.5.sp,
                                fontWeight = if (active) FontWeight.SemiBold else FontWeight.Medium,
                                color = if (active) c.primaryInk else c.secondaryInk,
                            )
                            if (tab == ComputerSheetTab.SCREEN && (bot?.isWorking == true || isControlHeld || isCloudReady || isVmReady)) {
                                Box(
                                    modifier = Modifier
                                        .size(6.dp)
                                        .clip(CircleShape)
                                        .background(c.success),
                                )
                            }
                        }
                    }
                }

                Spacer(modifier = Modifier.weight(1f))

                Box(
                    modifier = Modifier
                        .size(34.dp)
                        .clip(CircleShape)
                        .background(c.cardSurface)
                        .clickable(onClick = onDismiss),
                    contentAlignment = Alignment.Center,
                ) {
                    Icon(
                        imageVector = Icons.Rounded.Close,
                        contentDescription = "关闭",
                        tint = c.secondaryInk,
                        modifier = Modifier.size(18.dp),
                    )
                }
            }

            if (activeTab == ComputerSheetTab.SCREEN) {
                Column(
                    modifier = Modifier
                        .fillMaxWidth()
                        .verticalScroll(rememberScrollState())
                        .padding(horizontal = 16.dp, vertical = 4.dp),
                    verticalArrangement = Arrangement.spacedBy(14.dp),
                ) {
                    if (bot != null) {
                        // 1. 「{Bot名} 的屏幕」实时预览画框
                        Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
                            Row(
                                modifier = Modifier.fillMaxWidth(),
                                verticalAlignment = Alignment.CenterVertically,
                            ) {
                                Row(
                                    verticalAlignment = Alignment.CenterVertically,
                                    horizontalArrangement = Arrangement.spacedBy(7.dp),
                                ) {
                                    BotMascotAvatar(
                                        bot = bot,
                                        store = store,
                                        size = 20.dp,
                                        working = bot.isWorking,
                                    )
                                    Text(
                                        text = "${bot.name} 的屏幕",
                                        fontSize = 14.sp,
                                        fontWeight = FontWeight.Medium,
                                        color = c.secondaryInk,
                                    )
                                }
                                Spacer(modifier = Modifier.weight(1f))
                                if (isControlHeld) {
                                    Row(
                                        verticalAlignment = Alignment.CenterVertically,
                                        horizontalArrangement = Arrangement.spacedBy(5.dp),
                                    ) {
                                        Box(
                                            modifier = Modifier
                                                .size(6.dp)
                                                .clip(CircleShape)
                                                .background(c.success),
                                        )
                                        Text(
                                            text = "已接管控制",
                                            fontSize = 12.sp,
                                            fontWeight = FontWeight.Medium,
                                            color = c.primaryInk,
                                        )
                                    }
                                } else {
                                    Text(
                                        text = surfaceBadgeText(resolvedSurface, currentCloudBackend),
                                        fontSize = 12.sp,
                                        color = c.tertiaryInk,
                                    )
                                }
                            }

                            Box(
                                modifier = Modifier
                                    .fillMaxWidth()
                                    .aspectRatio(16f / 10f)
                                    .clip(RoundedCornerShape(16.dp))
                                    .background(c.cardSurface)
                                    .border(
                                        width = if (isControlHeld) 1.6.dp else 0.7.dp,
                                        color = if (isControlHeld) c.accent else c.hairline,
                                        shape = RoundedCornerShape(16.dp),
                                    ),
                                contentAlignment = Alignment.Center,
                            ) {
                                val bmp = previewBitmap
                                if (bmp != null && canCaptureLiveScreen) {
                                    Box(
                                        modifier = Modifier
                                            .fillMaxSize()
                                            .clickable { showFullscreenPreview = true },
                                    ) {
                                        Image(
                                            bitmap = bmp.asImageBitmap(),
                                            contentDescription = "${bot.name} 的屏幕",
                                            contentScale = ContentScale.Fit,
                                            modifier = Modifier.fillMaxSize(),
                                        )
                                        Row(
                                            modifier = Modifier
                                                .align(Alignment.TopEnd)
                                                .padding(10.dp)
                                                .clip(CircleShape)
                                                .background(Color.Black.copy(alpha = 0.62f))
                                                .padding(horizontal = 9.dp, vertical = 5.dp),
                                            verticalAlignment = Alignment.CenterVertically,
                                            horizontalArrangement = Arrangement.spacedBy(4.dp),
                                        ) {
                                            if (capturingFrame) {
                                                CircularProgressIndicator(
                                                    strokeWidth = 1.6.dp,
                                                    color = Color.White,
                                                    modifier = Modifier.size(11.dp),
                                                )
                                            } else {
                                                Icon(
                                                    imageVector = Icons.Rounded.OpenInFull,
                                                    contentDescription = null,
                                                    tint = Color.White,
                                                    modifier = Modifier.size(12.dp),
                                                )
                                            }
                                            Text(
                                                text = "全屏查看",
                                                fontSize = 11.sp,
                                                fontWeight = FontWeight.Medium,
                                                color = Color.White,
                                            )
                                        }
                                    }
                                } else {
                                    ScreenPlaceholderBody(
                                        bot = bot,
                                        resolvedSurface = resolvedSurface,
                                        currentCloudBackend = currentCloudBackend,
                                        computerStatus = computerStatus,
                                        localVmStatus = localVmStatus,
                                        loadingStatus = loadingStatus,
                                        actionBusyLabel = actionBusyLabel,
                                        canCaptureLiveScreen = canCaptureLiveScreen,
                                        capturingFrame = capturingFrame,
                                        onProvisionCloud = {
                                            scope.launch {
                                                runCloudAction(
                                                    action = "provision",
                                                    busyText = "正在启动 / 唤醒云端桌面…",
                                                    doneText = "云端桌面已就绪",
                                                    captureAfter = true,
                                                )
                                            }
                                        },
                                        onLocalVmAction = { action, shared ->
                                            scope.launch { runLocalVmLifecycle(action, shared) }
                                        },
                                    )
                                }
                            }
                        }

                        // 错误条 & 提示条
                        errorMessage?.takeIf { it.isNotEmpty() }?.let { err ->
                            Row(
                                modifier = Modifier
                                    .fillMaxWidth()
                                    .clip(RoundedCornerShape(12.dp))
                                    .background(c.danger.copy(alpha = 0.10f))
                                    .padding(horizontal = 12.dp, vertical = 9.dp),
                                verticalAlignment = Alignment.CenterVertically,
                                horizontalArrangement = Arrangement.spacedBy(8.dp),
                            ) {
                                Icon(Icons.Rounded.Warning, contentDescription = null, tint = c.danger, modifier = Modifier.size(16.dp))
                                Text(err, fontSize = 12.5.sp, color = c.danger, modifier = Modifier.weight(1f))
                                Icon(
                                    imageVector = Icons.Rounded.Close,
                                    contentDescription = "关闭",
                                    tint = c.danger.copy(alpha = 0.7f),
                                    modifier = Modifier
                                        .size(16.dp)
                                        .clickable { errorMessage = null },
                                )
                            }
                        }

                        infoMessage?.takeIf { it.isNotEmpty() }?.let { info ->
                            Row(
                                modifier = Modifier
                                    .fillMaxWidth()
                                    .clip(RoundedCornerShape(12.dp))
                                    .background(c.cardSurface)
                                    .padding(horizontal = 12.dp, vertical = 9.dp),
                                verticalAlignment = Alignment.CenterVertically,
                                horizontalArrangement = Arrangement.spacedBy(8.dp),
                            ) {
                                Icon(Icons.Rounded.CheckCircle, contentDescription = null, tint = c.success, modifier = Modifier.size(16.dp))
                                Text(info, fontSize = 12.5.sp, color = c.secondaryInk, modifier = Modifier.weight(1f))
                            }
                        }

                        // 已接管控制横幅
                        if (isControlHeld) {
                            Column(
                                modifier = Modifier
                                    .fillMaxWidth()
                                    .clip(RoundedCornerShape(16.dp))
                                    .background(c.accent.copy(alpha = 0.11f))
                                    .border(1.dp, c.accent.copy(alpha = 0.32f), RoundedCornerShape(16.dp))
                                    .padding(14.dp),
                                verticalArrangement = Arrangement.spacedBy(8.dp),
                            ) {
                                Row(
                                    verticalAlignment = Alignment.CenterVertically,
                                    horizontalArrangement = Arrangement.spacedBy(6.dp),
                                ) {
                                    Box(modifier = Modifier.size(7.dp).clip(CircleShape).background(c.success))
                                    Text(
                                        text = "你已接管 ${bot.name} 的电脑控制权",
                                        fontSize = 13.5.sp,
                                        fontWeight = FontWeight.SemiBold,
                                        color = c.primaryInk,
                                    )
                                }
                                Text(
                                    text = "操作期间 Bot 会保持暂停等待；完成后点下方按钮将控制权交还给 Bot。",
                                    fontSize = 12.5.sp,
                                    color = c.secondaryInk,
                                )
                                Box(
                                    modifier = Modifier
                                        .fillMaxWidth()
                                        .clip(RoundedCornerShape(11.dp))
                                        .background(c.accent)
                                        .clickable(enabled = actionBusyLabel == null) {
                                            haptic.performHapticFeedback(HapticFeedbackType.TextHandleMove)
                                            scope.launch { toggleTakeControl(take = false) }
                                        }
                                        .padding(vertical = 10.dp),
                                    contentAlignment = Alignment.Center,
                                ) {
                                    Text(
                                        text = "交还控制给 ${bot.name}",
                                        fontSize = 13.5.sp,
                                        fontWeight = FontWeight.SemiBold,
                                        color = Color.White,
                                    )
                                }
                            }
                        }

                        // 快捷操作栏（刷新 / 接管控制 / 远程桌面 / 休眠或停止）
                        if (canCaptureLiveScreen) {
                            Row(
                                modifier = Modifier.fillMaxWidth(),
                                horizontalArrangement = Arrangement.spacedBy(8.dp),
                            ) {
                                QuickActionChip(
                                    icon = Icons.Rounded.Refresh,
                                    label = "刷新",
                                    primary = false,
                                    enabled = !capturingFrame && actionBusyLabel == null,
                                    modifier = Modifier.weight(1f),
                                    onClick = {
                                        haptic.performHapticFeedback(HapticFeedbackType.TextHandleMove)
                                        scope.launch { captureFrame(bot, vmMode = isVmReady, silent = false) }
                                    },
                                )
                                if (!isControlHeld) {
                                    QuickActionChip(
                                        icon = Icons.Rounded.PanTool,
                                        label = "接管控制",
                                        primary = true,
                                        enabled = actionBusyLabel == null,
                                        modifier = Modifier.weight(1f),
                                        onClick = {
                                            haptic.performHapticFeedback(HapticFeedbackType.LongPress)
                                            scope.launch { toggleTakeControl(take = true) }
                                        },
                                    )
                                }
                                if (isCloudReady) {
                                    QuickActionChip(
                                        icon = Icons.Rounded.OpenInNew,
                                        label = "远程桌面",
                                        primary = false,
                                        enabled = actionBusyLabel == null,
                                        modifier = Modifier.weight(1f),
                                        onClick = {
                                            haptic.performHapticFeedback(HapticFeedbackType.TextHandleMove)
                                            scope.launch { openRemoteDesktop() }
                                        },
                                    )
                                    if (computerStatus?.teamComputer == null) {
                                        QuickActionChip(
                                            icon = Icons.Rounded.Bedtime,
                                            label = "休眠",
                                            primary = false,
                                            enabled = actionBusyLabel == null && !bot.isWorking,
                                            onClick = {
                                                haptic.performHapticFeedback(HapticFeedbackType.LongPress)
                                                scope.launch {
                                                    runCloudAction(
                                                        action = "sleep",
                                                        busyText = "正在让云端桌面休眠…",
                                                        doneText = "云端桌面已进入休眠",
                                                        captureAfter = false,
                                                    )
                                                }
                                            },
                                        )
                                    }
                                } else if (isVmReady && localVmStatus?.mode == "per-bot") {
                                    QuickActionChip(
                                        icon = Icons.Rounded.Stop,
                                        label = "停止",
                                        primary = false,
                                        enabled = actionBusyLabel == null && !bot.isWorking,
                                        onClick = {
                                            haptic.performHapticFeedback(HapticFeedbackType.LongPress)
                                            scope.launch { runLocalVmLifecycle("stop", sharedMode = false) }
                                        },
                                    )
                                }
                            }
                        }

                        // 2. 「{Bot名} 的工作位置」3×2 六宫格（1:1 对齐电脑版截图）
                        val localLabel = store.serverComputerConfig?.computerName?.trim()
                            ?.takeIf { it.isNotEmpty() } ?: "这台 Mac"
                        val choices = listOf(
                            ComputerPlaceOption("auto", null, "自动", null, Icons.Rounded.AutoAwesome),
                            ComputerPlaceOption(
                                id = "cloud",
                                mode = "cloud",
                                title = "云端桌面",
                                subtitle = if (cloudConfigured) (if (currentCloudBackend == "vps") "VPS" else "Boat") else "请先配置",
                                icon = Icons.Rounded.Cloud,
                            ),
                            ComputerPlaceOption("vm", "vm", "私有桌面", null, Icons.Rounded.Inventory2),
                            ComputerPlaceOption("local", "local", localLabel, null, Icons.Rounded.DesktopWindows),
                            ComputerPlaceOption("browser", "browser", "浏览器", null, Icons.Rounded.Language),
                            ComputerPlaceOption("off", "off", "关闭", null, Icons.Rounded.PowerSettingsNew),
                        )

                        Column(
                            modifier = Modifier
                                .fillMaxWidth()
                                .clip(RoundedCornerShape(16.dp))
                                .background(c.cardSurface)
                                .padding(14.dp),
                            verticalArrangement = Arrangement.spacedBy(12.dp),
                        ) {
                            Text(
                                text = "${bot.name} 的工作位置",
                                fontSize = 15.5.sp,
                                fontWeight = FontWeight.SemiBold,
                                color = c.primaryInk,
                            )

                            // 两行 × 三列 稳定 3×2 六宫格
                            Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
                                for (rowChoices in choices.chunked(3)) {
                                    Row(
                                        modifier = Modifier.fillMaxWidth(),
                                        horizontalArrangement = Arrangement.spacedBy(8.dp),
                                    ) {
                                        for (choice in rowChoices) {
                                            val isSelected = (choice.mode == null && bot.computer.isNullOrEmpty()) ||
                                                (choice.mode != null && bot.computer == choice.mode)
                                            Column(
                                                modifier = Modifier
                                                    .weight(1f)
                                                    .heightIn(min = 72.dp)
                                                    .clip(RoundedCornerShape(12.dp))
                                                    .background(
                                                        if (isSelected) c.accent.copy(alpha = 0.12f)
                                                        else c.appBackground.copy(alpha = 0.65f)
                                                    )
                                                    .border(
                                                        width = if (isSelected) 1.3.dp else 0.7.dp,
                                                        color = if (isSelected) c.accent.copy(alpha = 0.7f) else c.hairline,
                                                        shape = RoundedCornerShape(12.dp),
                                                    )
                                                    .clickable(enabled = actionBusyLabel == null) {
                                                        haptic.performHapticFeedback(HapticFeedbackType.TextHandleMove)
                                                        if (isSelected) return@clickable
                                                        if (choice.mode == "local" && bot.approvalMode == "auto") {
                                                            pendingLocalAutoConfirm = true
                                                        } else {
                                                            scope.launch {
                                                                applyPlaceSelection(choice.mode, acknowledgeLocalAuto = false)
                                                            }
                                                        }
                                                    }
                                                    .padding(horizontal = 6.dp, vertical = 9.dp),
                                                horizontalAlignment = Alignment.CenterHorizontally,
                                                verticalArrangement = Arrangement.Center,
                                            ) {
                                                Icon(
                                                    imageVector = choice.icon,
                                                    contentDescription = null,
                                                    tint = if (isSelected) c.accent else c.secondaryInk,
                                                    modifier = Modifier.size(19.dp),
                                                )
                                                Spacer(modifier = Modifier.height(5.dp))
                                                Text(
                                                    text = choice.title,
                                                    fontSize = 12.5.sp,
                                                    fontWeight = if (isSelected) FontWeight.SemiBold else FontWeight.Medium,
                                                    color = if (isSelected) c.primaryInk else c.secondaryInk,
                                                    maxLines = 1,
                                                    overflow = TextOverflow.Ellipsis,
                                                )
                                                if (!choice.subtitle.isNullOrEmpty()) {
                                                    Text(
                                                        text = choice.subtitle,
                                                        fontSize = 10.5.sp,
                                                        color = c.tertiaryInk,
                                                        maxLines = 1,
                                                    )
                                                }
                                            }
                                        }
                                    }
                                }
                            }

                            Text(
                                text = selectedPlaceDescription(bot, currentCloudBackend),
                                fontSize = 12.5.sp,
                                color = c.secondaryInk,
                                lineHeight = 18.sp,
                            )

                            if (bot.computer == "cloud") {
                                Column(verticalArrangement = Arrangement.spacedBy(6.dp)) {
                                    Text(
                                        text = "云电脑服务源",
                                        fontSize = 12.sp,
                                        fontWeight = FontWeight.Medium,
                                        color = c.tertiaryInk,
                                    )
                                    Row(
                                        modifier = Modifier
                                            .fillMaxWidth()
                                            .clip(CircleShape)
                                            .background(c.appBackground.copy(alpha = 0.7f))
                                            .padding(3.dp),
                                        horizontalArrangement = Arrangement.spacedBy(4.dp),
                                    ) {
                                        listOf("box" to "Boat 云端桌面", "vps" to "自建 VPS").forEach { (key, label) ->
                                            val sel = currentCloudBackend == key
                                            Box(
                                                modifier = Modifier
                                                    .weight(1f)
                                                    .clip(CircleShape)
                                                    .background(if (sel) c.accent else Color.Transparent)
                                                    .clickable(enabled = actionBusyLabel == null && !bot.isWorking) {
                                                        if (!sel) scope.launch { switchCloudBackend(key) }
                                                    }
                                                    .padding(vertical = 7.dp),
                                                contentAlignment = Alignment.Center,
                                            ) {
                                                Text(
                                                    text = label,
                                                    fontSize = 12.5.sp,
                                                    fontWeight = if (sel) FontWeight.SemiBold else FontWeight.Medium,
                                                    color = if (sel) Color.White else c.secondaryInk,
                                                )
                                            }
                                        }
                                    }
                                }
                            }
                        }

                        // 3. 「内置浏览器开关」卡片
                        val browserEnabled = bot.browser != false && (store.serverComputerConfig?.features?.browser != false)
                        Row(
                            modifier = Modifier
                                .fillMaxWidth()
                                .clip(RoundedCornerShape(16.dp))
                                .background(c.cardSurface)
                                .padding(horizontal = 14.dp, vertical = 10.dp),
                            verticalAlignment = Alignment.CenterVertically,
                            horizontalArrangement = Arrangement.spacedBy(12.dp),
                        ) {
                            Icon(
                                imageVector = Icons.Rounded.Language,
                                contentDescription = null,
                                tint = c.secondaryInk,
                                modifier = Modifier.size(20.dp),
                            )
                            Column(modifier = Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(2.dp)) {
                                Text(
                                    text = "${bot.name} 的内置浏览器",
                                    fontSize = 14.sp,
                                    fontWeight = FontWeight.Medium,
                                    color = c.primaryInk,
                                )
                                Text(
                                    text = if (browserEnabled) "允许访问网页、阅读内容与辅助填表" else "已关闭该 Bot 的内置浏览器",
                                    fontSize = 12.sp,
                                    color = c.secondaryInk,
                                )
                            }
                            Switch(
                                checked = bot.browser != false,
                                enabled = actionBusyLabel == null,
                                onCheckedChange = { next ->
                                    scope.launch { toggleBrowser(next) }
                                },
                                colors = SwitchDefaults.colors(
                                    checkedThumbColor = Color.White,
                                    checkedTrackColor = c.accent,
                                ),
                            )
                        }
                    } else {
                        Text(
                            text = "尚未加载到任何 Bot",
                            fontSize = 14.sp,
                            color = c.secondaryInk,
                            textAlign = TextAlign.Center,
                            modifier = Modifier
                                .fillMaxWidth()
                                .padding(vertical = 56.dp),
                        )
                    }
                    Spacer(modifier = Modifier.height(10.dp))
                }
            } else {
                // 「全部云机」总览标签页
                Column(
                    modifier = Modifier
                        .fillMaxWidth()
                        .verticalScroll(rememberScrollState())
                        .padding(horizontal = 16.dp, vertical = 4.dp),
                    verticalArrangement = Arrangement.spacedBy(14.dp),
                ) {
                    if (loadingFleet && overviewRows.isEmpty()) {
                        Column(
                            modifier = Modifier
                                .fillMaxWidth()
                                .padding(vertical = 56.dp),
                            horizontalAlignment = Alignment.CenterHorizontally,
                            verticalArrangement = Arrangement.spacedBy(10.dp),
                        ) {
                            CircularProgressIndicator(strokeWidth = 2.dp, color = c.accent, modifier = Modifier.size(24.dp))
                            Text("正在同步云电脑与 Bot 工作位置…", fontSize = 13.sp, color = c.secondaryInk)
                        }
                    } else {
                        // 1. Boat 云端桌面实例
                        FleetCardSection(title = "云端桌面（Boat）", icon = Icons.Rounded.Cloud) {
                            val boats = boatsPayload?.instances.orEmpty()
                            if (boats.isEmpty()) {
                                Text(
                                    text = if (boatsPayload?.configured == true) {
                                        "暂无运行或已创建的云端桌面实例。"
                                    } else {
                                        "未配置 Boat 云端桌面（在电脑端设置配置后即可在这里统一开关与休眠）。"
                                    },
                                    fontSize = 13.sp,
                                    color = c.secondaryInk,
                                )
                            } else {
                                for (item in boats) {
                                    val running = item.state.lowercase() in setOf("running", "ready", "started", "active")
                                    Row(
                                        modifier = Modifier
                                            .fillMaxWidth()
                                            .padding(vertical = 4.dp),
                                        verticalAlignment = Alignment.CenterVertically,
                                        horizontalArrangement = Arrangement.spacedBy(10.dp),
                                    ) {
                                        Column(modifier = Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(2.dp)) {
                                            Text(
                                                text = item.ownerName ?: item.name,
                                                fontSize = 14.5.sp,
                                                fontWeight = FontWeight.SemiBold,
                                                color = c.primaryInk,
                                            )
                                            Text(
                                                text = "${item.name} · ${localizedMachineState(item.state)}",
                                                fontSize = 12.sp,
                                                color = c.secondaryInk,
                                            )
                                        }
                                        if (running) {
                                            Text(
                                                text = "休眠",
                                                fontSize = 12.5.sp,
                                                fontWeight = FontWeight.Medium,
                                                color = c.primaryInk,
                                                modifier = Modifier
                                                    .clip(CircleShape)
                                                    .background(c.raisedSurface)
                                                    .clickable(enabled = item.inUse != true && actionBusyLabel == null) {
                                                        scope.launch {
                                                            actionBusyLabel = "正在休眠云端桌面…"
                                                            try {
                                                                store.sleepManagedBoat(item.boxId)
                                                                reloadFleetInventory()
                                                            } catch (e: Throwable) {
                                                                errorMessage = e.localizedMessage
                                                            } finally {
                                                                actionBusyLabel = null
                                                            }
                                                        }
                                                    }
                                                    .padding(horizontal = 11.dp, vertical = 5.dp),
                                            )
                                        }
                                    }
                                }
                            }
                        }

                        // 2. 自建 VPS 实例
                        val vpsList = vpsPayload?.instances.orEmpty()
                        if (vpsList.isNotEmpty()) {
                            FleetCardSection(title = "自建 VPS 云电脑", icon = Icons.Rounded.Dns) {
                                for (item in vpsList) {
                                    Column(
                                        modifier = Modifier
                                            .fillMaxWidth()
                                            .padding(vertical = 3.dp),
                                        verticalArrangement = Arrangement.spacedBy(2.dp),
                                    ) {
                                        Text(
                                            text = item.ownerName ?: item.name ?: item.containerName,
                                            fontSize = 14.5.sp,
                                            fontWeight = FontWeight.SemiBold,
                                            color = c.primaryInk,
                                        )
                                        val stText = if (item.running == true) "运行中" else localizedMachineState(item.state ?: "stopped")
                                        Text(
                                            text = "${item.alias ?: "默认服务器"} · $stText",
                                            fontSize = 12.sp,
                                            color = c.secondaryInk,
                                        )
                                    }
                                }
                            }
                        }

                        // 3. 私有桌面（Local VM）
                        val vmList = localVmInventory?.instances.orEmpty()
                        if (vmList.isNotEmpty()) {
                            FleetCardSection(title = "私有桌面（Local VM）", icon = Icons.Rounded.Inventory2) {
                                for (item in vmList) {
                                    Column(
                                        modifier = Modifier
                                            .fillMaxWidth()
                                            .padding(vertical = 3.dp),
                                        verticalArrangement = Arrangement.spacedBy(2.dp),
                                    ) {
                                        Text(
                                            text = item.botName ?: item.targetKey ?: "私有桌面",
                                            fontSize = 14.5.sp,
                                            fontWeight = FontWeight.SemiBold,
                                            color = c.primaryInk,
                                        )
                                        Text(
                                            text = if (item.ready == true) "就绪" else localizedMachineState(item.container ?: "stopped"),
                                            fontSize = 12.sp,
                                            color = c.secondaryInk,
                                        )
                                    }
                                }
                            }
                        }

                        // 4. 全部 Bot 工作位置一览（点选切换管理）
                        FleetCardSection(title = "全部 Bot 工作位置（点选切换管理）", icon = Icons.Rounded.DesktopWindows) {
                            val rowByBot = remember(overviewRows) {
                                val map = LinkedHashMap<String, BotComputerRow>()
                                for (r in overviewRows) {
                                    if (r.threadId == null && !map.containsKey(r.botId)) {
                                        map[r.botId] = r
                                    }
                                }
                                map
                            }
                            for (b in store.bots) {
                                val row = rowByBot[b.id]
                                val placeLabel = store.computerPlaceShortLabel(b)
                                val autoResolved = row?.autoKind?.let(::localizedKind)
                                val stateLabel = row?.let { localizedMachineState(it.state) }
                                val subtitle = if (autoResolved != null && b.computer.isNullOrEmpty()) {
                                    "自动 → $autoResolved" + (stateLabel?.let { " · $it" }.orEmpty())
                                } else {
                                    placeLabel + (stateLabel?.let { " · $it" }.orEmpty())
                                }

                                Row(
                                    modifier = Modifier
                                        .fillMaxWidth()
                                        .clip(RoundedCornerShape(10.dp))
                                        .clickable {
                                            haptic.performHapticFeedback(HapticFeedbackType.TextHandleMove)
                                            selectedBotId = b.id
                                            activeTab = ComputerSheetTab.SCREEN
                                        }
                                        .padding(vertical = 6.dp),
                                    verticalAlignment = Alignment.CenterVertically,
                                    horizontalArrangement = Arrangement.spacedBy(11.dp),
                                ) {
                                    BotMascotAvatar(bot = b, store = store, size = 32.dp, working = b.isWorking)
                                    Column(modifier = Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(2.dp)) {
                                        Text(
                                            text = b.name,
                                            fontSize = 14.5.sp,
                                            fontWeight = FontWeight.SemiBold,
                                            color = c.primaryInk,
                                        )
                                        Text(
                                            text = subtitle,
                                            fontSize = 12.sp,
                                            color = c.secondaryInk,
                                        )
                                    }
                                    if (b.id == bot?.id) {
                                        Text(
                                            text = "当前",
                                            fontSize = 11.5.sp,
                                            fontWeight = FontWeight.SemiBold,
                                            color = c.accent,
                                            modifier = Modifier
                                                .clip(CircleShape)
                                                .background(c.accent.copy(alpha = 0.14f))
                                                .padding(horizontal = 8.dp, vertical = 3.dp),
                                        )
                                    }
                                    Icon(
                                        imageVector = Icons.Rounded.ChevronRight,
                                        contentDescription = null,
                                        tint = c.tertiaryInk,
                                        modifier = Modifier.size(18.dp),
                                    )
                                }
                            }
                        }
                    }
                    Spacer(modifier = Modifier.height(10.dp))
                }
            }
        }
    }

    if (pendingLocalAutoConfirm) {
        AlertDialog(
            onDismissRequest = { pendingLocalAutoConfirm = false },
            title = { Text("切换到「这台 Mac」确认") },
            text = { Text("当前 Bot 处于自动审批模式，切换到「这台 Mac」后它可以直接访问你电脑上的文件与应用。确认切换吗？") },
            confirmButton = {
                TextButton(
                    onClick = {
                        pendingLocalAutoConfirm = false
                        scope.launch { applyPlaceSelection("local", acknowledgeLocalAuto = true) }
                    }
                ) {
                    Text("确认切换")
                }
            },
            dismissButton = {
                TextButton(onClick = { pendingLocalAutoConfirm = false }) {
                    Text("取消")
                }
            },
        )
    }

    val fullBmp = previewBitmap
    if (showFullscreenPreview && fullBmp != null) {
        FullscreenBitmapDialog(
            bitmap = fullBmp,
            title = "${bot?.name ?: "Bot"} 的屏幕",
            onDismiss = { showFullscreenPreview = false },
        )
    }
}

@Composable
private fun ScreenPlaceholderBody(
    bot: WireBot,
    resolvedSurface: String,
    currentCloudBackend: String,
    computerStatus: BotComputerStatus?,
    localVmStatus: LocalVmStatus?,
    loadingStatus: Boolean,
    actionBusyLabel: String?,
    canCaptureLiveScreen: Boolean,
    capturingFrame: Boolean,
    onProvisionCloud: () -> Unit,
    onLocalVmAction: (String, Boolean) -> Unit,
) {
    val c = LocalGrokColors.current
    Column(
        modifier = Modifier.padding(16.dp),
        horizontalAlignment = Alignment.CenterHorizontally,
        verticalArrangement = Arrangement.spacedBy(8.dp),
    ) {
        when {
            loadingStatus || actionBusyLabel != null || (canCaptureLiveScreen && capturingFrame) -> {
                CircularProgressIndicator(strokeWidth = 2.dp, color = c.accent, modifier = Modifier.size(22.dp))
                Text(
                    text = actionBusyLabel ?: if (canCaptureLiveScreen) "正在获取实时画面…" else "正在检查电脑状态…",
                    fontSize = 13.sp,
                    color = c.secondaryInk,
                )
            }

            resolvedSurface == "local" -> {
                Icon(Icons.Rounded.DesktopWindows, contentDescription = null, tint = c.accent, modifier = Modifier.size(28.dp))
                Text("当前正在使用你这台 Mac", fontSize = 14.sp, fontWeight = FontWeight.SemiBold, color = c.primaryInk)
                Text(
                    text = "${bot.name} 可直接使用你 Mac 上的窗口、应用与文件。本机实时屏幕预览仅在电脑端采集显示。",
                    fontSize = 12.sp,
                    color = c.secondaryInk,
                    textAlign = TextAlign.Center,
                )
            }

            resolvedSurface == "cloud" -> {
                val stateStr = (computerStatus?.box?.state ?: computerStatus?.container ?: computerStatus?.state).orEmpty().lowercase()
                val isTeam = computerStatus?.teamComputer != null
                if (computerStatus?.configured == false && !isTeam) {
                    Icon(Icons.Rounded.Cloud, contentDescription = null, tint = c.tertiaryInk, modifier = Modifier.size(28.dp))
                    Text(
                        text = if (currentCloudBackend == "vps") "尚未配置自建 VPS" else "尚未配置 Boat 云端桌面",
                        fontSize = 14.sp,
                        fontWeight = FontWeight.SemiBold,
                        color = c.primaryInk,
                    )
                    Text(
                        text = if (currentCloudBackend == "vps") {
                            "请先在电脑端设置里填写 VPS SSH 别名，或下方切换为其他工作位置。"
                        } else {
                            "请先在电脑端设置里配置 Boat 密钥，或切换为自建 VPS / 这台 Mac。"
                        },
                        fontSize = 12.sp,
                        color = c.secondaryInk,
                        textAlign = TextAlign.Center,
                    )
                } else {
                    val isAsleep = stateStr in setOf("archived", "stopped", "sleeping", "paused")
                    Icon(
                        imageVector = if (isAsleep) Icons.Rounded.Bedtime else Icons.Rounded.Cloud,
                        contentDescription = null,
                        tint = c.accent,
                        modifier = Modifier.size(28.dp),
                    )
                    Text(
                        text = if (isAsleep) "云端桌面正在休眠" else (computerStatus?.problem ?: "云端桌面尚未启动"),
                        fontSize = 14.sp,
                        fontWeight = FontWeight.SemiBold,
                        color = c.primaryInk,
                        textAlign = TextAlign.Center,
                    )
                    if (!isTeam) {
                        Row(
                            modifier = Modifier
                                .clip(CircleShape)
                                .background(c.accent)
                                .clickable(enabled = actionBusyLabel == null && !bot.isWorking, onClick = onProvisionCloud)
                                .padding(horizontal = 14.dp, vertical = 8.dp),
                            verticalAlignment = Alignment.CenterVertically,
                            horizontalArrangement = Arrangement.spacedBy(5.dp),
                        ) {
                            Icon(Icons.Rounded.PlayArrow, contentDescription = null, tint = Color.White, modifier = Modifier.size(16.dp))
                            Text(
                                text = if (isAsleep) "唤醒云端桌面" else "启动云端桌面",
                                fontSize = 13.sp,
                                fontWeight = FontWeight.SemiBold,
                                color = Color.White,
                            )
                        }
                    }
                }
            }

            resolvedSurface == "vm" -> {
                val container = localVmStatus?.container ?: "missing"
                Icon(Icons.Rounded.Inventory2, contentDescription = null, tint = c.secondaryInk, modifier = Modifier.size(28.dp))
                Text(
                    text = if (container == "stopped") "私有桌面已停止" else (localVmStatus?.problem ?: "私有桌面未运行"),
                    fontSize = 14.sp,
                    fontWeight = FontWeight.SemiBold,
                    color = c.primaryInk,
                    textAlign = TextAlign.Center,
                )
                val canStart = container == "stopped" ||
                    (localVmStatus?.mode == "per-bot" && localVmStatus.image == true && localVmStatus.create_supported == true)
                if (canStart) {
                    val action = if (container == "stopped") "start" else "run"
                    val sharedMode = localVmStatus?.mode != "per-bot"
                    Row(
                        modifier = Modifier
                            .clip(CircleShape)
                            .background(c.accent)
                            .clickable(enabled = actionBusyLabel == null && !bot.isWorking) {
                                onLocalVmAction(action, sharedMode)
                            }
                            .padding(horizontal = 14.dp, vertical = 8.dp),
                        verticalAlignment = Alignment.CenterVertically,
                        horizontalArrangement = Arrangement.spacedBy(5.dp),
                    ) {
                        Icon(Icons.Rounded.PlayArrow, contentDescription = null, tint = Color.White, modifier = Modifier.size(16.dp))
                        Text(
                            text = if (container == "stopped") "启动私有桌面" else "创建私有桌面",
                            fontSize = 13.sp,
                            fontWeight = FontWeight.SemiBold,
                            color = Color.White,
                        )
                    }
                }
            }

            resolvedSurface == "browser" -> {
                Icon(Icons.Rounded.Language, contentDescription = null, tint = c.accent, modifier = Modifier.size(28.dp))
                Text("当前仅使用内置浏览器", fontSize = 14.sp, fontWeight = FontWeight.SemiBold, color = c.primaryInk)
                Text(
                    text = "${bot.name} 会通过内置浏览器访问网页与填写表单，不占用完整桌面。",
                    fontSize = 12.sp,
                    color = c.secondaryInk,
                    textAlign = TextAlign.Center,
                )
            }

            resolvedSurface == "off" -> {
                Icon(Icons.Rounded.PowerSettingsNew, contentDescription = null, tint = c.tertiaryInk, modifier = Modifier.size(28.dp))
                Text("已关闭电脑与浏览器", fontSize = 14.sp, fontWeight = FontWeight.SemiBold, color = c.primaryInk)
                Text(
                    text = "在下方选择「这台 Mac」「云端桌面」或「私有桌面」即可重新启用。",
                    fontSize = 12.sp,
                    color = c.secondaryInk,
                    textAlign = TextAlign.Center,
                )
            }

            else -> {
                Icon(Icons.Rounded.AutoAwesome, contentDescription = null, tint = c.secondaryInk, modifier = Modifier.size(28.dp))
                Text("自动分配工作位置", fontSize = 14.sp, fontWeight = FontWeight.SemiBold, color = c.primaryInk)
                Text(
                    text = "发消息后服务端会按任务需要自动选择内置浏览器、这台 Mac 或云端桌面。",
                    fontSize = 12.sp,
                    color = c.secondaryInk,
                    textAlign = TextAlign.Center,
                )
            }
        }
    }
}

@Composable
private fun QuickActionChip(
    icon: ImageVector,
    label: String,
    primary: Boolean,
    enabled: Boolean,
    modifier: Modifier = Modifier,
    onClick: () -> Unit,
) {
    val c = LocalGrokColors.current
    Row(
        modifier = modifier
            .clip(RoundedCornerShape(11.dp))
            .background(if (primary) c.accent else c.cardSurface)
            .clickable(enabled = enabled, onClick = onClick)
            .padding(horizontal = 10.dp, vertical = 9.dp),
        horizontalArrangement = Arrangement.Center,
        verticalAlignment = Alignment.CenterVertically,
    ) {
        Icon(
            imageVector = icon,
            contentDescription = null,
            tint = if (primary) Color.White else c.primaryInk,
            modifier = Modifier.size(15.dp),
        )
        Spacer(modifier = Modifier.size(4.dp))
        Text(
            text = label,
            fontSize = 12.5.sp,
            fontWeight = if (primary) FontWeight.SemiBold else FontWeight.Medium,
            color = if (primary) Color.White else c.primaryInk,
            maxLines = 1,
        )
    }
}

@Composable
private fun FleetCardSection(
    title: String,
    icon: ImageVector,
    content: @Composable () -> Unit,
) {
    val c = LocalGrokColors.current
    Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
        Row(
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.spacedBy(6.dp),
        ) {
            Icon(icon, contentDescription = null, tint = c.accent, modifier = Modifier.size(16.dp))
            Text(title, fontSize = 14.sp, fontWeight = FontWeight.SemiBold, color = c.primaryInk)
        }
        Column(
            modifier = Modifier
                .fillMaxWidth()
                .clip(RoundedCornerShape(16.dp))
                .background(c.cardSurface)
                .padding(14.dp),
            verticalArrangement = Arrangement.spacedBy(8.dp),
        ) {
            content()
        }
    }
}

@Composable
private fun FullscreenBitmapDialog(
    bitmap: Bitmap,
    title: String,
    onDismiss: () -> Unit,
) {
    var scale by remember { mutableFloatStateOf(1f) }
    val transformState = rememberTransformableState { zoomChange, _, _ ->
        scale = (scale * zoomChange).coerceIn(1f, 4f)
    }

    Dialog(
        onDismissRequest = onDismiss,
        properties = DialogProperties(usePlatformDefaultWidth = false),
    ) {
        Box(
            modifier = Modifier
                .fillMaxSize()
                .background(Color.Black),
        ) {
            Image(
                bitmap = bitmap.asImageBitmap(),
                contentDescription = title,
                contentScale = ContentScale.Fit,
                modifier = Modifier
                    .fillMaxSize()
                    .graphicsLayer(scaleX = scale, scaleY = scale)
                    .transformable(transformState),
            )
            Row(
                modifier = Modifier
                    .fillMaxWidth()
                    .statusBarsPadding()
                    .padding(horizontal = 16.dp, vertical = 12.dp),
                verticalAlignment = Alignment.CenterVertically,
            ) {
                Text(
                    text = "关闭",
                    fontSize = 15.sp,
                    fontWeight = FontWeight.SemiBold,
                    color = Color.White,
                    modifier = Modifier
                        .clip(CircleShape)
                        .background(Color.White.copy(alpha = 0.16f))
                        .clickable(onClick = onDismiss)
                        .padding(horizontal = 14.dp, vertical = 7.dp),
                )
                Spacer(modifier = Modifier.weight(1f))
                Text(
                    text = title,
                    fontSize = 14.sp,
                    fontWeight = FontWeight.Medium,
                    color = Color.White.copy(alpha = 0.9f),
                )
            }
        }
    }
}

private fun surfaceBadgeText(surface: String, backend: String): String = when (surface) {
    "local" -> "这台电脑"
    "cloud" -> if (backend == "vps") "自建 VPS" else "云端桌面"
    "vm" -> "私有桌面"
    "browser" -> "内置浏览器"
    "off" -> "已关闭"
    else -> "自动"
}

private fun selectedPlaceDescription(bot: WireBot, backend: String): String = when (bot.computer) {
    null, "" -> "按任务需要，自动使用内置浏览器、这台电脑上的私有桌面或这台电脑的屏幕。"
    "cloud" -> if (backend == "vps") {
        "${bot.name} 会在你配置的自建 VPS 容器桌面中独立工作，不占用本机屏幕。"
    } else {
        "${bot.name} 会在专属的 Boat 云端桌面中独立工作，不占用你本机的键鼠和屏幕。"
    }
    "vm" -> "${bot.name} 会在你电脑本地的隔离容器私有桌面中运行，保护宿主机环境。"
    "local" -> "${bot.name} 可以在这里使用你的文件和应用程序。"
    "browser" -> "${bot.name} 只使用自带的专属浏览器读取网页和填写表单。"
    "off" -> "已关闭电脑和浏览器工具，${bot.name} 仅进行纯对话与已授权接口操作。"
    else -> "${bot.name} 可以在这里使用你的文件和应用程序。"
}

private fun localizedKind(kind: String): String = when (kind) {
    "local" -> "这台 Mac"
    "cloud" -> "云端桌面"
    "vps" -> "自建 VPS"
    "vm" -> "私有桌面"
    "browser" -> "浏览器"
    "off" -> "关闭"
    else -> "自动"
}

private fun localizedMachineState(state: String): String = when (state.lowercase()) {
    "ready", "running", "active", "started" -> "就绪"
    "starting", "booting", "creating" -> "启动中"
    "asleep", "archived", "stopped", "sleeping", "paused" -> "休眠中"
    "none", "missing" -> "未创建"
    "unreachable", "error", "failed" -> "不可达"
    else -> "未知"
}
